# Firebase setup for EmoTrack

The app now includes Firebase Authentication, Cloud Firestore, Google sign-in,
user profiles, per-user local storage and a persistent sync outbox. Supply
your own client configuration to enable accounts and cloud sync. Guest mode
works with local storage when Firebase is unavailable.

## 1. Local prerequisites

- If Flutter reports that Windows plugin symlink support is unavailable, enable
  **Settings → Privacy & security → For developers → Developer Mode**, then rerun
  `flutter pub get`. The initial install reported this; the final dependency
  refresh completed successfully in this session.
- Use a compatible JDK, preferably JDK 17 for the existing Android build.
  The previously installed Android Studio JBR 25.0.3 fails in Gradle's Kotlin
  version parser before compiling the app. You can point Flutter at an installed
  JDK with `flutter config --jdk-dir="C:\path\to\jdk-17"`.
- Android minimum API is 23; current Flutter defaults satisfy this. Firebase now
  requires iOS 15+, so the Runner deployment targets were raised to 15.0.
  On macOS, ensure a generated iOS Podfile also uses `platform :ios, '15.0'`.

## 2. Create the Firebase project

1. Open https://console.firebase.google.com/ and create/select your project.
2. Analytics is optional for this integration.
3. In **Build → Authentication → Get started → Sign-in method**, enable
   **Email/Password** (ordinary password login; email-link login is not used).
4. Enable **Google**, choosing a project support email.
5. In **Authentication → Templates**, review password-reset and verification
   email templates. No custom in-app email link handler is required here.
6. In **Authentication → Settings → Authorized domains**, add your actual web
   hostname if using Flutter web. Explicitly add `localhost` for local web
   testing when it is absent.
7. In **Build → Firestore Database**, create the **default database**, choose a
   suitable region close to your users, and use **production mode**. Do not
   leave test-mode/public access rules active. Location is a project decision;
   the app has no hard-coded region.

## 3. Generate the app configuration

Register the platforms you intend to use in your Firebase project. Current native application identifiers:

- Android: `com.fyp.emotrack`
- iOS: `com.fyp.emotrack`

Download the per-platform client files from **Project settings → Your apps**:

- Android: `android/app/google-services.json`
- iOS: `ios/Runner/GoogleService-Info.plist` (add it to the Runner target in Xcode).

Android applies the Google Services Gradle plugin when its JSON file is present.
The app reads the native configuration through Firebase Core. Keep the local
client files outside commits.

The December 9 release check exported the staged source without the Android
JSON or generated Dart options and passed the account and research host tests.
Configured native sign-in still needs a device check with your Firebase project.

For an explicit Flutter client configuration, supply `--dart-define-from-file`
with a private JSON file outside the repository. Use the Firebase project values
for the target platform and include all four required keys:

```json
{
  "FIREBASE_API_KEY": "YOUR_CLIENT_API_KEY",
  "FIREBASE_APP_ID": "YOUR_APP_ID",
  "FIREBASE_MESSAGING_SENDER_ID": "YOUR_MESSAGING_SENDER_ID",
  "FIREBASE_PROJECT_ID": "YOUR_PROJECT_ID",
  "FIREBASE_AUTH_DOMAIN": "YOUR_PROJECT_AUTH_DOMAIN"
}
```

`FIREBASE_AUTH_DOMAIN` is optional and useful for web sign-in. The explicit
values take precedence over platform defaults. Flutter embeds these client
settings in the app. Server secrets belong in the backend environment.

### Android Google sign-in fingerprints

If Android builds fail with `What went wrong: 25.0.3`, Flutter is using Java 25
with the project's Gradle 8.14. Use JDK 17 to run this build:

```powershell
flutter config --jdk-dir="C:\path\to\jdk-17"
```

This is a local machine setting for Flutter. On another development machine,
use the path to its own JDK 17 installation. The `.local-tools/` folder is ignored
by Git. Android Studio can use the same JDK under its Gradle JDK setting.

`android/gradle.properties` disables Kotlin incremental compilation because
this workspace is on `A:` while the Pub cache is on `C:`. This avoids Kotlin's
`this and base files have different roots` cache errors; compilation still runs.

`android/build.gradle.kts` also aligns `tflite_flutter` Kotlin tasks with the
plugin's Java 11 bytecode target, avoiding Java/Kotlin target validation errors.

Run `./gradlew.bat signingReport` from `android/` using your compatible JDK.
Add the debug **SHA-1 and SHA-256** in **Project settings → Android app → SHA
certificate fingerprints. For **`com.fyp.emotrack`**, use that Firebase app's
certificate fingerprints. Add release/Play App
Signing fingerprints before distributing a release. Download an updated
`google-services.json` after enabling Google or changing fingerprints. Package
ID, signing certificate and OAuth client must agree.

If the Google plugin cannot find a web client ID in the JSON, supply the web
OAuth client ID (not the Android OAuth client ID):

```powershell
flutter run --dart-define=GOOGLE_SERVER_CLIENT_ID=YOUR_WEB_OAUTH_CLIENT_ID.apps.googleusercontent.com
```

### iOS Google sign-in

Add the plist's `REVERSED_CLIENT_ID` as a URL scheme under Runner → Info → URL
Types in Xcode. The iOS OAuth client ID comes from the plist; alternatively the
app accepts `--dart-define=GOOGLE_IOS_CLIENT_ID=YOUR_IOS_CLIENT_ID`.
See https://pub.dev/packages/google_sign_in_ios for the native setup.
Windows/Linux Google sign-in is not offered by the native plugin; use email
and password there. Google sign-in on web uses Firebase's popup flow.

## 4. Publish the Firestore ownership rules

This repo provides `firebase.json` and `firestore.rules`. From the repository:

```powershell
firebase deploy --only firestore:rules --project=YOUR_PROJECT_ID
```

Alternatively copy `firestore.rules` into Firestore → Rules and click Publish.
The rules restrict each authenticated user to their own UID, validate profile
fields and accept only check-in, CBT and fusion records. Unauthenticated guest
mode never writes to Firestore. Email verification is shown and managed in
Profile; these rules intentionally do not require verification for data access.

No Storage bucket, service-account key, Admin SDK secret, Cloud Function or
Realtime Database is needed for the implemented functionality. Do not paste
admin/service-account credentials into the Flutter app. Firebase client options
identify the project; access control comes from Authentication and Rules.

## 5. Run and confirm

```powershell
flutter pub get
flutter test
flutter run
```

Create an account, verify its email using the emailed link, then use Profile's
**I have verified my email** action. Edit your name/goals and toggle preferences.
The Home greeting/focus and voice/camera controls use your stored preferences.
Save a fusion report or mark a CBT exercise done. In Firestore you should see:

```text
users/{firebaseAuthUid}               # name, goals, preferences, updatedAt
  records/{stableRecordId}            # id, kind, data
```

History is created as follows: text/voice inference saves a check-in summary;
accepted facial check-ins save one summary; periodic face captures are not
written as check-ins. CBT completion and explicit fusion-save create records.
Explicitly saved video results may include their transcript in the record data.
The app excludes raw media and passwords from these records. Text explanations
may contain influential words from the original entry.

## Offline and synchronization behavior

- Existing native Firebase sessions persist. Opening an already signed-in app
  offline uses that account's locally stored profile/history.
- A first login/signup, Google sign-in, email verification send, password reset,
  and account deletion require internet. **Use locally** provides guest access.
- Every record/profile change is saved locally before syncing. The persistent
  outbox retries at session start, every 30 seconds and on **Retry cloud sync**.
  Stable IDs and revision checks prevent duplicate retries and stale acknowledgments.
- Profile/Fusion show local-only, pending, syncing, cached or synced status.
  Profile edits use a last-write-wins policy across devices; pending local edits
  are protected from incoming cloud snapshots until acknowledged.
- Firestore streams bring cloud changes to the explicit local cache. On a new
  device, connect once to download history; uncached data is not available offline.
- UID-specific stores and listener cancellation isolate accounts. Logout resets
  in-memory emotion state; it retains each UID's offline cache/outbox for later
  login. Guest storage remains device-local and is not a private authenticated
  account. Do not use guest mode to store private history on a shared device.
- Local summaries use SharedPreferences JSON, not encrypted storage. Passwords
  are handled by Firebase SDKs and are never placed there. For production-scale
  or sensitive deployments, replace this store with an encrypted database and
  test OS backup/restore and device threat requirements.
- On web, the explicit local store persists in browser storage. This integration
  does not enable Firestore's separate persistent web cache. Clearing browser
  storage/uninstalling clears unsynced local data.
- Existing legacy fusion reports are preserved. Profile → **Import existing
  device history** asks you to confirm ownership before copying legacy/guest
  history into the signed-in account. It never assigns it automatically.
- The existing Flask voice/explanation services still require network access.
  Firebase integration does not convert those inference services to offline models.
- Account deletion requires confirmation and recent authentication, deletes cloud
  records/profile and the Firebase account, then removes that UID's local cache.
  An interrupted deletion may remove some records; reconnect and retry. It is
  not an atomic distributed operation, and other devices/OS backups may retain
  cached copies. Legacy/guest copies are separate and are not automatically erased.

## Acceptance tests against your configured project

1. Signup, logout, correct/incorrect password login, duplicate signup and reset email.
2. Google sign-in on your signed Android build and email verification refresh.
3. Change name/goals/preferences, restart and confirm personalization persists.
4. Create two accounts; account B must not display or read account A's records.
5. Disable network, save a report/change a preference, restart offline, reconnect;
   confirm it syncs once and stays pending if rules/network fail.
6. Sign into the same account on a second device and confirm downloaded history.
7. Exercise account deletion with a disposable test account and retry failures.
8. Verify Rules reject unauthenticated access and reads/writes for another UID
   using the Firebase emulator/rules playground before a public release.

Automated local tests cover storage isolation, concurrent writes, restart,
idempotency, revisions, report persistence and existing Module 1–3 logic. Live
Firebase/OAuth/security-rule integration tests need your configured project or
emulators. The included rules have not been deployed to any project.

## Files changed for account integration

- `lib/firebase_options.dart`: a compilable placeholder replaced by FlutterFire.
- `lib/services/account_local_store.dart`: separate UID stores, serialized writes,
  persistent outbox, stable record IDs, revision-aware acknowledgment and cloud merge.
- `lib/services/account_service.dart`: initialization, auth sessions, Google login,
  email recovery/verification, profile/history listeners, retries, migration,
  error handling, logout and confirmed account deletion.
- `lib/screens/account_gate.dart`, `main.dart`, Splash and Permissions screens:
  restored sessions and authenticated/guest routing into MainShell.
- `auth_screen.dart`: real signup/login/Google/reset actions, validation, loading
  state, local guest option and missing-config errors.
- `profile_screen.dart`: actual identity, profile editing, persisted settings,
  real counts/recent check-ins, verification, sync retry, import, logout and deletion.
- `home_screen.dart`: live account greeting and wellness goals.
- `emotion_state_service.dart` and `emotion_checkin_screen.dart`: save summarized
  check-ins with deduplication; reset emotion evidence on account changes.
- `cbt_exercise_screen.dart`: local/cloud completion records and double-tap guard.
- `multimodal_fusion_screen.dart`: UID-scoped report save/read, cloud updates,
  synchronization status and preference checks.
- Voice, Face and Eye/Head screens: respect stored analysis preferences.
- `pubspec.yaml`/lock: Firebase Core/Auth/Firestore, Google Sign-In and hashing.
- Android Manifest/Gradle: Internet permission and conditional Google Services.
- Generated macOS/Windows plugin registration files: Firebase plugin registration
  refreshed by Flutter's dependency tooling.
- iOS Runner targets: Firebase-compatible minimum iOS 15.
- `firestore.rules`/`firebase.json`: ownership/schema rules and deployment/emulator config.
- `test/account_local_store_test.dart`, `test/account_ui_test.dart`, and updated
  report widget tests: local reliability, validation and missing-config recovery.

Verification in this workspace: 23 tests passed, `dart analyze lib` reported no
issues, and the Flutter debug app bundle compiled. The Android debug APK also
built successfully after selecting JDK 17, disabling cross-drive Kotlin
incremental caches, and aligning the TensorFlow Lite plugin's JVM targets.
Live Firebase/OAuth tests still require testing on a signed-in device.

## 2026-12-01 - Thesis cross-reference

Chapters 2–4 and Appendix D of the FYP-2 thesis describe the guest and signed-in scopes, serialized per-account outbox, 30-second retry and owner-only Firestore shape. The report records explicit report import, reauthenticated account deletion and Firebase token requirements for the AWS routes. These were checked against source and rules. Token-guard tests passed within the 45-test backend suite. The report lists live login, Firestore owner isolation, sync and deletion as acceptance scenarios. The Flutter rerun was partially blocked by a Dart syntax error. This work changed no Firebase data, rules or configuration.


## Module 4 data and device settings

`contextTags`, `reportedMood`, `modelEmotion`, and CBT completion fields fit inside
the existing `records/{id}.data` map. Writes use an existing `checkin`, `fusion`
or `cbt` record kind and keep `capturedAt` as a string. The user profile document
continues to use its existing fields. `remindersEnabled` drives the daily in-app
nudge on Home.

Trusted contact and the latest wellness file-export audit are local entries
in the UID-scoped SharedPreferences store. They stay outside cloud profile
and outbox payloads, and are removed with that UID's local data on account
deletion. Local contact data is subject to device storage and backup behavior.
The report preview uses only the active account's cached history. Notes and
transcripts are opt-in. Android saves to a user-selected destination and can
open the share sheet. Reports already saved to a chosen destination have a
separate lifecycle. The existing Firebase rules support these changes.

On 2026-12-05, automated checks verified per-UID contact/audit isolation and
stable indexed record reads. The full Flutter suite passed 137 tests. Live
Firestore sync and privacy checks on a physical device remain acceptance
steps.

## 2026-12-06 - Thesis structure

The current thesis documents Firebase, owner-scoped sync, and report privacy in Chapter 4's Technical Reference and its integration test tables. It cites the recorded host tests. Live sign-in and Firestore checks on Android remain pending.

## Module 4 care follow-up

Care follow-up uses Firestore client SDKs and the Firebase email verification flag. The AWS API has no role in this flow. The latest `firestore.rules` and the composite `careRequests` inbox index must be deployed to the chosen environment before app use. Review the target project's existing indexes before applying `firestore.indexes.json`.

Use disposable verified test accounts for staging. Both accounts need an existing app profile under `users/{uid}`. An authorized Firebase administrator provisions the following documents in the same Firebase project.

| Document | Fields |
| --- | --- |
| `careClinicians/{clinicianUid}` | Set `active` to `true` only after approving that account as a clinician. |
| `careAssignments/{patientUid}` | Set `active` to `true`, add `clinicianUid`, a display name in `clinicianLabel`, and a unique `assignmentId` for this pairing. The patient must have an existing app profile in `users/{patientUid}`. |

The patient enables permission in Profile → Care follow-up. The checkbox then appears in manual and video check-ins. When an opted-in check-in opens Critical support, the app submits the request online to the assigned clinician's inbox. The verified clinician opens Profile → Care follow-up to review and acknowledge the request. The inbox is an in-app workflow without push notifications or an emergency response guarantee.

Consent is tied to one assignment. For reassignment, use a fresh `assignmentId` and remove the old `careConsents/{patientUid}` and `careRequests/{patientUid}` documents as part of the administrative change. Turning off permission in the app removes its consent and current inbox request. An administrator can set `careClinicians/{clinicianUid}.active` to `false` to revoke inbox access. For account removal, the app clears patient consent and request data with the cloud profile. The operator maintains assignment and clinician approval records.

The inbox document uses the patient UID as the care account reference. It stores the recipient UID, assignment ID, server timestamps and status. The clinician's organization controls how a care account maps to its existing patient records and how long requests are retained. Enable real enrollment only under an approved care workflow.

Run the access tests with the Firestore emulator and synthetic accounts.

```powershell
firebase emulators:exec --only firestore --project demo-emotrack-care 'node test/firestore_care_rules_test.mjs'
```
