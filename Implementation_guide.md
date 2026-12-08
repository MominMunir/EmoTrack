# EmoTrack implementation guide

Start with the [README](README.md) for features, model locations, and host checks.

## Android setup

1. Install Flutter with Dart 3.11.1 or later, Android Studio and the Android SDK.
2. Select JDK 17 for the Android project and run `flutter pub get` in the repository.
3. Place compatible local text and face model files at the locations listed in the README.
4. Select an Android device or emulator with a compatible CPU architecture and launch the Flutter configuration. For account features, complete [Firebase setup](FIREBASE_SETUP.md) before running.

## Flask setup

Use Python 3.11 and install `backend/requirements.txt`. The backend reads local configuration from its environment or `backend/.env`. Keep that file, local Firebase configuration, Android signing material and API keys outside commits.

Run the development server with `python backend/app.py`. Android emulators can reach the host at `http://10.0.2.2:5000` when local HTTP is available in the development build. For a phone, use a reachable HTTPS backend and set `--dart-define=API_BASE_URL=https://your-api.example` in the Flutter run configuration. See the [deployment guide](backend/deploy/README.md) for environment settings, Firebase token verification and production configuration.

## Check key paths

- In guest mode, try a manual check-in, a wellness exercise and the saved-history views.
- On a configured Android device, try a short video check-in. Review the individual channel results and the combined estimate or insufficient-evidence message. Voice and transcription need the configured backend.
- Try the research comparison with the optional build flag in the README. Check that the research estimate is distinct on the results screen.
- Open the wellness report preview from Profile or Insights. Select the date range and inclusions before saving or sharing. Notes and transcripts start off.
- Test Firebase accounts with a separate test project. Use the documented care enrollment and emulator checks before testing real account data.
