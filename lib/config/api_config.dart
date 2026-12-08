/// Central configuration for API endpoints.
/// Change this single variable to update the backend URL across the entire app.
const String kApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://emotrack-fyp.duckdns.org',
);

String normalizedApiBaseUrl(String raw) {
  var value = raw.trim();
  while (value.startsWith('http://http://')) {
    value = value.substring('http://'.length);
  }
  while (value.startsWith('https://https://')) {
    value = value.substring('https://'.length);
  }
  if (!value.startsWith('http://') && !value.startsWith('https://')) {
    value = 'http://$value';
  }
  return value;
}
