from __future__ import annotations

from dataclasses import asdict, dataclass
import json
import os
from pathlib import Path
from typing import Any, Dict, List, Optional

import numpy as np
import requests
from flask import Flask, Response, jsonify, request
from flask_cors import CORS


app = Flask(__name__)
CORS(app)

# Render / Railway / etc. set PORT; local dev uses 5000.
_PORT = int(os.environ.get("PORT", "5000"))


def _effective_client_ip() -> str:
  """Client address when behind a reverse proxy (e.g. Render) or direct."""
  forwarded = request.headers.get("X-Forwarded-For")
  if forwarded:
    return forwarded.split(",")[0].strip()
  return (request.remote_addr or "").strip()


def run_backend_setup() -> None:
  """
  One-time startup work before handling API traffic.
  Called automatically on the first HTTP request (see _ensure_backend_setup).
  """
  _load_freecbt_locale()
  app.logger.info("Backend setup finished (FreeCBT locale ready).")


_backend_setup_state: str = "pending"  # pending | ok | failed


@app.before_request
def _ensure_backend_setup() -> None:
  """Run [run_backend_setup] once per worker (Flask 3 has no before_first_request)."""
  global _backend_setup_state
  if _backend_setup_state != "pending":
    return
  try:
    run_backend_setup()
    _backend_setup_state = "ok"
    app.logger.info("First request client IP: %s", _effective_client_ip())
  except Exception:
    app.logger.exception("Backend setup failed")
    _backend_setup_state = "failed"

# ── Groq Whisper (Speech-to-Text) ─────────────────────────────────────────────
_GROQ_API_KEY = os.getenv("GROQ_API_KEY")
_groq_client: Optional[Any] = None


def _get_groq():
  """
  Lazily initialise the Groq client (only imported when first called).
  Requires GROQ_API_KEY to be set in the environment.
  """
  global _groq_client
  if _groq_client is None:
    if not _GROQ_API_KEY:
      raise RuntimeError("GROQ_API_KEY environment variable is not set")
    from groq import Groq
    _groq_client = Groq(api_key=_GROQ_API_KEY)
  return _groq_client


def _transcribe_audio(audio_path: str) -> str:
  """
  Transcribe an audio file using Groq's Whisper-large-v3-turbo endpoint.
  Returns the transcript text, or an empty string if transcription fails.

  The Groq Python SDK returns a ``Transcription`` model with a ``.text`` field,
  not a plain ``str`` — older code that only handled ``str`` dropped every result.
  """
  if not _GROQ_API_KEY:
    app.logger.warning("GROQ_API_KEY is not set; speech-to-text is disabled.")
    return ""

  try:
    client = _get_groq()
    with open(audio_path, "rb") as f:
      transcription = client.audio.transcriptions.create(
        model="whisper-large-v3-turbo",
        file=f,
        language="en",
      )
    if isinstance(transcription, str):
      return transcription.strip()
    text = getattr(transcription, "text", None)
    if isinstance(text, str):
      return text.strip()
    if isinstance(transcription, dict):
      raw = transcription.get("text")
      if isinstance(raw, str):
        return raw.strip()
    app.logger.warning(
      "Groq transcription returned unexpected type: %s",
      type(transcription).__name__,
    )
    return ""
  except Exception as exc:
    app.logger.warning("Groq transcription failed: %s", exc)
    return ""

# ── XAI / LIME ────────────────────────────────────────────────────────────────
_ASSETS_ROOT = Path(__file__).parent.parent / "assets" / "emotion_model_output"
_MODEL_PATH  = _ASSETS_ROOT / "emotion_model_quantized.tflite"
_VOCAB_PATH  = _ASSETS_ROOT / "tokenizer" / "vocab.txt"
_MAX_LEN     = 64

_EMOTION_LABELS: List[str] = [
  "happiness", "sadness", "anger", "fear", "anxiety",
  "surprise",  "love",   "disgust", "gratitude", "loneliness",
]

_tflite_interpreter: Optional[Any] = None
_bert_tokenizer:     Optional[Any] = None

# ── Voice Emotion (Wav2Vec2 SER) ──────────────────────────────────────────────
#
# This model (r-f/wav2vec-english-speech-emotion-recognition) was fine-tuned
# using the custom Wav2Vec2ForSpeechClassification architecture from the widely
# used HuggingFace SER tutorial.  The checkpoint stores weights under
# "classifier.dense.*" and "classifier.out_proj.*" — a two-layer head that sits
# on top of the mean-pooled last hidden state.
#
# Neither Wav2Vec2ForCTC nor Wav2Vec2ForSequenceClassification matches those
# weight names, so both silently drop the classifier and initialise random
# weights instead.  The custom class below reproduces the exact architecture.
#
_WAV2VEC_MODEL_ID          = "r-f/wav2vec-english-speech-emotion-recognition"
_wav2vec_model:             Optional[Any] = None
_wav2vec_feature_extractor: Optional[Any] = None


def _build_wav2vec_class() -> type:
  """
  Dynamically construct Wav2Vec2ForSpeechClassification so we only import
  torch / transformers when the voice endpoint is actually called.
  """
  import torch
  import torch.nn as nn
  from transformers import Wav2Vec2PreTrainedModel, Wav2Vec2Model

  class _Head(nn.Module):
    """Two-layer head: dropout → dense → tanh → dropout → out_proj."""
    def __init__(self, config):
      super().__init__()
      self.dense    = nn.Linear(config.hidden_size, config.hidden_size)
      self.dropout  = nn.Dropout(config.final_dropout)
      self.out_proj = nn.Linear(config.hidden_size, config.num_labels)

    def forward(self, x):
      x = self.dropout(x)
      x = self.dense(x)
      x = torch.tanh(x)
      x = self.dropout(x)
      return self.out_proj(x)

  class _Model(Wav2Vec2PreTrainedModel):
    """
    Matches the fine-tuned checkpoint exactly:
      wav2vec2.*          ← encoder
      classifier.dense.*  ← head dense layer
      classifier.out_proj.* ← head output projection
    Mean-pools the last hidden state before the head (same as the tutorial).
    """
    def __init__(self, config):
      super().__init__(config)
      self.wav2vec2   = Wav2Vec2Model(config)
      self.classifier = _Head(config)
      self.post_init()

    def forward(self, input_values, attention_mask=None):
      hidden = self.wav2vec2(
        input_values, attention_mask=attention_mask
      ).last_hidden_state                  # (batch, seq_len, hidden)
      pooled = torch.mean(hidden, dim=1)   # (batch, hidden)
      return self.classifier(pooled)       # (batch, num_labels)

  return _Model


def _get_wav2vec() -> tuple:
  """
  Lazy-load the SER model on first call.  ~1.27 GB download on first use;
  cached by the transformers library afterwards.
  """
  global _wav2vec_model, _wav2vec_feature_extractor
  if _wav2vec_model is None:
    from transformers import Wav2Vec2FeatureExtractor
    _wav2vec_feature_extractor = Wav2Vec2FeatureExtractor.from_pretrained(
      _WAV2VEC_MODEL_ID
    )
    ModelClass = _build_wav2vec_class()
    _wav2vec_model = ModelClass.from_pretrained(_WAV2VEC_MODEL_ID)
    _wav2vec_model.eval()
  return _wav2vec_feature_extractor, _wav2vec_model


def _get_runner() -> Any:
  """
  Returns a cached TFLite signature runner.
  Uses the 'serving_default' signature (same as test_quantized_tflite.py).
  """
  global _tflite_interpreter
  if _tflite_interpreter is None:
    import tensorflow as tf  # lazy import — only loaded when /explain is called
    interp = tf.lite.Interpreter(model_path=str(_MODEL_PATH))
    interp.allocate_tensors()
    _tflite_interpreter = interp.get_signature_runner("serving_default")
  return _tflite_interpreter


def _get_tokenizer() -> Any:
  global _bert_tokenizer
  if _bert_tokenizer is None:
    from transformers import DistilBertTokenizerFast  # lazy import
    _bert_tokenizer = DistilBertTokenizerFast.from_pretrained(
      str(_ASSETS_ROOT / "tokenizer")
    )
  return _bert_tokenizer


def _predict_batch(texts: List[str]) -> "np.ndarray":
  """
  Prediction function handed to LIME.
  Accepts a list of (possibly word-masked) strings; returns an (N, 10) float32
  array of class probabilities — one row per text.
  LIME calls this ~100 times to measure how masking each word changes confidence.
  """
  tokenizer = _get_tokenizer()
  runner    = _get_runner()

  results = []
  for text in texts:
    enc = tokenizer(
      text,
      max_length=_MAX_LEN,
      padding="max_length",
      truncation=True,
      return_tensors="np",
    )
    out   = runner(
      input_ids=enc["input_ids"].astype(np.int32),
      attention_mask=enc["attention_mask"].astype(np.int32),
    )
    probs = np.array(out["probabilities"][0], dtype=np.float32)
    results.append(probs.tolist())

  return np.array(results, dtype=np.float32)


# ── FreeCBT ───────────────────────────────────────────────────────────────────
FREECBT_EN_URL = (
  "https://raw.githubusercontent.com/erosson/freecbt/"
  "master/expo54/src/locals/en.json"
)
_freecbt_locale: Optional[Dict[str, Any]] = None
FREECBT_CACHE_PATH = Path(__file__).parent / "freecbt_en_cache.json"


@dataclass
class CbtIntervention:
  id: str
  title: str
  short_description: str
  type: str
  steps: List[str]
  estimated_minutes: int
  emotion_target: str

  def to_dict(self) -> dict:
    return asdict(self)


def _load_freecbt_locale() -> Dict[str, Any]:
  """
  Load the FreeCBT English locale JSON.
  Prefer a local cache file; if missing or invalid, fetch from GitHub
  and persist to disk for future offline use.
  This is the primary content source for CBT wording.
  """
  global _freecbt_locale
  if _freecbt_locale is not None:
    return _freecbt_locale
  # 1) Try local cache
  if FREECBT_CACHE_PATH.exists():
    try:
      with FREECBT_CACHE_PATH.open("r", encoding="utf-8") as f:
        _freecbt_locale = json.load(f)
        return _freecbt_locale or {}
    except Exception:
      _freecbt_locale = None

  # 2) Fallback to GitHub and cache
  try:
    resp = requests.get(FREECBT_EN_URL, timeout=5)
    resp.raise_for_status()
    data = resp.json()
    _freecbt_locale = data
    try:
      with FREECBT_CACHE_PATH.open("w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    except Exception:
      # If caching fails, still allow in-memory usage
      pass
  except Exception:
    _freecbt_locale = {}
  return _freecbt_locale or {}


_CONTEXT_STOP = {
  "i", "me", "my", "we", "our", "you", "your", "he", "she", "it", "they",
  "them", "his", "her", "its", "their", "this", "that", "a", "an", "the",
  "is", "am", "are", "was", "were", "be", "been", "have", "has", "had",
  "do", "does", "did", "will", "would", "could", "should", "can", "may",
  "and", "but", "or", "so", "yet", "for", "as", "if", "than", "then",
  "because", "while", "though", "since", "until", "to", "of", "in", "on",
  "at", "by", "up", "out", "about", "with", "from", "into", "not", "no",
  "just", "also", "too", "very", "quite", "still", "bit", "lot", "got",
  "go", "going", "went", "come", "came", "here", "there", "now", "back",
  "today", "yesterday", "felt", "feel", "feeling", "get", "getting",
}


def _extract_user_context(user_text: str) -> dict:
  """
  Extract lightweight context from the user's free-text check-in.
  Returns a dict used to fill personalized CBT step templates.
  No ML — pure string heuristics.
  """
  import re

  raw_words = re.findall(r"[a-zA-Z']+", user_text.lower())
  content_words = [
    w.strip("'") for w in raw_words
    if w.strip("'") not in _CONTEXT_STOP and len(w.strip("'")) >= 3
  ]

  # Top 3 unique content words (preserve first-occurrence order)
  seen: set = set()
  top_words: List[str] = []
  for w in content_words:
    if w not in seen:
      seen.add(w)
      top_words.append(w)
    if len(top_words) == 3:
      break

  # Try to find what the user is worried/stressed *about*
  # Match patterns like "about the deadline", "about my exam", "about work"
  about_match = re.search(r"\babout\s+(?:the\s+|my\s+|your\s+)?([a-z]+)", user_text.lower())
  trigger = about_match.group(1) if about_match else (top_words[-1] if top_words else None)

  # Build a readable "concern phrase" from top words
  if len(top_words) >= 2:
    concern = f"{top_words[0]} and {top_words[1]}"
  elif len(top_words) == 1:
    concern = top_words[0]
  else:
    concern = None

  return {
    "top_words": top_words,        # e.g. ["overwhelming", "stressed", "deadline"]
    "trigger":   trigger,          # e.g. "deadline"
    "concern":   concern,          # e.g. "overwhelming and stressed"
    "has_context": bool(top_words),
    "raw_text":  user_text.strip(),
  }


def select_intervention(
  emotion_label: Optional[str],
  intensity: float,
  user_text: str = "",
) -> CbtIntervention:
  """
  Context-aware, rule-based CBT intervention selector.
  When user_text is provided the exercise steps are personalised using
  keywords and trigger nouns extracted from what the user actually wrote.
  Falls back to fully generic wording when no text is available.
  """
  label = (emotion_label or "calm").lower()
  ctx   = _extract_user_context(user_text) if user_text.strip() else {"has_context": False}

  # ── helpers ──────────────────────────────────────────────────────────────
  def _p(generic: str, personal: str) -> str:
    """Return personalised string if context exists, otherwise generic."""
    return personal if ctx.get("has_context") else generic

  concern = ctx.get("concern") or "this situation"
  trigger = ctx.get("trigger") or "this situation"
  top     = ctx.get("top_words", [])
  raw     = ctx.get("raw_text", "")

  # ── ANXIETY / FEAR ────────────────────────────────────────────────────────
  if label in {"anxiety", "fear"}:
    short_desc = _p(
      "Write down your anxious thought, identify any distortions, and challenge it.",
      f"You described feeling {concern}. "
      f"Let's write that worry about {trigger} down clearly and work through it.",
    )
    step1 = _p(
      "Write your biggest current worry in one sentence.",
      f"Write your worry about {trigger} in one sentence "
      f"(e.g. 'I am anxious because {concern}').",
    )
    step2 = _p(
      "Read the sentence slowly 3–4 times and notice where you feel it in your body.",
      f"Read that sentence about {trigger} slowly 3–4 times. "
      "Notice where you feel the tension in your body.",
    )
    step3 = _p(
      "Ask yourself: is this thought an exaggeration or a worst-case assumption?",
      f"Ask yourself: am I catastrophising about {trigger}? "
      "Write one way this thought might be an exaggeration.",
    )
    step4 = _p(
      "Write a more balanced, realistic alternative thought.",
      f"Write a realistic alternative: what is the most likely outcome "
      f"around {trigger}? What would you tell a friend in this situation?",
    )
    return CbtIntervention(
      id="ctx_anxiety_thought_record",
      emotion_target=label,
      type="thought_record",
      title="Work through your worry",
      short_description=short_desc,
      estimated_minutes=5,
      steps=[step1, step2, step3, step4],
    )

  # ── SADNESS / LONELINESS ──────────────────────────────────────────────────
  if label in {"sadness", "loneliness", "low"}:
    short_desc = _p(
      "Explore how your thoughts about this situation may be affecting your mood.",
      f"You wrote about feeling {concern}. "
      "A small thought record can help you see this situation more clearly.",
    )
    step1 = _p(
      "Write the automatic thought that came up when you felt this way.",
      f"Write the thought that came up when you felt {concern} "
      f"(e.g. 'Because of {trigger} I feel like…').",
    )
    step2 = _p(
      "Is this thought 100% true? Write the evidence for and against it.",
      f"Is your thought about {trigger} completely true? "
      "Write one piece of evidence that supports it and one that contradicts it.",
    )
    step3 = _p(
      "Write a more compassionate, balanced version of the thought.",
      f"Write a kinder, more balanced version of your thought about {trigger}. "
      "What would you say to a close friend feeling the same way?",
    )
    step4 = (
      "Plan one very small action — even 5 minutes — that aligns with something "
      "you value. Notice any shift in mood afterwards."
    )
    return CbtIntervention(
      id="ctx_sadness_thought_record",
      emotion_target=label,
      type="thought_record",
      title="Understand your low mood",
      short_description=short_desc,
      estimated_minutes=5,
      steps=[step1, step2, step3, step4],
    )

  # ── ANGER ─────────────────────────────────────────────────────────────────
  if label in {"anger", "disgust", "frustration"}:
    short_desc = _p(
      "Notice the trigger, your angry thought, and test if there is another way to see it.",
      f"You described feeling {concern}. "
      f"Let's slow that down and look at what {trigger} really means to you.",
    )
    step1 = _p(
      "Write what happened just before you felt angry (the trigger).",
      f"Write exactly what happened with {trigger} that sparked your anger "
      "(one or two sentences).",
    )
    step2 = _p(
      "Write the main angry thought (e.g. 'This is so unfair').",
      f"Write the exact thought you had — what did {trigger} mean to you in that moment?",
    )
    step3 = _p(
      "Write at least one alternative, more balanced way of seeing the situation.",
      f"Write one alternative interpretation of {trigger}. "
      "Could there be a reason behind it that you haven't fully considered?",
    )
    return CbtIntervention(
      id="ctx_anger_thought_record",
      emotion_target=label,
      type="thought_record",
      title="Slow down your reaction",
      short_description=short_desc,
      estimated_minutes=5,
      steps=[step1, step2, step3],
    )

  # ── HAPPINESS / GRATITUDE / LOVE ──────────────────────────────────────────
  if label in {"happiness", "gratitude", "love", "surprise"}:
    short_desc = _p(
      "Capture this positive moment so you can return to it later.",
      f"You described feeling {concern}. "
      "Let's anchor this positive experience so it stays with you.",
    )
    step1 = _p(
      "Write exactly what happened that contributed to this feeling.",
      f"Write what specifically led to feeling {concern} today.",
    )
    step2 = (
      "Write three things — people, choices, or circumstances — that made this moment possible."
    )
    step3 = (
      "How could you create more moments like this? Write one small, concrete action."
    )
    return CbtIntervention(
      id="ctx_positive_savour",
      emotion_target=label,
      type="savoring",
      title="Anchor this positive moment",
      short_description=short_desc,
      estimated_minutes=4,
      steps=[step1, step2, step3],
    )

  # ── DEFAULT (calm / unknown) ───────────────────────────────────────────────
  short_desc = _p(
    "A brief grounding exercise to bring your mind and body into the present.",
    f"You mentioned {concern}. "
    "A short grounding exercise can help you process what you're experiencing.",
  )
  return CbtIntervention(
    id="ctx_grounding",
    emotion_target=label,
    type="grounding",
    title="5-4-3-2-1 Grounding",
    short_description=short_desc,
    estimated_minutes=3,
    steps=[
      "Name 5 things you can see right now.",
      "Name 4 things you can physically feel (e.g. the chair, your feet on the floor).",
      "Name 3 things you can hear.",
      "Name 2 things you can smell or like the smell of.",
      "Name 1 thing you can taste. Take a slow breath.",
    ],
  )


@app.get("/")
def root() -> tuple[dict, int]:
  """Service root so the public URL does not 404 when opened in a browser."""
  return {
    "service": "EmoTrack API",
    "status": "ok",
    "paths": {
      "health": "/health",
      "explain": "POST /explain",
      "cbt_intervention": "POST /cbt/intervention",
      "voice_emotion": "POST /voice/emotion",
      "demo_ui": "GET /demo — try CBT + voice in the browser",
    },
  }, 200


_BROWSER_DEMO_HTML = """<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8"/>
  <meta name="viewport" content="width=device-width, initial-scale=1"/>
  <title>EmoTrack API demo</title>
  <style>
    body { font-family: system-ui, sans-serif; max-width: 720px; margin: 24px auto;
           padding: 0 16px; color: #1a1a1a; }
    h1 { font-size: 1.25rem; }
    h2 { font-size: 1rem; margin-top: 28px; border-bottom: 1px solid #ddd; padding-bottom: 6px; }
    label { display: block; margin-top: 10px; font-weight: 600; font-size: 0.85rem; }
    input[type=text], textarea { width: 100%; box-sizing: border-box; padding: 8px; margin-top: 4px; }
    button { margin-top: 12px; padding: 8px 16px; cursor: pointer; }
    pre { background: #f4f4f4; padding: 12px; overflow: auto; font-size: 12px;
          border-radius: 8px; white-space: pre-wrap; word-break: break-word; }
    .hint { font-size: 0.85rem; color: #555; margin-bottom: 16px; }
    .err { color: #b00020; }
  </style>
</head>
<body>
  <h1>EmoTrack API — browser demo</h1>
  <p class="hint">
    <strong>CBT</strong> uses your Flask server only (FreeCBT JSON + local logic). No Groq call.<br/>
    <strong>Speech-to-text</strong> runs inside <code>POST /voice/emotion</code>: Groq Whisper transcribes the clip,
    then wav2vec emotion runs on the server.
  </p>

  <h2>CBT — POST /cbt/intervention</h2>
  <label>emotion_label</label>
  <input type="text" id="cbt_emotion" value="sadness" placeholder="e.g. sadness, anxiety"/>
  <label>intensity (0–1)</label>
  <input type="text" id="cbt_intensity" value="0.6"/>
  <label>user_text (optional)</label>
  <textarea id="cbt_text" rows="3" placeholder="Short check-in text"></textarea>
  <button type="button" id="cbt_go">Run CBT</button>
  <pre id="cbt_out">…</pre>

  <h2>Voice — POST /voice/emotion (speech-to-text + emotion)</h2>
  <p class="hint">Upload a WAV (16 kHz mono preferred). Response includes <code>transcript</code> from Groq.</p>
  <input type="file" id="voice_file" accept="audio/*,.wav"/>
  <button type="button" id="voice_go">Analyze audio</button>
  <p id="voice_status"></p>
  <pre id="voice_out">…</pre>

  <script>
  async function runCbt() {
    const out = document.getElementById('cbt_out');
    out.textContent = 'Loading…';
    try {
      const res = await fetch('/cbt/intervention', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          emotion_label: document.getElementById('cbt_emotion').value,
          intensity: parseFloat(document.getElementById('cbt_intensity').value) || 0,
          user_text: document.getElementById('cbt_text').value,
        }),
      });
      const data = await res.json();
      out.textContent = JSON.stringify(data, null, 2);
    } catch (e) {
      out.innerHTML = '<span class="err">' + e + '</span>';
    }
  }
  async function runVoice() {
    const out = document.getElementById('voice_out');
    const st = document.getElementById('voice_status');
    const fileInput = document.getElementById('voice_file');
    if (!fileInput.files.length) {
      st.textContent = 'Choose an audio file first.';
      return;
    }
    st.textContent = 'Uploading (may take minutes on cold Render)…';
    out.textContent = '';
    try {
      const fd = new FormData();
      fd.append('audio', fileInput.files[0]);
      const res = await fetch('/voice/emotion', { method: 'POST', body: fd });
      const text = await res.text();
      try {
        out.textContent = JSON.stringify(JSON.parse(text), null, 2);
      } catch {
        out.textContent = text;
      }
      st.textContent = res.ok ? 'Done.' : 'HTTP ' + res.status;
    } catch (e) {
      st.textContent = '';
      out.innerHTML = '<span class="err">' + e + '</span>';
    }
  }
  document.getElementById('cbt_go').onclick = runCbt;
  document.getElementById('voice_go').onclick = runVoice;
  </script>
</body>
</html>
"""


@app.get("/demo")
def browser_demo() -> Response:
  """Simple HTML forms to call POST APIs and see JSON (GET-friendly for humans)."""
  return Response(_BROWSER_DEMO_HTML, mimetype="text/html; charset=utf-8")


@app.get("/health")
def health() -> tuple[dict, int]:
  return {"status": "ok"}, 200


@app.post("/cbt/intervention")
def cbt_intervention() -> tuple[dict, int]:
  """
  Request body (JSON):
  {
    "emotion_label": "sadness",
    "intensity": 0.7
  }
  Response (JSON):
  {
    "id": "...",
    "title": "...",
    "short_description": "...",
    "type": "...",
    "steps": ["...", "..."],
    "estimated_minutes": 5,
    "emotion_target": "sadness"
  }
  """
  data = request.get_json(silent=True) or {}
  emotion_label = data.get("emotion_label")
  intensity     = data.get("intensity", 0.0)
  user_text     = (data.get("user_text") or "").strip()

  try:
    intensity_val = float(intensity)
  except (TypeError, ValueError):
    intensity_val = 0.0

  intervention = select_intervention(emotion_label, intensity_val, user_text)
  return jsonify(intervention.to_dict()), 200


@app.post("/explain")
def explain() -> tuple[dict, int]:
  """
  LIME-based text explainability endpoint.

  Request body (JSON):
  { "text": "I feel so overwhelmed and stressed about the deadline." }

  Response (JSON):
  {
    "word_scores": { "overwhelmed": 0.82, "stressed": 0.71, "deadline": 0.34 },
    "predicted_emotion": "anxiety",
    "confidence": 0.89
  }

  word_scores only contains words with a positive contribution (i.e. they pushed
  the model TOWARD the predicted emotion).  Scores are normalised 0-1 where 1.0
  is the most influential word in this particular prediction.
  """
  data = request.get_json(silent=True) or {}
  text: str = (data.get("text") or "").strip()
  if not text:
    return jsonify({"error": "text is required"}), 400

  try:
    # ── Step 1: Baseline prediction ──────────────────────────────────────────
    baseline   = _predict_batch([text])[0]
    pred_idx   = int(np.argmax(baseline))
    pred_label = _EMOTION_LABELS[pred_idx]
    confidence = float(baseline[pred_idx])

    # ── Step 2: Identify content words (skip stop words) ─────────────────────
    _STOP_WORDS = {
      "i", "me", "my", "we", "our", "you", "your", "he", "she", "it", "they",
      "them", "his", "her", "its", "their", "this", "that", "these", "those",
      "a", "an", "the",
      "is", "am", "are", "was", "were", "be", "been", "being",
      "have", "has", "had", "do", "does", "did", "will", "would", "could",
      "should", "may", "might", "shall", "can", "need", "dare", "ought",
      "and", "but", "or", "nor", "so", "yet", "for", "as", "if", "than",
      "then", "because", "while", "although", "though", "since", "until",
      "to", "of", "in", "on", "at", "by", "up", "out", "about", "with",
      "from", "into", "through", "during", "before", "after", "above",
      "below", "between", "not", "no", "nor", "just", "also", "too",
      "very", "quite", "still", "already", "bit", "lot", "got", "get",
      "today", "yesterday", "tomorrow", "tonight", "morning", "evening",
      "go", "going", "went", "come", "came", "here", "there", "when",
      "where", "who", "which", "what", "how", "all", "each", "both",
      "few", "more", "most", "other", "some", "such", "only", "own",
      "same", "again", "further", "once", "now", "back", "away",
      "felt", "feel", "feeling",
    }

    words = text.split()
    content = [
      (i, w.lower().strip(".,!?;:'\"()-–—"))
      for i, w in enumerate(words)
      if w.lower().strip(".,!?;:'\"()-–—") not in _STOP_WORDS
      and len(w.lower().strip(".,!?;:'\"()-–—")) >= 3
    ]

    # ── Step 3: Two-component scoring ────────────────────────────────────────
    #
    # Component A — LOO drop (30 % weight):
    #   Removes the word from the full sentence, measures the confidence drop.
    #   Captures contextual contribution but misses redundant emotion words.
    #
    # Component B — Isolation score (70 % weight):
    #   Runs the word in isolation through the model.
    #   Captures each word's inherent emotional weight regardless of context,
    #   ensuring all emotion words are highlighted even when co-occurring.
    #
    # Final = 0.30 × norm(LOO) + 0.70 × norm(isolation)

    neutral_conf = float(_predict_batch(["."])[0][pred_idx])

    loo_drops:  Dict[str, float] = {}
    iso_scores: Dict[str, float] = {}

    for i, key in content:
      if not key:
        continue

      # Component A: LOO
      ablated = " ".join(w for j, w in enumerate(words) if j != i)
      if ablated.strip():
        drop = confidence - float(_predict_batch([ablated])[0][pred_idx])
        loo_drops[key] = max(loo_drops.get(key, 0.0), drop)

      # Component B: word in isolation
      iso_conf = float(_predict_batch([key])[0][pred_idx])
      iso_scores[key] = max(iso_scores.get(key, 0.0), iso_conf - neutral_conf)

    # Normalise each component independently to 0-1
    max_loo = max((v for v in loo_drops.values() if v > 0), default=1.0)
    max_iso = max((v for v in iso_scores.values() if v > 0), default=1.0)

    combined: Dict[str, float] = {}
    for key in {k for k in list(loo_drops) + list(iso_scores)}:
      loo_norm = max(loo_drops.get(key, 0.0), 0.0) / max_loo
      iso_norm = max(iso_scores.get(key, 0.0), 0.0) / max_iso
      score = 0.30 * loo_norm + 0.70 * iso_norm
      if score > 0:
        combined[key] = score

    # ── Step 4: Final normalisation + noise floor ─────────────────────────────
    max_combined = max(combined.values(), default=1.0)
    word_scores = {
      w: round(s / max_combined, 4)
      for w, s in combined.items()
      if s / max_combined > 0.05
    }

    return jsonify({
      "word_scores":       word_scores,
      "predicted_emotion": pred_label,
      "confidence":        round(confidence, 4),
    }), 200

  except Exception as exc:
    return jsonify({"error": str(exc)}), 500


def _compute_acoustic_features(
  audio: "np.ndarray", sr: int = 16000, transcript: str = ""
) -> Dict[str, Any]:
  """
  Extract pitch, energy, speech rate, and pause count from a mono audio array.

  All normalised values are in [0, 1] so the Flutter UI can render them
  directly as progress-bar fractions.
  """
  import numpy as np_local  # local alias to avoid shadowing module-level np

  duration_s = len(audio) / sr if sr > 0 else 1.0

  # ── Pitch (fundamental frequency via YIN) ────────────────────────────────
  try:
    import librosa as _lib
    f0 = _lib.yin(
      audio,
      fmin=_lib.note_to_hz("C2"),   # ~65 Hz
      fmax=_lib.note_to_hz("C7"),   # ~2093 Hz
      sr=sr,
    )
    voiced = f0[f0 > 0]
    if len(voiced) > 0:
      pitch_mean = float(np_local.mean(voiced))
      pitch_std  = float(np_local.std(voiced))
      # Normalise to 0-1 over the human voice range 65-500 Hz
      pitch_norm      = float(np_local.clip((pitch_mean - 65) / 435, 0.0, 1.0))
      # Stability: 1 = very stable (small variation relative to mean)
      pitch_stability = float(np_local.clip(1.0 - pitch_std / (pitch_mean + 1e-6), 0.0, 1.0))
      pitch_hz        = round(pitch_mean, 1)
    else:
      pitch_norm, pitch_stability, pitch_hz = 0.5, 0.5, 0.0
  except Exception:
    pitch_norm, pitch_stability, pitch_hz = 0.5, 0.5, 0.0

  # ── Energy (RMS) ──────────────────────────────────────────────────────────
  try:
    import librosa as _lib
    rms          = _lib.feature.rms(y=audio)[0]
    energy_mean  = float(np_local.mean(rms))
    # Typical conversational speech RMS ≈ 0.01–0.20; clip at 0.20 = max
    energy_norm  = float(np_local.clip(energy_mean / 0.20, 0.0, 1.0))
  except Exception:
    energy_norm = 0.5

  # ── Pauses (number of silent gaps) ───────────────────────────────────────
  try:
    import librosa as _lib
    intervals   = _lib.effects.split(audio, top_db=28)
    pause_count = max(0, len(intervals) - 1)
    # Normalise: ≥10 pauses → 1.0
    pauses_norm = float(min(pause_count / 10.0, 1.0))
  except Exception:
    pause_count, pauses_norm = 0, 0.0

  # ── Speech rate ───────────────────────────────────────────────────────────
  if transcript:
    word_count = len(transcript.split())
    wpm        = (word_count / duration_s) * 60 if duration_s > 0 else 0
    # Typical conversational range: 100–180 WPM; <80 = slow, >200 = fast
    speech_rate_norm = float(np_local.clip((wpm - 60) / 180, 0.0, 1.0))
    speech_rate_wpm  = round(wpm)
  else:
    # Fall back to zero-crossing rate as a proxy for articulation speed
    try:
      import librosa as _lib
      zcr              = _lib.feature.zero_crossing_rate(audio)[0]
      zcr_mean         = float(np_local.mean(zcr))
      speech_rate_norm = float(np_local.clip(zcr_mean / 0.15, 0.0, 1.0))
    except Exception:
      speech_rate_norm = 0.5
    speech_rate_wpm = None

  return {
    "pitch_hz":          pitch_hz,
    "pitch_norm":        round(pitch_norm, 3),
    "pitch_stability":   round(pitch_stability, 3),
    "energy_norm":       round(energy_norm, 3),
    "pause_count":       pause_count,
    "pauses_norm":       round(pauses_norm, 3),
    "speech_rate_norm":  round(speech_rate_norm, 3),
    "speech_rate_wpm":   speech_rate_wpm,
  }


@app.post("/voice/emotion")
def voice_emotion() -> tuple[dict, int]:
  """
  Speech Emotion Recognition using fine-tuned Wav2Vec 2.0.

  Request  : multipart/form-data, key "audio" — 16 kHz mono WAV preferred.
             Other formats (m4a, mp3, flac, …) are accepted; librosa
             resamples them automatically (requires ffmpeg for compressed
             codecs; WAV works without any extra system dependencies).

  Response :
  {
    "emotion":    "happy",
    "confidence": 0.91,
    "all_scores": {"angry": 0.02, ...},
    "transcript": "I felt stressed today...",
    "acoustic_features": {"pitch_hz": 182.3, "pitch_norm": 0.27, ...}
  }
  """
  if "audio" not in request.files:
    return jsonify({"error": "audio file is required (key: 'audio')"}), 400

  audio_file = request.files["audio"]

  import os
  import tempfile
  import librosa
  import torch

  filename = audio_file.filename or "clip.wav"
  suffix   = Path(filename).suffix or ".wav"
  tmp_fd, tmp_path = tempfile.mkstemp(suffix=suffix)
  os.close(tmp_fd)

  try:
    audio_file.save(tmp_path)

    # ── Step 1: Transcribe via Groq Whisper (non-blocking — failure is soft) ──
    transcript = _transcribe_audio(tmp_path)

    # ── Step 2: Voice Emotion Recognition via wav2vec2 ────────────────────────
    # Resample to 16 kHz mono — wav2vec2 requirement
    audio, _ = librosa.load(tmp_path, sr=16000, mono=True)

    feature_extractor, model = _get_wav2vec()

    inputs = feature_extractor(
      audio,
      sampling_rate=16000,
      return_tensors="pt",
      padding=True,
    )

    with torch.no_grad():
      # Our custom model returns (batch, num_labels) logits directly —
      # mean-pooling over time is handled inside the model's forward().
      logits = model(inputs.input_values)
      probs  = torch.nn.functional.softmax(logits, dim=-1)[0]

    pred_idx   = int(torch.argmax(probs).item())
    pred_label = model.config.id2label[pred_idx]
    confidence = float(probs[pred_idx].item())

    all_scores = {
      model.config.id2label[i]: round(float(p.item()), 4)
      for i, p in enumerate(probs)
    }

    # ── Step 3: Acoustic Feature Extraction ───────────────────────────────────
    acoustic = _compute_acoustic_features(audio, sr=16000, transcript=transcript)

    return jsonify({
      "emotion":           pred_label,
      "confidence":        round(confidence, 4),
      "all_scores":        all_scores,
      "transcript":        transcript,
      "acoustic_features": acoustic,
    }), 200

  except Exception as exc:
    return jsonify({"error": str(exc)}), 500

  finally:
    try:
      os.unlink(tmp_path)
    except OSError:
      pass


if __name__ == "__main__":
  _debug = os.environ.get("FLASK_DEBUG", "").lower() in ("1", "true", "yes")
  app.run(host="0.0.0.0", port=_PORT, debug=_debug)
