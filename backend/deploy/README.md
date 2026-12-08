# EC2 private serving stage

## Updating and restoring the working AWS backend

Run these in PowerShell from the local repository:

```powershell
$deployment = @{
    ServerAddress = 'api.example.com'
    KeyPath = 'C:\path\to\server-key.pem'
}

# Preview without uploading or restarting:
.\backend\deploy\Update-Backend.ps1 @deployment -WhatIf

# Normal Python/API code update:
.\backend\deploy\Update-Backend.ps1 @deployment

# Only when requirements changed (builds a separate virtual environment):
.\backend\deploy\Update-Backend.ps1 @deployment -InstallDependencies

# Restore the previous successful scripted deployment:
.\backend\deploy\Restore-Backend.ps1 @deployment
```

Replace the example host and key path with your own values. The SSH user is
`ubuntu`. Keep the private key outside the repository.
If execution policy blocks the script, use a per-invocation override, e.g.
`powershell -NoProfile -ExecutionPolicy Bypass -File .\backend\deploy\Update-Backend.ps1 -ServerAddress api.example.com -KeyPath C:\path\to\server-key.pem`.
Do not loosen your SSH key permissions or disable SSH host verification.

### What the update changes

1. Uploads only top-level `backend/*.py`, `backend/tests/*.py`, the two backend
   requirements files, and `freecbt_en_cache.json` if present. **No `.env`, PEM,
   Firebase credentials, models, mobile files, or deployment configs are uploaded.**
2. Creates a new immutable source directory under `/home/ubuntu/emotrack-releases/`.
   Existing model assets and any server-side `backend/.env` are linked, not copied
   or modified. The Hugging Face offline cache remains in its existing location.
3. For unchanged requirements, links the existing dependency environment without
   installing anything into it. Changed requirements require `-InstallDependencies`:
   a separate venv is created with CPU Torch 2.5.1, then the requirements are
   installed. The original environment is retained for rollback. Allow at least
   6 GiB free disk and additional RAM for simultaneous preflight model loading.
4. Runs `pip check`, backend unit tests, and voice/text startup model checks while
   the current service remains running. A staging failure leaves it unchanged.
5. Saves a recovery journal in `/home/ubuntu/emotrack-deploy/state.json`, then
   installs one systemd override:
   `/etc/systemd/system/emotrack.service.d/90-emotrack-release.conf`.
   The original unit, authentication environment, Nginx and TLS stay unchanged.
6. Restarts the service, allows up to 180 seconds for readiness, and requires
   health OK plus HTTP 401 for anonymous POSTs to all three analysis endpoints.
   Failed activation attempts automatic restoration and checks the old service.

There is a **brief API outage during restart**, not zero-downtime deployment.
Keep the terminal open; do not deploy immediately before/during your defense.
Test signed-in voice, text explanation and CBT on the phone afterwards. Startup
and unit checks do not establish emotion accuracy, TLS reachability, or every
authenticated app workflow. No APK is built.

### Restore behavior and boundaries

Restore returns to the previous source directory **and its dependency environment**.
The first update can restore the original `/home/ubuntu/emotrack` installation;
subsequent restores step backwards through successful updates. With no earlier
scripted update, restore safely refuses to change anything. It cannot undo manual
changes made before these scripts, shared model changes, external API changes,
secrets edits, or data migrations. Do not manually modify retained releases/venvs.

If SSH is interrupted, reconnect and run Restore. The saved pending journal can
recover an interrupted activation. If automatic restoration fails, the script
reports failure and keeps recovery information; it does **not** claim the server
is working. Diagnose on Ubuntu with:

```bash
sudo systemctl status emotrack --no-pager -l
sudo journalctl -u emotrack -n 80 --no-pager
curl --max-time 180 http://127.0.0.1:5000/health
```

Retained releases are deliberately not deleted. Monitor `df -h /` and do not
delete a release/venv that a current or historical release links to. Failed
staging directories are retained for diagnosis. Per-run upload files are removed
by the remote helper when it exits normally; uploads abandoned before the helper
runs may remain in `/home/ubuntu/`. Deployment locking prevents overlapping
activation, but only run one update/restore at a time.

These scripts target the **existing fixed Ubuntu layout and service** shown below,
not arbitrary EC2 setups. Ubuntu must have working passwordless `sudo`, OpenSSH,
the original `.venv`, existing assets/cache, and a healthy authenticated service.
Update the Nginx route allowlist manually if adding new public endpoints; coordinate
Flutter changes if changing request/response contracts. New Python subpackages,
extra data files, model replacements or Python-version upgrades need an explicit
deployment-plan change rather than silently expanding this upload allowlist.

Supporting files: `Deployment.Common.ps1` handles Windows transport;
`release_manager.py` performs isolated staging, checks and recovery on EC2.
Local helper tests: `python -m unittest discover -s backend/deploy/tests -v`.
Verified locally: 16 deployment-helper tests, 27 backend regression tests,
PowerShell syntax/WhatIf, and Windows archive/transport checks with SSH mocked.
No AWS deployment or APK build was performed for this tooling change.

---

Target: Ubuntu 24.04 x86-64, Python 3.11 virtual environment at
`/home/ubuntu/emotrack/.venv`, repository files at `/home/ubuntu/emotrack`.

`../gunicorn_config.py` uses one synchronous worker and one thread: the speech
model is large and the shared TensorFlow Lite runner must not be called
concurrently. It binds only to `127.0.0.1:5000`. The startup hook validates the
complete speech checkpoint and runs a real text-model prediction before the
worker begins handling requests. Errors fail startup; health alone is not an
emotion-accuracy assessment. The worker timeout is 120 seconds. Rehearse real
recordings and text explainability requests to measure response times.

`emotrack.service` runs Gunicorn as Ubuntu, starts at boot, restarts on failure
and limits repeated failed starts. Model files are loaded from the existing
Hugging Face cache in offline mode. Do not increase worker/thread counts without
checking RAM usage and inference thread safety. Do not run `python backend/app.py`
at the same time as this service on port 5000.

Copy the config to `backend/gunicorn_config.py` on EC2 and the service file to
`/home/ubuntu/emotrack.service`, then run on Ubuntu:

```bash
sudo install -m 644 /home/ubuntu/emotrack.service /etc/systemd/system/emotrack.service
sudo systemd-analyze verify /etc/systemd/system/emotrack.service
sudo systemctl daemon-reload
sudo systemctl enable --now emotrack
sudo journalctl -u emotrack -n 80 --no-pager
curl --max-time 120 http://127.0.0.1:5000/health
```

Wait for `EmoTrack model startup checks passed; private server ready.` The
systemd `active` status alone does not prove startup model checks have finished.
If startup fails, stop repeated attempts with `sudo systemctl stop emotrack`,
inspect the journal and resolve the error. After fixing a start-limit failure:
`sudo systemctl reset-failed emotrack` then `sudo systemctl start emotrack`.

For optional cloud transcription, store `GROQ_API_KEY=...` privately in
`/etc/emotrack/emotrack.env`, owned by root with permissions 600. The service
reads it through `EnvironmentFile`; do not commit or share it. Restart the
service after editing. Without a key, speech emotion inference and acoustic
observations remain local, but transcript/speaking-speed output is unavailable.

Private Windows testing uses an SSH local forward (keep the terminal open):

```powershell
ssh -N -L 127.0.0.1:5001:127.0.0.1:5000 -i "C:\path\to\server-key.pem" ubuntu@api.example.com
```

From a second Windows terminal: `curl.exe http://127.0.0.1:5001/health`.
The public IP shown is the current example; recheck it after instance stop/start.
Keep AWS port 5000 closed. The current service file enables Firebase ID-token
verification for project `emotrack-fyp`; the app/backend files must be updated
together. Public access additionally requires the authenticated HTTPS stage
below. Never point the mobile app to the public HTTP IP.

References: [Gunicorn settings](https://docs.gunicorn.org/en/stable/settings.html),
[systemd service settings](https://www.freedesktop.org/software/systemd/man/latest/systemd.service.html).

## DuckDNS HTTPS bootstrap (analysis remains blocked)

The example hostname is `api.example.com`. Replace it in both Nginx templates.
Point the A record at your EC2 public IP. Do not configure an
AAAA record pointing elsewhere. Keep DuckDNS update tokens private.

Upload `emotrack.nginx.conf` to `/home/ubuntu/emotrack.nginx.conf`. On Ubuntu:

```bash
sudo apt update
sudo apt install -y nginx certbot python3-certbot-nginx
sudo install -m 644 /home/ubuntu/emotrack.nginx.conf /etc/nginx/sites-available/emotrack
sudo ln -s /etc/nginx/sites-available/emotrack /etc/nginx/sites-enabled/emotrack
sudo nginx -t
sudo systemctl enable --now nginx
sudo systemctl reload nginx
```

If the symlink already exists, inspect it rather than deleting or replacing it
blindly. Only proceed after `nginx -t` succeeds. AWS security-group inbound rules
for HTTP 80 and HTTPS 443 may now be public; SSH 22 remains restricted to My IP,
and port 5000 remains closed. The bootstrap proxy exposes only GET/HEAD `/health`;
all analysis APIs return 403. Certbot can still handle its validation challenge.

```bash
sudo certbot --nginx -d api.example.com --redirect
sudo certbot renew --dry-run
curl --max-time 15 https://api.example.com/health
curl -o /dev/null -s -w '%{http_code}\n' https://api.example.com/voice/emotion
```

Enter your own email and accept the certificate-provider terms if you agree.
Expected responses: health 200 with `{"status":"ok"}`, voice path 403. Certificate
renewal must succeed before approving this stage. Do not modify the mobile app
URL until the authenticated HTTPS stage below passes on the server. HTTPS alone
is not authentication.

## Authenticated HTTPS activation

Implemented files:

- `backend/firebase_auth_guard.py`: Google's verifier checks signed Firebase ID
  tokens, audience, issued-at and expiry; additional checks enforce the exact
  Firebase issuer/project, RS256 header, key ID, subject and authentication time.
  Public signing certificates are cached using Google's Cache-Control headers;
  fetches have a five-second timeout. Verification errors fail closed. No Firebase
  service-account private key or AWS access key is needed for verification.
- `backend/app.py`: all analysis routes require a bearer token when
  `EMOTRACK_REQUIRE_AUTH=1`. Health and browser OPTIONS preflights are public.
- `emotrack.service`: enables authentication and sets the Firebase project.
- `emotrack.nginx.https.conf`: keeps Gunicorn private, forwards only the three
  analysis routes over TLS, limits requests to 30/minute/IP plus a burst of five,
  limits concurrent API connections to three/IP, and caps uploads at 20 MB.
- `lib/services/backend_auth_headers.dart`: obtains the signed-in user's Firebase
  ID token using the existing account service. Guest cloud access is refused;
  tokens are not stored here and are never sent over local development HTTP.
- Voice, text-explanation and CBT requests attach bearer headers. Voice shows
  actionable sign-in errors. Text explanation keeps its safe empty fallback;
  CBT retains the existing screen's local fallback. Request timeouts are bounded.
- Set the Flutter run argument `--dart-define=API_BASE_URL=https://api.example.com`
  to the HTTPS address of your backend.

These checks validate issued tokens, not immediate token revocation or account
deletion. Already issued valid tokens may remain usable until expiry. Basic
per-IP rate limiting is not a full production abuse-control system. Guests keep
local camera/text/offline features but cannot use the cloud voice/explanation
service. Cloud voice requires network connectivity. No APK was built.

Upload updated `app.py`, `firebase_auth_guard.py`, `gunicorn_config.py` and
`requirements.txt` to `/home/ubuntu/emotrack/backend/`; upload new
`test_firebase_auth.py` and `test_server_config.py` into its tests directory.
Upload the updated service and final HTTPS config into `/home/ubuntu/`.
Keep the bootstrap Nginx configuration active throughout backend installation:

Before starting the service, create the private file
`/etc/emotrack/emotrack.env` with `FIREBASE_PROJECT_ID` for the app's Firebase
project. Add `GROQ_API_KEY` there when enabling transcription.

```bash
cd /home/ubuntu/emotrack
source .venv/bin/activate
python -m pip install --no-cache-dir -r backend/requirements-server.txt
python -m pip check
python -m unittest discover -s backend/tests -v
sudo install -m 644 /home/ubuntu/emotrack.service /etc/systemd/system/emotrack.service
sudo systemd-analyze verify /etc/systemd/system/emotrack.service
sudo systemctl daemon-reload
sudo systemctl restart emotrack
sudo journalctl -u emotrack -n 60 --no-pager
curl --max-time 120 http://127.0.0.1:5000/health
curl --max-time 15 -o /dev/null -s -w '%{http_code}\n' -X POST http://127.0.0.1:5000/voice/emotion
```

Proceed only after model startup checks pass, health is 200, and the local
unauthenticated POST is **401**. If it returns 400 or anything other than 401,
authentication is not proven; do not expose API routes. Do not override the
authentication flag in `/etc/emotrack/emotrack.env`.

Activate the final Nginx config, preserving the bootstrap for rollback:

```bash
sudo cp --backup=numbered /etc/nginx/sites-available/emotrack /etc/nginx/sites-available/emotrack.bootstrap.backup
sudo install -m 644 /home/ubuntu/emotrack.nginx.https.conf /etc/nginx/sites-available/emotrack
sudo nginx -t
sudo systemctl reload nginx
sudo certbot renew --dry-run
curl --max-time 15 https://api.example.com/health
curl --max-time 15 -o /dev/null -s -w '%{http_code}\n' -X POST https://api.example.com/voice/emotion
```

The public POST should now return **401**, not the bootstrap's 403. Never use
`curl -k` or disable certificate verification. If `nginx -t` fails, do not reload;
restore the known-good bootstrap file first. No valid user token is needed for
the anonymous-denial test, and real tokens must not be pasted into chat/logs.

Build the updated app yourself in Android Studio, sign in with an existing
Firebase email/Google account, then test voice, text explanation, CBT fallback,
sign-out, guest mode and disconnected network. A health response alone does not
prove authenticated end-to-end operation. Groq transcription requires the key
stored privately as described above; don't share it. Keep DuckDNS pointed at the
current EC2 public IP after any stop/start. Keep credits and expiry monitored.

Local verification: 44 Flutter tests, 27 backend tests and pip compatibility
checks passed; static analysis has only the existing package-name style notice.
Nginx syntax, actual Firebase login tokens and phone-to-AWS operation require the
server/phone checks above; they were not validated locally on Windows.

References: [Firebase token contract](https://firebase.google.com/docs/auth/admin/verify-id-tokens),
[Google token verification](https://google-auth.readthedocs.io/en/latest/reference/google.oauth2.id_token.html).

## 2026-12-01 - FYP-2 thesis cross-reference

The report documents the checked-in EC2, Nginx, systemd, private Gunicorn and Firebase token settings. The worker hook checks authentication configuration, loads the voice checkpoint and checks text-model output. The release workflow can run the separate acoustic/voice preflight. All 45 backend and 16 release helper tests passed locally. Live reachability and production identity checks remain integration scenarios. No release activation, AWS write or secret handling was needed for the report.

## 2026-12-06 - Thesis structure

The current thesis puts the endpoint, fallback and security tables in Chapter 4's Technical Reference. No deployment or backend test run was needed for this layout revision. Live service acceptance remains pending.
