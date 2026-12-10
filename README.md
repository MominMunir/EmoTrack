# EmoTrack

EmoTrack is an Android-first emotional wellness app built with Flutter, Kotlin and Flask. It combines check-ins, expression estimates, guided exercises and a private record of what the user logs. The research features support exploration and personal reflection.

## Features

| Area | Current implementation |
| --- | --- |
| Text and voice | On-device DistilBERT text classification, transcript windows for long entries, and short-text word attribution. The Flask service provides Wav2Vec2 voice estimates, optional Groq transcription, and pYIN measurements such as pitch, energy and pauses. |
| Face and behavior | ML Kit face detection, local ONNX expression estimates, face quality checks and optional occlusion heatmaps. Blink, nod and shake counts use sampled movement. Head angles are a direction proxy. |
| Android video check-in | Record or import one clip. Kotlin extracts audio and samples frames in parallel. Flutter uses the transcript, voice model scores and accepted facial scores for quality-aware fusion. Users can add a self-reported mood and context tags. Reliable subsets and insufficient-evidence outcomes are labelled separately. |
| Trained feature fusion | An opt-in model reads word hashes, pYIN measurements and facial gradients from the same clip. Its research estimate appears alongside the check-in result and is excluded from saved records. |
| Insights and wellness | Saved history drives wellness scores, emotion distributions and recurring context comparisons. Users can opt in to a next-day estimate of their logged score when history supports it. Guided exercises include a breathing timer, step checklists and a session-only reflection field. Home can show an in-app check-in reminder. |
| Accounts and support | Guest mode stores locally. Configured Firebase accounts sync profiles and records under UID-scoped rules. Trusted contacts stay on the device. Android report sharing uses a preview and privacy filters, with notes and transcripts off by default. An assigned clinician can receive a minimal follow-up request from a consented Critical check-in when the care workflow is configured. |

## App screenshots

These screens were captured from the Flutter app at phone size using sample check-in history.

| Home | Mood check-in | Insights |
| --- | --- | --- |
| [![EmoTrack Home](screenshots/app-home.png)](screenshots/app-home.png) | [![Mood selection and intensity](screenshots/app-check-in.png)](screenshots/app-check-in.png) | [![Wellness score and emotion distribution](screenshots/app-insights.png)](screenshots/app-insights.png) |

| Wellness | Box breathing | Report privacy |
| --- | --- | --- |
| [![Guided exercise library](screenshots/app-wellness.png)](screenshots/app-wellness.png) | [![Active box breathing timer](screenshots/app-breathing.png)](screenshots/app-breathing.png) | [![Wellness report privacy controls](screenshots/app-report.png)](screenshots/app-report.png) |

## Run locally

1. Use a Flutter SDK with Dart 3.11.1 or later and configure Android Studio with the Android SDK and JDK 17. From the repository, run `flutter pub get`.
2. For text and face inference, provide the separately managed model files at `assets/emotion_model_output/emotion_model_quantized.tflite` and `assets/models/fer_emotion.onnx`. The tokenizer, face labels and compact research weights are included. Match the models to these label sets and preprocessing contracts.
   Store the full-precision text export and other text training artifacts under `assets/emotion_model_output/reference/` to keep them outside the app bundle.
3. Start the app on a compatible Android target from Android Studio. Guest mode supports local features. For accounts, Google sign-in and cloud sync, supply your own local platform configuration and follow the [Firebase setup guide](FIREBASE_SETUP.md).
4. For online analysis, install the backend dependencies in Python 3.11 with `python -m pip install -r backend/requirements.txt`. Store `GROQ_API_KEY` in the private backend environment to enable transcription. Configure `FIREBASE_PROJECT_ID` and `EMOTRACK_REQUIRE_AUTH=1` for authenticated serving. Use the [backend deployment guide](backend/deploy/README.md) for model preflight, HTTPS, service setup and protected routes.
5. Set `--dart-define=API_BASE_URL=https://your-api.example` in the Flutter run configuration when using your own backend. Use the same Firebase project in the app and server when API authentication is required.

See the [implementation guide](Implementation_guide.md) for a short setup and verification walkthrough.

## Try the trained fusion comparison

Add `--dart-define=EMOTRACK_RESEARCH_FUSION=true` to the Android Studio Flutter run configuration and restart. In **Video Check-in**, enable **Compare trained feature fusion**. Use a 3 to 14 second English clip with one clear face and usable speech. The research comparison needs all three channels, including an online transcript.

The [training script](notebooks/samsemo_app_feature_fusion.py) uses public SAMSEMO clips. The [Kaggle run](https://www.kaggle.com/code/i220854muhammadmomin/emotrack-compatible-feature-fusion) used 173 eligible clips, including 42 held-out clips from 18 source videos. Joint feature fusion scored 0.4065 macro-F1 and the equal-weight score-fusion benchmark scored 0.3982. The paired confidence interval included zero. The experiment supports a comparison of architectures. Independent participant and physical device validation remain open.

## Verification

- `flutter analyze --no-pub`
- `flutter test`
- `python -m unittest discover -s backend/tests -v`
- `python -m unittest discover -s backend/deploy/tests -v`
- [Kotlin frame sampling harness](android/native_tests/VideoFramePixelsTest.kt)
- [Firestore emulator care rules harness](test/firestore_care_rules_test.mjs)

The December 9 host run passed 150 Flutter tests, 45 backend tests and 16 deployment tests. Flutter analysis reported zero errors or warnings and one existing package-name information message. A temporary checkout without local Firebase files passed 10 focused account and fusion tests, including numerical parity of the bundled research model. Earlier runs passed 19 Kotlin frame checks and 26 Firestore emulator rules checks.

## Repository layout

- `lib/` contains the Flutter screens, models, state and platform clients.
- `android/` contains Kotlin media preparation, upload and report export bridges.
- `backend/` contains Flask inference, authentication and deployment helpers.
- `notebooks/` contains reproducible multimodal research.
- `test/` contains host and rules verification.

Contributors include Momin Munir, Zuhaak Ahmad and Omer Afzal.
