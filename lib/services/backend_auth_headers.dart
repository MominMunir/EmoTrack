import 'account_service.dart';

class BackendSignInException implements Exception {
  const BackendSignInException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Firebase refreshes expired ID tokens through getIdToken. Tokens are never
/// stored here or attached to unencrypted development HTTP requests.
Future<Map<String, String>> backendAuthHeaders(
  Uri endpoint, {
  Map<String, String> headers = const {},
  Future<String?> Function()? loadToken,
}) async {
  final result = Map<String, String>.from(headers);
  if (endpoint.scheme == 'http') return result;
  if (endpoint.scheme != 'https') {
    throw const BackendSignInException('Unsupported backend connection.');
  }
  Future<String?> currentToken() async {
    final account = AccountService.instance;
    if (account.guestMode || account.user == null) return null;
    return account.user!.getIdToken();
  }

  String? token;
  try {
    token = await (loadToken ?? currentToken)().timeout(
      const Duration(seconds: 15),
    );
  } catch (_) {
    throw const BackendSignInException(
      'Could not verify your sign-in. Check your connection and sign in again.',
    );
  }
  if (token == null ||
      token.trim().isEmpty ||
      token.contains('\r') ||
      token.contains('\n')) {
    throw const BackendSignInException(
      'Sign in to use cloud analysis. Local camera and offline features remain available.',
    );
  }
  result['Authorization'] = 'Bearer $token';
  return result;
}
