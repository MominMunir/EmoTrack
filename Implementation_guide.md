# EmoTrack — Implementation Guide

Multimodal emotion tracking app built with Flutter (mobile UI) and a Python Flask backend (text + voice emotion analysis, explainability, and CBT recommendations).

This guide explains how to:

- **Run the Flutter app**
- **Run the Flask backend**
- **Configure your own Groq API key (Whisper speech‑to‑text)**

> Note: API keys and local environment files are **not committed** to git. Each collaborator must create their own `.env` with their Groq key.

---

## Prerequisites

- **Flutter** (3.x) and **Dart** installed  
  See the [Flutter install docs](https://docs.flutter.dev/get-started/install) for your OS.
- **Python 3.11.15** (for the backend)
- **pip** for installing Python packages
- **Conda** (Recommended) — [Miniconda](https://docs.conda.io/en/latest/miniconda.html) or Anaconda
- Optional: **virtualenv** / `python -m venv` if not using Conda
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

You can use either **Conda** or **venv** for the Python environment.

### 2.1a Create environment with Conda (recommended)

```bash
cd backend

# Create a new conda environment (Python 3.11)
conda create -n emotrack python=3.11.15 -y

# Activate the environment
# Windows (Anaconda Prompt or PowerShell)
conda activate emotrack

# macOS / Linux
conda activate emotrack
```

Then install dependencies (same as 2.2 below):

```bash
pip install --upgrade pip
pip install -r requirements.txt
```

To leave the environment later: `conda deactivate`.

### 2.1b Create environment with venv (alternative)

```bash
cd backend
python -m venv .venv

# Windows (PowerShell)
.venv\Scripts\Activate.ps1

# macOS / Linux
source .venv/bin/activate
```

### 2.2 Install backend dependencies

If you skipped the inline `pip install` in 2.1a:

```bash
cd backend
pip install --upgrade pip
pip install -r requirements.txt
```

This pulls in Flask, TensorFlow Lite, transformers, PyTorch, librosa, and the Groq client library.

### 2.3 Configure your Groq API key

The backend uses **Groq Whisper (whisper-large-v3-turbo)** for speech‑to‑text in `/voice/emotion`.

1. Create (or log in to) your [Groq](https://console.groq.com/) account and generate an API key.
2. In `backend/`, create a file named `.env` (this file is gitignored):

   ```bash
   cd backend
   echo GROQ_API_KEY=sk_your_key_here > .env
   ```

   **Windows (PowerShell):**

   ```powershell
   cd backend
   "GROQ_API_KEY=sk_your_key_here" | Out-File -FilePath .env -Encoding utf8
   ```

3. Alternatively, set the variable in your shell (session-only unless you add to profile):

   ```bash
   # Windows (PowerShell)
   $env:GROQ_API_KEY = "sk_your_key_here"

   # macOS / Linux
   export GROQ_API_KEY="sk_your_key_here"
   ```

   With **Conda**, you can set it only when the env is active:

   ```bash
   conda activate emotrack
   conda env config vars set GROQ_API_KEY=sk_your_key_here
   conda deactivate
   conda activate emotrack   # variable is now set in this env
   ```

The backend reads:

- `GROQ_API_KEY` → used in `backend/app.py` to initialise the Groq client.

> If `GROQ_API_KEY` is **not** set, `/voice/emotion` will still run the wav2vec2 **voice emotion** and acoustic features, but transcription will silently fail and the `transcript` field will be empty.

### 2.4 Run the backend server (local dev)

From `backend/` with your environment (Conda or venv) activated:

```bash
python app.py
```

The dev server binds to **all interfaces** and uses:

- **Host:** `0.0.0.0`
- **Port:** `PORT` from the environment if set (Render/Railway set this), otherwise **5000**.

Optional: `FLASK_DEBUG=true` enables Flask debug mode when running `python app.py`.

You can test it quickly:

```bash
curl http://localhost:5000/health
# → {"status": "ok"}
```

Make sure the **public or local URL** you put in the Flutter app (next section) matches where the API is reachable from the device (localhost vs LAN vs HTTPS).

### 2.5 Deploy the backend (Render / Railway / similar)

For a backend that stays up without your PC, deploy the `backend/` directory as a **web service** and run **Gunicorn** (included in `requirements.txt`), not the Flask dev server.

- **Start command (example):** from `backend/`, `gunicorn app:app --bind 0.0.0.0:$PORT --workers 1 --threads 2 --timeout 300`  
  A `Procfile` and `start.sh` are provided under `backend/` for convenience.
- **Environment variables:** set at least `GROQ_API_KEY` (and `PORT` is usually injected by the host).
- **Python version on Render:** Services created **on or after 2026-02-11** default to **Python 3.14.x** if you do nothing. Render does **not** use `backend/runtime.txt` (that is Heroku-style). Pin the runtime using either:
  - **`.python-version` at the git repo root** (this repo includes one, e.g. `3.11.15`), or  
  - the **`PYTHON_VERSION`** environment variable in the Render dashboard (must be a full version like `3.11.15`).
- **Flutter:** point `BACKEND_BASE_URL` at your HTTPS origin, e.g. `https://your-app.onrender.com` (no trailing slash).

> **Note:** This stack (PyTorch, Transformers, TensorFlow, models) is large and cold starts can be slow; pick a plan with enough RAM/CPU and a generous HTTP timeout for `/voice/emotion`.

---

## 3. Flutter app setup

Back in the repo root:

```bash
cd ..
flutter pub get
```

### 3.1 Configure the backend base URL in Flutter (no hardcoded LAN IPs)

All HTTP calls use one place: `lib/config/backend_config.dart`, which reads **`BACKEND_BASE_URL`** from Dart compile-time defines.

**Default (physical device friendly):** if you omit `--dart-define`, the app targets the deployed API at **`https://emotrack.onrender.com`**. That avoids `127.0.0.1`, which on a **real phone** means the phone itself (not your PC), and leads to **connection refused**.

**Local Flask on this machine:**

```bash
flutter run --dart-define=BACKEND_BASE_URL=http://127.0.0.1:5000
```

**Android emulator → host machine:**

```bash
flutter run --dart-define=BACKEND_BASE_URL=http://10.0.2.2:5000
```

**Another deployed URL:** pass your own origin the same way.

**Release / CI builds:** `String.fromEnvironment` bakes in at compile time — rebuild after changing defines. For a different production host, use `--dart-define=BACKEND_BASE_URL=https://...` when running `flutter build apk` / `flutter build ios`.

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
2. **Set up the backend** (choose one):
   - **Conda:** `cd backend` → `conda create -n emotrack python=3.10 -y` → `conda activate emotrack` → `pip install -r requirements.txt`
   - **venv:** `cd backend` → `python -m venv .venv` → activate (`.venv\Scripts\Activate.ps1` or `source .venv/bin/activate`) → `pip install -r requirements.txt`
3. **Get their own Groq API key** and set `GROQ_API_KEY`:
   - Create `backend/.env` with `GROQ_API_KEY=...` (recommended), or
   - Export the env var in their shell, or use `conda env config vars set GROQ_API_KEY=...` when using Conda.
4. **Run the backend** locally with `python app.py`, or deploy with Gunicorn (see §2.5).
5. **Point the Flutter app at the API** using `--dart-define=BACKEND_BASE_URL=...` (see §3.1); do not hardcode LAN IPs in source.
6. **Run the Flutter app**: `flutter run` (add `--dart-define=...` as needed).

After these steps, text + voice emotion analysis and CBT recommendations should work end‑to‑end.

---

## 5. Notes on secrets and git

- `.gitignore` is configured to ignore:
  - `.env` files
  - Virtual environments (`.venv/`, `venv/`, `env/`)
  - Conda envs are typically outside the repo; never commit them.
  - Large model binaries (`*.tflite`, `*.pt`, etc.)
  - IDE and build artifacts
- **Never commit your Groq API key or other credentials** into source files or tracked config.

If a key is ever accidentally committed, **rotate it immediately** in the provider dashboard and push a commit removing the secret from the code.
