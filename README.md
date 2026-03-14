emotrack
========

Multimodal emotion tracking app built with Flutter (mobile UI) and a Python Flask backend (text + voice emotion analysis, explainability, and CBT recommendations).

This guide explains how to:

- **Run the Flutter app**
- **Run the Flask backend**
- **Configure your own Groq API key (Whisper speech‑to‑text)**
- Get teammates set up quickly on a fresh clone.

> Note: API keys and local environment files are **not committed** to git. Each collaborator must create their own `.env` with their Groq key.

---

## Prerequisites

- **Flutter** (3.x) and **Dart** installed  
  See the [Flutter install docs](https://docs.flutter.dev/get-started/install) for your OS.
- **Python 3.10+** (for the backend)
- **pip** for installing Python packages
- (Recommended) **virtualenv** / `python -m venv`
- Optional but recommended for some audio formats: **ffmpeg** installed and on your `PATH`

---

## 1. Clone the repository

```bash
git clone <your-github-url>.git
cd emotrack
```

All paths below assume you are in the repo root (`emotrack`).

---

## 2. Backend setup (Flask + Groq Whisper)

The backend lives in the `backend` directory and exposes:

- `/explain` – LIME‑style text explainability for the DistilBERT emotion model
- `/cbt/intervention` – CBT exercise recommendation
- `/voice/emotion` – Voice emotion recognition + acoustic features + optional transcript

### 2.1 Create a virtual environment

```bash
cd backend
python -m venv .venv

# Windows (PowerShell)
.venv\Scripts\Activate.ps1

# macOS / Linux
source .venv/bin/activate
```

### 2.2 Install backend dependencies

```bash
pip install --upgrade pip
pip install -r requirements.txt
```

This pulls in Flask, TensorFlow Lite, transformers, PyTorch, librosa, and the Groq client library.

### 2.3 Configure your Groq API key

The backend uses **Groq Whisper (whisper-large-v3-turbo)** for speech‑to‑text in `/voice/emotion`.

1. Create (or log in to) your Groq account and generate an API key.
2. In `backend/`, create a file named `.env` (this file is gitignored):

   ```bash
   cd backend
   echo GROQ_API_KEY=sk_your_key_here > .env
   ```

3. Alternatively, you can export the variable directly in your shell:

   ```bash
   # Windows PowerShell
   setx GROQ_API_KEY "sk_your_key_here"

   # macOS / Linux (session-only)
   export GROQ_API_KEY="sk_your_key_here"
   ```

The backend reads this variable via:

- `GROQ_API_KEY` → used in `backend/app.py` to initialise the Groq client.

> If `GROQ_API_KEY` is **not** set, `/voice/emotion` will still run the wav2vec2 **voice emotion** and acoustic features, but transcription will silently fail and the `transcript` field will be empty.

### 2.4 Run the backend server

From `backend/` with the virtualenv activated:

```bash
python app.py
```

By default this starts Flask on:

- `http://0.0.0.0:5000`

You can test it quickly:

```bash
curl http://localhost:5000/health
# → {"status": "ok"}
```

Make sure this port/host matches the URLs used in the Flutter app (next section).

---

## 3. Flutter app setup

Back in the repo root:

```bash
cd ..
flutter pub get
```

### 3.1 Configure backend base URLs in Flutter

Two Dart files reference the backend:

- `lib/screens/emotion_checkin_screen.dart`
  - Constant: `kCbtApiBaseUrl`
- `lib/screens/voice_analysis_screen.dart`
  - Constant: `_kVoiceApiBase`

On your machine, set both of these to point to wherever the Flask backend is running, for example:

```dart
// emotion_checkin_screen.dart
const String kCbtApiBaseUrl = 'http://192.168.0.192:5000';

// voice_analysis_screen.dart
const String _kVoiceApiBase = 'http://192.168.0.192:5000';
```

Use:

- `http://10.0.2.2:5000` for Android emulators (maps to host `localhost`)
- Your machine’s LAN IP (e.g. `http://192.168.x.x:5000`) for physical devices on the same Wi‑Fi

Each collaborator should update these constants locally to match their setup.

### 3.2 Run the Flutter app

With a device/emulator connected:

```bash
flutter run
```

The app will:

- Call `/explain` and `/cbt/intervention` for text‑based check‑ins
- Call `/voice/emotion` for voice check‑ins (requires backend + Groq API key)

---

## 4. Collaborator quick-start checklist

For any teammate pulling this repo from GitHub:

1. **Clone the repo** and run `flutter pub get`.
2. **Set up the backend**:
   - `cd backend`
   - Create virtualenv: `python -m venv .venv` and activate it.
   - `pip install -r requirements.txt`.
3. **Get their own Groq API key** and set `GROQ_API_KEY`:
   - Create `backend/.env` with `GROQ_API_KEY=...` (recommended), or
   - Export the env var in their shell.
4. **Run the backend**: `python app.py`.
5. **Update Flutter base URLs** in:
   - `lib/screens/emotion_checkin_screen.dart` (`kCbtApiBaseUrl`)
   - `lib/screens/voice_analysis_screen.dart` (`_kVoiceApiBase`)
6. **Run the Flutter app**: `flutter run`.

After these steps, text + voice emotion analysis and CBT recommendations should work end‑to‑end.

---

## 5. Notes on secrets and git

- `.gitignore` is configured to ignore:
  - `.env` files
  - Virtual environments (`.venv/`, `venv/`, `env/`)
  - Large model binaries (`*.tflite`, `*.pt`, etc.)
  - IDE and build artifacts
- **Never commit your Groq API key or other credentials** into source files or tracked config.

If a key is ever accidentally committed, **rotate it immediately** in the provider dashboard and push a commit removing the secret from the code.

