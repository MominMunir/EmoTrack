# `backend/app.py` - Module-by-Module Breakdown

## Overview

`app.py` is the **Flask backend server** for EmoTrack. It exposes four HTTP endpoints consumed by the Flutter app and orchestrates three major AI/ML subsystems:

1. **Text Emotion Explainability** - TFLite (DistilBERT-based) model + custom LIME-style attribution
2. **Voice/Speech Emotion Recognition** - Wav2Vec2 fine-tuned SER model
3. **CBT Intervention Selection** - Rule-based, context-aware CBT exercise generator backed by the FreeCBT locale

All heavy models are **lazily loaded** (only instantiated on the first relevant request) to keep server startup fast. CORS is enabled globally so the Flutter web/mobile client can reach the API without cross-origin restrictions.

---

## 1. App Initialisation

```python
app = Flask(__name__)
CORS(app)
```

- Creates a standard Flask application.
- `flask_cors.CORS(app)` adds `Access-Control-Allow-Origin: *` to every response, allowing the Flutter client running on any origin to call the API.

---

## 2. Groq Whisper - Speech-to-Text (STT)

**Relevant symbols:** `_GROQ_API_KEY`, `_groq_client`, `_get_groq()`, `_transcribe_audio()`

### Purpose
Converts an uploaded audio file into a plain-text transcript. The transcript is then used by the voice emotion endpoint to compute speech-rate statistics and is returned to the Flutter UI.

### How it works
- The Groq client is **lazily initialised** in `_get_groq()` using a module-level singleton (`_groq_client`). The `groq` Python package is only imported on first call, keeping startup light.
- `_transcribe_audio(audio_path)` opens the file, calls `client.audio.transcriptions.create()` with the `whisper-large-v3-turbo` model targeting English, and returns the transcript string.
- On any failure (network issue, bad file, quota exceeded) the function **logs a warning and returns an empty string** - the voice emotion pipeline continues gracefully without a transcript.

---

## 3. TFLite Emotion Model + Tokenizer (Text Inference)

**Relevant symbols:** `_ASSETS_ROOT`, `_MODEL_PATH`, `_VOCAB_PATH`, `_MAX_LEN`, `_EMOTION_LABELS`, `_tflite_interpreter`, `_bert_tokenizer`, `_get_runner()`, `_get_tokenizer()`, `_predict_batch()`

### Purpose
Runs a quantised DistilBERT-based TFLite emotion classifier on arbitrary text strings. This subsystem is the engine behind the `/explain` endpoint.

### Emotion Labels (10 classes)
`happiness`, `sadness`, `anger`, `fear`, `anxiety`, `surprise`, `love`, `disgust`, `gratitude`, `loneliness`

### Assets
All model assets live under `assets/emotion_model_output/`:
- `emotion_model_quantized.tflite` - the quantised inference model
- `tokenizer/vocab.txt`, `tokenizer_config.json`, etc. - a local copy of the DistilBERT tokenizer

### Lazy Loading
- `_get_runner()` - imports TensorFlow Lite, loads the `.tflite` file, allocates tensors, and returns the `serving_default` signature runner. Cached in `_tflite_interpreter`.
- `_get_tokenizer()` - loads a `DistilBertTokenizerFast` from the local tokenizer directory. Cached in `_bert_tokenizer`.

### `_predict_batch(texts)`
- Takes a list of strings (used extensively by the LIME scoring loop in `/explain`).
- Tokenises each text to `max_length=64` with padding and truncation.
- Casts `input_ids` and `attention_mask` to `int32` (required by the TFLite model).
- Returns an `(N, 10)` float32 NumPy array of class probabilities - one row per input string.

---

## 4. Wav2Vec2 Voice Emotion Recognition (SER)

**Relevant symbols:** `_WAV2VEC_MODEL_ID`, `_wav2vec_model`, `_wav2vec_feature_extractor`, `_build_wav2vec_class()`, `_get_wav2vec()`

### Purpose
Classifies the emotional state of a speaker directly from raw audio waveform data using the fine-tuned Wav2Vec 2.0 model `r-f/wav2vec-english-speech-emotion-recognition`.

### Why a Custom Model Class?
The HuggingFace checkpoint was trained with a **custom two-layer classification head** whose weights are stored under `classifier.dense.*` and `classifier.out_proj.*`. Neither `Wav2Vec2ForCTC` nor `Wav2Vec2ForSequenceClassification` match this naming convention - both would silently drop the classifier and initialise random weights. `_build_wav2vec_class()` **dynamically constructs** the exact architecture at runtime:

- **`_Head` (inner class):** `dropout → dense (hidden×hidden) → tanh → dropout → out_proj (hidden×num_labels)`
- **`_Model` (inner class):** Extends `Wav2Vec2PreTrainedModel`. Runs `Wav2Vec2Model` to get the last hidden state `(batch, seq_len, hidden)`, **mean-pools over the time dimension** to get `(batch, hidden)`, then passes through `_Head` to produce `(batch, num_labels)` logits.

This is constructed and returned as a class, not an instance, so `ModelClass.from_pretrained(...)` can be called on it.

### `_get_wav2vec()`
- Lazy-loads `Wav2Vec2FeatureExtractor` and the custom model class on first call.
- Sets the model to `eval()` mode.
- The checkpoint is ~1.27 GB and is downloaded once then cached by the `transformers` library.

---

## 5. Acoustic Feature Extraction

**Relevant symbol:** `_compute_acoustic_features(audio, sr, transcript)`

### Purpose
Extracts four low-level speech features from a raw audio NumPy array. All values are normalised to `[0, 1]` so the Flutter UI can render them directly as progress-bar fractions.

### Features Extracted

| Feature | Method | Normalisation |
|---|---|---|
| **Pitch (Hz)** | YIN algorithm via `librosa.yin` - mean of voiced frames (f0 > 0) | Clipped from 65–500 Hz range → 0–1 |
| **Pitch Stability** | `1 - (std / mean)` of voiced F0 frames | Clipped 0–1; 1.0 = very stable |
| **Energy (RMS)** | `librosa.feature.rms` - mean RMS across frames | Divided by 0.20 (typical max conversational RMS) |
| **Pause Count** | `librosa.effects.split` with `top_db=28` threshold - counts silent gaps | Divided by 10 (≥10 pauses = 1.0) |
| **Speech Rate** | If transcript available: words per minute (WPM), range 60–240 WPM → 0–1. If no transcript: zero-crossing rate (ZCR) as proxy. | Clip `(WPM - 60) / 180` or `ZCR / 0.15` |

All computations are wrapped in `try/except` blocks; each feature independently falls back to a safe default (0.5 or 0.0) if `librosa` or the computation fails.

---

## 6. FreeCBT Locale Loader

**Relevant symbols:** `FREECBT_EN_URL`, `_freecbt_locale`, `FREECBT_CACHE_PATH`, `_load_freecbt_locale()`

### Purpose
Loads the FreeCBT English locale JSON which provides the canonical CBT terminology and exercise wording used as the foundation for CBT step content.

### Loading Strategy (two-tier with offline fallback)
1. **Local cache first** - reads `backend/freecbt_en_cache.json`. If it exists and is valid JSON, uses it and returns immediately.
2. **GitHub fallback** - if the cache is missing or corrupt, fetches `freecbt/master/expo54/src/locals/en.json` from the FreeCBT GitHub repo (5-second timeout), parses the JSON, writes it to `freecbt_en_cache.json` for future offline use, and returns it.
3. If both fail, returns an empty dict - the system continues with generic wording only.

The loaded locale is kept in the module-level singleton `_freecbt_locale` so subsequent calls never re-read the file.

---

## 7. User Context Extraction

**Relevant symbols:** `_CONTEXT_STOP`, `_extract_user_context(user_text)`

### Purpose
Performs lightweight, zero-ML text analysis on the user's free-text check-in message to extract personalisation tokens that are injected into CBT exercise steps.

### What it does
1. Tokenises the text with a simple regex (`[a-zA-Z']+`), lowercases all words.
2. Filters out words in `_CONTEXT_STOP` (a hand-crafted set of ~80 stop words including pronouns, auxiliaries, connectives, and feeling-generic words like "felt", "feel", "feeling").
3. Retains the **first 3 unique content words** (preserving original order).
4. Attempts to find a **trigger noun** by matching the pattern `about (the|my|your)? <word>` - e.g. "about the deadline" → trigger = "deadline". Falls back to the last content word.
5. Builds a **concern phrase** from the top two content words joined with "and".

### Output dict
```json
{
  "top_words": ["overwhelming", "stressed", "deadline"],
  "trigger":   "deadline",
  "concern":   "overwhelming and stressed",
  "has_context": true,
  "raw_text":  "I feel so overwhelming and stressed about the deadline."
}
```

---

## 8. CBT Intervention Selector

**Relevant symbols:** `CbtIntervention` (dataclass), `select_intervention(emotion_label, intensity, user_text)`

### Purpose
Selects and personalises a CBT exercise appropriate to the detected emotion. This is the rule-based clinical logic layer - no ML is used here.

### `CbtIntervention` dataclass
Fields: `id`, `title`, `short_description`, `type`, `steps` (list of strings), `estimated_minutes`, `emotion_target`. Serialised to dict via `asdict()`.

### `select_intervention` Logic

The function dispatches on `emotion_label` to one of five branches. Within each branch, a helper `_p(generic, personal)` returns the personalised string if `ctx["has_context"]` is `True`, otherwise falls back to the generic string. This means if the user provided a check-in text, all step descriptions are customised with their actual `trigger` and `concern` words.

| Emotion Group | Intervention Type | Title | Est. Minutes | Steps |
|---|---|---|---|---|
| `anxiety`, `fear` | `thought_record` | "Work through your worry" | 5 | 4 steps: articulate worry → body scan → check for catastrophising → write balanced thought |
| `sadness`, `loneliness`, `low` | `thought_record` | "Understand your low mood" | 5 | 4 steps: surface automatic thought → test evidence → compassionate reframe → one small value-aligned action |
| `anger`, `disgust`, `frustration` | `thought_record` | "Slow down your reaction" | 5 | 3 steps: describe trigger event → name the angry thought → write alternative interpretation |
| `happiness`, `gratitude`, `love`, `surprise` | `savoring` | "Anchor this positive moment" | 4 | 3 steps: describe what happened → identify contributing factors → plan one more moment |
| Default (calm / unknown) | `grounding` | "5-4-3-2-1 Grounding" | 3 | 5 classic sensory grounding steps |

---

## 9. Flask API Endpoints

### `GET /health`
**Purpose:** Simple liveness check.
**Response:** `{"status": "ok"}` with HTTP 200.

---

### `POST /cbt/intervention`
**Purpose:** Returns a personalised CBT intervention for a given detected emotion.

**Request body (JSON):**
```json
{
  "emotion_label": "sadness",
  "intensity": 0.7,
  "user_text": "I feel overwhelmed and lonely since moving cities."
}
```
- `emotion_label` - string, one of the 10 emotion classes (or any label; unknown labels fall through to the grounding default).
- `intensity` - float 0–1, currently passed to `select_intervention` but not yet used in branching logic (reserved for future intensity-based step variation).
- `user_text` - optional free text from the user's check-in; when present, drives personalisation via `_extract_user_context`.

**Response (JSON):**
```json
{
  "id": "ctx_sadness_thought_record",
  "title": "Understand your low mood",
  "short_description": "You wrote about feeling overwhelmed and lonely. ...",
  "type": "thought_record",
  "steps": ["Write the thought that came up...", "..."],
  "estimated_minutes": 5,
  "emotion_target": "sadness"
}
```

---

### `POST /explain`
**Purpose:** Returns per-word importance scores explaining *why* the model predicted a given emotion for a piece of text. This is the XAI (Explainable AI) endpoint.

**Request body (JSON):**
```json
{ "text": "I feel so overwhelmed and stressed about the deadline." }
```

**Algorithm (4 steps):**

1. **Baseline prediction** - runs `_predict_batch([text])` to get the initial class probabilities, records the predicted emotion index (`pred_idx`) and confidence.

2. **Content word identification** - splits the text into words, strips punctuation, and removes stop words and words shorter than 3 characters. Produces a list of `(index, word)` tuples.

3. **Two-component scoring** for each content word:
   - **Component A - Leave-One-Out (LOO) drop (30% weight):** Removes the word from the sentence, re-runs the model, measures the confidence drop for the predicted class. Captures the word's *contextual* contribution.
   - **Component B - Isolation score (70% weight):** Runs the word alone through the model, measures how much higher the predicted class probability is versus running a neutral `.` baseline. Captures the word's *inherent* emotional weight, ensuring co-occurring emotion words are both highlighted even when either alone is sufficient.
   - Each component is independently normalised to 0–1 before combining.
   - **Final = 0.30 × norm(LOO) + 0.70 × norm(isolation)**

4. **Final normalisation + noise floor** - divides all combined scores by the maximum to get 0–1 relative scores. Words scoring below 0.05 (5% of the max) are dropped as noise.

**Response (JSON):**
```json
{
  "word_scores":       { "overwhelmed": 1.0, "stressed": 0.84, "deadline": 0.41 },
  "predicted_emotion": "anxiety",
  "confidence":        0.8912
}
```

---

### `POST /voice/emotion`
**Purpose:** Performs end-to-end speech emotion recognition on an uploaded audio clip, combining deep-learning SER with acoustic feature analysis and transcription.

**Request:** `multipart/form-data` with a file field named `audio`. Accepts WAV (preferred, 16 kHz mono), M4A, MP3, FLAC, and other formats supported by librosa+ffmpeg.

**Pipeline (3 steps):**

1. **Transcription** - saves the audio to a temp file, calls `_transcribe_audio()` via Groq Whisper. Failure is soft - the rest of the pipeline continues.

2. **SER via Wav2Vec2** - loads the audio to 16 kHz mono with `librosa.load`, runs it through `Wav2Vec2FeatureExtractor`, calls the custom `_Model.forward()` which mean-pools the hidden states and passes them through the two-layer head, applies softmax to get probabilities. Returns the predicted emotion label, confidence score, and all per-class probabilities.

3. **Acoustic feature extraction** - calls `_compute_acoustic_features()` on the loaded audio array to produce pitch, energy, pause count, and speech rate metrics.

The temp file is always deleted in the `finally` block regardless of success or failure.

**Response (JSON):**
```json
{
  "emotion":    "happy",
  "confidence": 0.9132,
  "all_scores": { "angry": 0.02, "happy": 0.91, "sad": 0.05, ... },
  "transcript": "I felt really good about today actually.",
  "acoustic_features": {
    "pitch_hz":         182.3,
    "pitch_norm":       0.27,
    "pitch_stability":  0.81,
    "energy_norm":      0.44,
    "pause_count":      2,
    "pauses_norm":      0.20,
    "speech_rate_norm": 0.61,
    "speech_rate_wpm":  142
  }
}
```

---

## 10. Server Entry Point

## Flutter Client Call Map (investigated 2026-10-09)

This is a source-code trace, not a new implementation or a connectivity test.

- The shared default base URL is declared in `lib/config/api_config.dart` as `https://emotrack-fyp.duckdns.org` and can be overridden at build/run time with `API_BASE_URL`.
- `lib/services/cbt_api_service.dart` sends JSON `POST` requests to `/explain` and `/cbt/intervention`. `lib/screens/emotion_checkin_screen.dart` creates this service and invokes both methods.
- `lib/screens/voice_analysis_screen.dart` sends recorded audio to `/voice/emotion` as multipart form data. `lib/services/video_checkin_service.dart` calls the same endpoint for the video check-in audio track.
- The corresponding Flask route decorators are in `backend/app.py`: `/cbt/intervention`, `/explain`, and `/voice/emotion`.

Verification performed: repository-wide text searches mapped the configuration, client request construction, callers and server routes. No request was sent, no automated test was run and no physical-device behavior was claimed. No code, privacy, offline, account or deployment behavior changed.

```python
if __name__ == "__main__":
  app.run(host="0.0.0.0", port=5000, debug=True)
```

Starts the Flask development server on all network interfaces at port **5000** with debug mode enabled (auto-reload on code changes, detailed error tracebacks). In production this should be replaced with a WSGI server (e.g. Gunicorn).

---

## Flutter client routing update - 2026-12-05

The video pipeline may call `/voice/emotion` as soon as the WAV is ready,
while Android continues preparing frames. Manual text check-in calls
`/explain` only for a single WordPiece window. Longer input shows local
dictionary matches, explicitly labelled as cues. Manual CBT suggestions still
use `/cbt/intervention` with a bundled fallback. Unified video uses a local
exercise choice and support assessment. Flask routes and deployment are
unchanged.

## Dependency Summary

| Library | Used For |
|---|---|
| `flask` | HTTP server and routing |
| `flask_cors` | Cross-origin request headers |
| `groq` | Whisper STT via Groq cloud API |
| `transformers` | DistilBERT tokenizer, Wav2Vec2 model & feature extractor |
| `torch` | Wav2Vec2 inference, softmax, tensor ops |
| `tensorflow` (lite) | TFLite interpreter for quantised DistilBERT emotion model |
| `librosa` | Audio loading, resampling, pitch (YIN), RMS energy, ZCR, pause detection |
| `numpy` | Array operations throughout |
| `requests` | Fetching FreeCBT locale JSON from GitHub |
| `pathlib` | Cross-platform file path construction |
| `dataclasses` | `CbtIntervention` serialisation |
