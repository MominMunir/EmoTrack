/// Public or local base URL for the Flask API (no trailing path segment).
///
/// **Production / cloud:** pass at build or run time so the app is not tied to
/// a LAN IP:
///
/// ```bash
/// flutter run --dart-define=BACKEND_BASE_URL=https://your-app.onrender.com
/// ```
///
/// **Local dev:** defaults to the loopback address (simulator / desktop).
const String kBackendBaseUrl = String.fromEnvironment(
  'BACKEND_BASE_URL',
  defaultValue: 'http://127.0.0.1:5000',
);

/// Same as [kBackendBaseUrl] with any trailing slashes removed.
String get kBackendBaseUrlNormalized =>
    kBackendBaseUrl.replaceAll(RegExp(r'/+$'), '');
