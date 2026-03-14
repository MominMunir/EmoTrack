# EmoTrack

AI-powered emotional wellness and therapy-support platform for stress, anxiety, emotional burnout, and mood instability. EmoTrack uses **multimodal** emotion analysis (text, voice, and visual cues), **explainable** feedback (XAI), and **personalized CBT-based micro-interventions** to support emotional self-awareness and healthy coping. It does not perform clinical diagnosis or replace licensed mental health professionals.

---

## Objectives

- Enhance emotional self-awareness through **multimodal emotion detection** (text, voice, face, body language).
- Provide **transparent, explainable** emotional feedback using XAI techniques (e.g. word highlighting, LIME-style scores).
- Support healthy coping via **personalized CBT-based micro-interventions** (breathing, grounding, cognitive reframing).
- Detect **early warning signs** of emotional distress using predictive analytics.
- Ensure user safety through **crisis detection and human–AI escalation** where needed.
- Maintain **ethical boundaries**: no diagnosis or medical treatment recommendations.

---

## System modules

1. **Text & Voice Emotion Analysis** — Text/voice emotion detection, explainability & word highlighting, rule-based CBT interventions.
2. **Visual Emotion Analysis** — Facial emotion recognition, body language analysis, crisis detection & referral.
3. **Behavioral & Multimodal** — Eye/head tracking, multimodal fusion (text + voice + vision), audio-visual explainability.
4. **Mental Health Insights & Human Support** — Predictive analytics, trigger/pattern insights, high-risk emotion alerts.

*This repository currently implements Module 1 (text + voice emotion, explainability, CBT) with a Flutter mobile UI and Python Flask backend.*

---

## Tech stack

- **Mobile:** Flutter (Dart) — emotion check-in, voice recording, CBT flow, on-device text emotion (TFLite).
- **Backend:** Python Flask — `/explain` (LIME-style), `/cbt/intervention`, `/voice/emotion` (Wav2Vec2 SER + Groq Whisper).
- **Assets:** Emotion model tokenizer and metadata; TFLite models excluded via `.gitignore`.

---

## Quick links

- **[Implementation guide](Implementation_guide.md)** — Setup, Conda/venv, Groq API key, Flutter backend URLs, and collaborator checklist.

---

## Repo structure

| Path | Description |
|------|-------------|
| `lib/` | Flutter app (screens, widgets, on-device classifier, CBT API client) |
| `backend/` | Flask API (emotion, explainability, CBT, voice SER, transcription) |
| `assets/` | Emotion model tokenizer and metadata (TFLite binaries gitignored) |

See [Implementation_guide.md](Implementation_guide.md) for clone, run, and environment steps.

---

## Collaborators

-Momin Munir 
-Zuhaak Ahmad
-Omer Afzal