import 'package:flutter_test/flutter_test.dart';
import 'package:EmoTrack/services/backend_auth_headers.dart';
import 'package:EmoTrack/config/api_config.dart';

void main() {
  test('cloud default uses the configured HTTPS hostname', () {
    expect(kApiBaseUrl, 'https://emotrack-fyp.duckdns.org');
  });
  test('HTTPS attaches a Firebase token without losing JSON headers', () async {
    final headers = await backendAuthHeaders(
      Uri.parse('$kApiBaseUrl/explain'),
      headers: {'Content-Type': 'application/json'},
      loadToken: () async => 'test-token',
    );
    expect(headers['Authorization'], 'Bearer test-token');
    expect(headers['Content-Type'], 'application/json');
  });
  test('no sign-in refuses cloud access', () async {
    await expectLater(
      backendAuthHeaders(Uri.parse(kApiBaseUrl), loadToken: () async => null),
      throwsA(isA<BackendSignInException>()),
    );
  });
  test(
    'token-refresh failure is actionable rather than exposing raw errors',
    () async {
      await expectLater(
        backendAuthHeaders(
          Uri.parse(kApiBaseUrl),
          loadToken: () async => throw Exception('private failure'),
        ),
        throwsA(
          isA<BackendSignInException>().having(
            (e) => e.message,
            'message',
            contains('Check your connection'),
          ),
        ),
      );
    },
  );
  test(
    'local HTTP development never sends or requests a login token',
    () async {
      final headers = await backendAuthHeaders(
        Uri.parse('http://127.0.0.1:5000'),
        loadToken: () async => throw StateError('must not request token'),
      );
      expect(headers.containsKey('Authorization'), isFalse);
    },
  );
  test('newline injection is rejected', () async {
    await expectLater(
      backendAuthHeaders(
        Uri.parse(kApiBaseUrl),
        loadToken: () async => 'token\r\nOther: value',
      ),
      throwsA(isA<BackendSignInException>()),
    );
  });
}
