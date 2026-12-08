import 'package:firebase_core/firebase_core.dart';

/// With no Dart options, Firebase reads the native app configuration.
FirebaseOptions? firebaseClientOptions() {
  const apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  const appId = String.fromEnvironment('FIREBASE_APP_ID');
  const senderId = String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  const projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  const authDomain = String.fromEnvironment('FIREBASE_AUTH_DOMAIN');
  const requiredValues = [apiKey, appId, senderId, projectId];
  if (requiredValues.every((value) => value.isEmpty)) return null;
  if (requiredValues.any((value) => value.isEmpty)) {
    throw StateError('Supply all four required Firebase client settings.');
  }
  return const FirebaseOptions(
    apiKey: apiKey,
    appId: appId,
    messagingSenderId: senderId,
    projectId: projectId,
    authDomain: authDomain == '' ? null : authDomain,
  );
}
