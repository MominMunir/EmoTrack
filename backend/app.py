from __future__ import annotations

from dataclasses import asdict, dataclass
from io import BytesIO
import json
import os
import threading
from pathlib import Path
from typing import Any, Dict, List, Optional

from dotenv import load_dotenv

import numpy as np

_BACKEND_DIR = Path(__file__).resolve().parent
load_dotenv(_BACKEND_DIR / ".env")
import requests
from flask import Flask, jsonify, request
from flask_cors import CORS

# Groq Whisper - for private/testing repos only; prefer env on shared hosts.
# Set ``GROQ_API_KEY`` in the environment to override (e.g. Render).
_GROQ_API_KEY_INLINE = ""


def _groq_api_key() -> str:
  env = (os.getenv("GROQ_API_KEY") or "").strip().strip('"').strip("'")
  if env:
    return env
  return (_GROQ_API_KEY_INLINE or "").strip().strip('"').strip("'")


app = Flask(__name__)
app.config['MAX_CONTENT_LENGTH'] = 20 * 1024 * 1024
CORS(app)
try:
  from .firebase_auth_guard import register_auth_guard
except ImportError:
  from firebase_auth_guard import register_auth_guard
register_auth_guard(app)

# ── Groq Whisper (Speech-to-Text) ─────────────────────────────────────────────
_groq_client: Optional[Any] = None


def _get_groq():
  """
  Lazily initialise the Groq client (only imported when first called).
  Requires ``GROQ_API_KEY`` env var or ``_GROQ_API_KEY_INLINE`` in this module.
  """
  global _groq_client
  if _groq_client is None:
    key = _groq_api_key()
    if not key:
      raise RuntimeError(
        "Groq API key missing: set GROQ_API_KEY or _GROQ_API_KEY_INLINE in app.py",
      )
    from groq import Groq
    _groq_client = Groq(api_key=key, timeout=10.0, max_retries=0)
  return _groq_client


def _groq_transcription_to_text(transcription: Any) -> str:
  """Normalize Groq SDK responses (str, model with ``.text``, dict, model_dump)."""
  if transcription is None:
    return ""
  if isinstance(transcription, str):
    return transcription.strip()
  text = getattr(transcription, "text", None)
  if isinstance(text, str) and text.strip():
    return text.strip()
  model_dump = getattr(transcription, "model_dump", None)
  if callable(model_dump):
    try:
      data = model_dump()
      if isinstance(data, dict):
        t = data.get("text")
        if isinstance(t, str):
          return t.strip()
    except Exception:
      pass
  if isinstance(transcription, dict):
    raw = transcription.get("text")
    if isinstance(raw, str):
      return raw.strip()
  return ""


def _transcribe_audio(audio_path: str) -> str:
  """
  Transcribe an audio file using Groq's Whisper-large-v3-turbo endpoint.
  Returns the transcript text, or an empty string if transcription fails.
  """
  if not _groq_api_key():
    app.logger.warning("GROQ_API_KEY is not set; speech-to-text is disabled.")
    return ""

  path = Path(audio_path)
  try:
    audio_bytes = path.read_bytes()
  except OSError as exc:
    app.logger.warning("Could not read audio for transcription: %s", exc)
    return ""

  if len(audio_bytes) < 256:
    app.logger.warning("Audio too short for transcription (%s bytes).", len(audio_bytes))
    return ""

  try:
    client = _get_groq()
    name = path.name or "audio.wav"
    if "." not in name:
      name = f"{name}.wav"

    try:
      transcription = client.audio.transcriptions.create(
        model="whisper-large-v3-turbo",
        file=(name, BytesIO(audio_bytes)),
        language="en",
      )
    except Exception:
      with open(audio_path, "rb") as fh:
        transcription = client.audio.transcriptions.create(
          model="whisper-large-v3-turbo",
          file=fh,
          language="en",
        )
    out = _groq_transcription_to_text(transcription)
    if not out:
      app.logger.warning(
        "Groq returned empty transcript (type=%s).",
        type(transcription).__name__,
      )
    return out
  except Exception as exc:
    app.logger.warning("Groq transcription failed: %s", exc, exc_info=True)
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
# "classifier.dense.*" and "classifier.out_proj.*" - a two-layer head that sits
# on top of the mean-pooled last hidden state.
#
# Neither Wav2Vec2ForCTC nor Wav2Vec2ForSequenceClassification matches those
# weight names, so both silently drop the classifier and initialise random
# weights instead.  The custom class below reproduces the exact architecture.
#
_WAV2VEC_MODEL_ID          = "r-f/wav2vec-english-speech-emotion-recognition"
_wav2vec_model:             Optional[Any] = None
_wav2vec_feature_extractor: Optional[Any] = None
_wav2vec_lock = threading.Lock()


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


def _voice_checkpoint_state_dict() -> dict:
  """Translate the selected legacy checkpoint before Transformers audits keys.

  Torch's modern load hook can translate these keys, but Transformers 4.40's
  missing-key initialization happens before that hook. Explicit translation
  makes complete encoder restoration testable, without changing the tensors.
  """
  import torch
  from huggingface_hub import hf_hub_download
  path = hf_hub_download(_WAV2VEC_MODEL_ID, filename='pytorch_model.bin')
  state = torch.load(path, map_location='cpu', weights_only=True)
  prefix = 'wav2vec2.encoder.pos_conv_embed.conv.'
  for old, new in (('weight_g', 'parametrizations.weight.original0'),
                   ('weight_v', 'parametrizations.weight.original1')):
    old_key, new_key = prefix + old, prefix + new
    if old_key in state:
      if new_key in state:
        raise RuntimeError('Speech checkpoint has ambiguous weight-normalization keys')
      state[new_key] = state.pop(old_key)
  return state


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
    loaded_model, loading = ModelClass.from_pretrained(
      _WAV2VEC_MODEL_ID, state_dict=_voice_checkpoint_state_dict(), output_loading_info=True
    )
    required_head = {'classifier.dense.weight', 'classifier.dense.bias',
                     'classifier.out_proj.weight', 'classifier.out_proj.bias'}
    if required_head.intersection(loading.get('missing_keys', [])) or loading.get('mismatched_keys'):
      raise RuntimeError('Speech checkpoint classifier did not load correctly; refusing random predictions')
    if loading.get('missing_keys') or loading.get('unexpected_keys') or loading.get('error_msgs'):
      raise RuntimeError('Speech checkpoint did not restore the complete model: '
                         f"missing={loading.get('missing_keys', [])}, "
                         f"unexpected={loading.get('unexpected_keys', [])}, "
                         f"errors={loading.get('error_msgs', [])}")
    if set(loaded_model.config.id2label.values()) != {'angry', 'disgust', 'fear', 'happy', 'neutral', 'sad', 'surprise'}:
      raise RuntimeError('Speech checkpoint labels do not match the app contract')
    loaded_model.eval()
    _wav2vec_model = loaded_model
  return _wav2vec_feature_extractor, _wav2vec_model


def _get_runner() -> Any:
  """
  Returns a cached TFLite signature runner.
  Uses the 'serving_default' signature (same as test_quantized_tflite.py).
  """
  global _tflite_interpreter
  if _tflite_interpreter is None:
    import tensorflow as tf  # lazy import - only loaded when /explain is called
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
  array of class probabilities - one row per text.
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
  No ML - pure string heuristics.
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
      "Plan one very small action - even 5 minutes - that aligns with something "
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
      f"Write the exact thought you had - what did {trigger} mean to you in that moment?",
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
      "Write three things - people, choices, or circumstances - that made this moment possible."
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
      (i, w.lower().strip(".,!?;:'\"()-–-"))
      for i, w in enumerate(words)
      if w.lower().strip(".,!?;:'\"()-–-") not in _STOP_WORDS
      and len(w.lower().strip(".,!?;:'\"()-–-")) >= 3
    ]

    # ── Step 3: Two-component scoring ────────────────────────────────────────
    #
    # Component A - LOO drop (30 % weight):
    #   Removes the word from the full sentence, measures the confidence drop.
    #   Captures contextual contribution but misses redundant emotion words.
    #
    # Component B - Isolation score (70 % weight):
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


def _compute_acoustic_features(audio: "np.ndarray", sr: int = 16000, transcript: str = "") -> Dict[str, Any]:
  try:
    from .audio_features import compute_acoustic_features
  except ImportError:
    from audio_features import compute_acoustic_features
  return compute_acoustic_features(audio, sr, transcript)


def _voice_chunks(audio):
  limit = 6 * 16000
  bounds = [(i, min(i + limit, len(audio))) for i in range(0, len(audio), limit)]
  if len(bounds) > 1 and bounds[-1][1] - bounds[-1][0] < 16000:
    bounds[-2] = (bounds[-2][0], bounds[-1][1])
    bounds.pop()
  return [(start, end) for start, end in bounds if end - start >= 16000
          and float(np.sqrt(np.mean(audio[start:end].astype(np.float64) ** 2))) >= .002]


def _voice_scores(audio, bounds, extractor, model, deadline=None, chunk_cache=None):
  import torch
  import time
  distributions, weights = [], []
  for start, end in bounds:
    if deadline is not None and time.monotonic() >= deadline:
      raise TimeoutError('Optional explanation exceeded its processing budget')
    chunk = audio[start:end]
    cached = None if chunk_cache is None else chunk_cache['entries'].get((start, end))
    if cached is not None and np.array_equal(chunk, cached[0]):
      distributions.append(cached[1])
      weights.append(len(chunk))
      chunk_cache['reused_chunks'] += 1
      continue
    inputs = extractor(chunk, sampling_rate=16000, return_tensors="pt", padding=True)
    with torch.inference_mode():
      logits = model(inputs.input_values)
      if logits.shape != (1, 7) or not torch.isfinite(logits).all():
        raise RuntimeError("Invalid speech-model output")
      distribution = torch.softmax(logits, dim=-1)[0].cpu().numpy()
      distributions.append(distribution)
      if chunk_cache is not None:
        chunk_cache['model_chunk_evaluations'] += 1
        if cached is None:
          chunk_cache['entries'][(start, end)] = (chunk.copy(), distribution.copy())
      weights.append(len(chunk))
  if not distributions:
    raise ValueError("No usable audio chunk")
  scores = np.average(distributions, axis=0, weights=weights)
  return {model.config.id2label[i]: float(p) for i, p in enumerate(scores)}


def _predict_voice(audio: "np.ndarray") -> Dict[str, float]:
  # Original six-second chunk policy is shared with explanations.
  with _wav2vec_lock:
    extractor, model = _get_wav2vec()
    return _voice_scores(audio, _voice_chunks(audio), extractor, model)


class ExplanationBaselineMismatch(RuntimeError):
  pass


def _explain_voice(audio, expected):
  import time
  try:
    from .audio_explainability import explain_audio
  except ImportError:
    from audio_explainability import explain_audio
  with _wav2vec_lock:
    deadline = time.monotonic() + 55
    extractor, model = _get_wav2vec()
    bounds = _voice_chunks(audio)  # Freeze eligibility, including silence skips.
    # Request-local cache. Masking one interval only changes overlapping chunks;
    # reuse the EXACT original predictions for byte-identical other chunks.
    chunk_cache = {'entries': {}, 'model_chunk_evaluations': 0, 'reused_chunks': 0}
    predict = lambda samples: _voice_scores(samples, bounds, extractor, model,
                                           deadline=deadline, chunk_cache=chunk_cache)
    baseline = predict(audio)
    if set(baseline) != set(expected) or any(abs(baseline[k] - expected[k]) > 1e-5 for k in baseline):
      raise ExplanationBaselineMismatch("Explanation baseline differs from classified recording")
    report = explain_audio(audio, predict, baseline)
    report['model_id'] = _WAV2VEC_MODEL_ID
    report['chunk_policy'] = 'original eligible chunks and duration weights frozen'
    report['inference_work'] = {k: chunk_cache[k] for k in ('model_chunk_evaluations', 'reused_chunks')}
    return report


@app.post("/voice/emotion")
def voice_emotion() -> tuple[dict, int]:
  """Raw-waveform SER and separate acoustic observations. No pitch-to-emotion rules."""
  if "audio" not in request.files:
    return jsonify({"error": "audio file is required (key: 'audio')"}), 400
  import tempfile
  import librosa
  import time
  started = time.monotonic()
  timings = {}
  def mark(stage, since):
    timings[stage] = round((time.monotonic() - since) * 1000, 3)
  def success(result):
    mark('total', started)
    result['api_version'] = 'voice_diagnostics_v2'
    result['timings_ms'] = timings
    return jsonify(result), 200
  audio_file = request.files["audio"]
  suffix = Path(audio_file.filename or "clip.wav").suffix or ".wav"
  fd, path = tempfile.mkstemp(suffix=suffix)
  os.close(fd)
  try:
    audio_file.save(path)
    try:
      phase = time.monotonic()
      # Decode at most 36 seconds, sufficient to reject clips over the 35-second limit.
      audio, _ = librosa.load(path, sr=16000, mono=True, duration=36)
      mark('decode', phase)
      phase = time.monotonic()
      acoustic = _compute_acoustic_features(audio, 16000)
      mark('acousticMeasurements', phase)
    except (ValueError, RuntimeError, OSError) as exc:
      return jsonify({"error": "Cannot decode a valid audio recording. Use a mono WAV file."}), 400
    result = {"emotion": "unknown", "confidence": 0.0, "all_scores": {},
              "transcript": "", "acoustic_features": acoustic,
              "model_id": _WAV2VEC_MODEL_ID, "model_status": "not_run",
              "status": "poor_quality", "warnings": list(acoustic["warnings"]),
              "interpretation": "Estimated vocal expression, not a diagnosis or proof of emotion."}
    explain = request.form.get('explain') == '1'
    if explain:
      result['explanation'] = {'status': 'not_eligible'}
    if not acoustic["quality_usable"]:
      result["warnings"] = acoustic["quality_blockers"] + result["warnings"]
      return success(result)
    try:
      phase = time.monotonic()
      try:
        scores = _predict_voice(audio)
      finally:
        mark('voiceInference', phase)
      ranked = sorted(scores.items(), key=lambda item: item[1], reverse=True)
      label, confidence = ranked[0]
      # Provisional gate: correctness must still be tested on unseen speakers.
      reliable = confidence >= .50 and confidence - ranked[1][1] >= .10
      result.update(emotion=label, confidence=round(confidence, 6),
                    all_scores={k: round(v, 6) for k, v in scores.items()},
                    model_status="ready", status="accepted" if reliable else "uncertain")
      if explain and reliable:
        phase = time.monotonic()
        try:
          result['explanation'] = _explain_voice(audio, scores)
        except TimeoutError:
          result['explanation'] = {'status': 'processing_budget_exceeded'}
        except ExplanationBaselineMismatch:
          result['explanation'] = {'status': 'baseline_mismatch'}
        except ValueError:
          result['explanation'] = {'status': 'invalid_model_output'}
        except Exception:
          app.logger.exception("Optional voice explanation unavailable")
          result['explanation'] = {'status': 'server_error'}
        finally:
          mark('audioExplanation', phase)
    except Exception:
      app.logger.exception("Speech model unavailable")
      result.update(model_status="unavailable", status="unavailable")
      result["warnings"].append("Speech model unavailable. Acoustic observations are still shown; no emotion evidence was saved.")
    # Optional STT never supplies the vocal emotion label.
    # This endpoint requires the local server; cloud STT needs internet and an API key.
    phase = time.monotonic()
    transcript = '' if request.form.get('explanation_only') == '1' else _transcribe_audio(path)
    mark('transcription', phase)
    result["transcript"] = transcript
    if transcript:
      # Reuse measured features: do not run pYIN twice.
      import re
      words = len(re.findall(r"\b[\w']+\b", transcript))
      wpm = round(words * 60 / acoustic["duration_seconds"])
      acoustic["speech_rate_wpm"] = wpm
      acoustic["speech_rate_norm"] = round(float(np.clip((wpm - 60) / 180, 0, 1)), 3)
      acoustic["speech_rate_available"] = True
      acoustic["warnings"] = [w for w in acoustic["warnings"] if not w.startswith("Speech speed unavailable")]
      result["warnings"] = [w for w in result["warnings"] if not w.startswith("Speech speed unavailable")]
    return success(result)
  except Exception:
    app.logger.exception("Voice analysis failed")
    return jsonify({"error": "Voice analysis failed. Please retry with a clear WAV recording."}), 500
  finally:
    try:
      os.unlink(path)
    except OSError:
      pass

if __name__ == "__main__":
  if os.environ.get('EMOTRACK_WARM_VOICE') == '1':
    print('Loading the speech model before accepting requests...')
    _get_wav2vec()
    print('Speech checkpoint loaded. This verifies loading, not prediction accuracy.')
  app.run(host="0.0.0.0", port=5000,
          debug=os.environ.get('FLASK_DEBUG') == '1')
