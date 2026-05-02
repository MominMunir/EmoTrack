/// Public or local base URL for the Flask API (no trailing path segment).
///
/// **Default** points at the deployed Render API so **physical phones** work
/// without extra flags (`127.0.0.1` on a real device is the phone itself, not
/// your laptop — that causes "connection refused").
///
/// **Override when developing against a local Flask server:**
///
/// ```bash
/// flutter run --dart-define=BACKEND_BASE_URL=http://127.0.0.1:5000
/// # Android emulator → host machine:
/// flutter run --dart-define=BACKEND_BASE_URL=http://10.0.2.2:5000
/// ```
const String kBackendBaseUrl = String.fromEnvironment(
  'BACKEND_BASE_URL',
  defaultValue: 'https://emotrack.onrender.com',
);

/// Same as [kBackendBaseUrl] with any trailing slashes removed.
String get kBackendBaseUrlNormalized =>
    kBackendBaseUrl.replaceAll(RegExp(r'/+$'), '');
