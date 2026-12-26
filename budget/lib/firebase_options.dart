import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show kIsWeb;

/// My Finance keeps its Firebase config out of git (see docs/firebase-config.md).
/// Android reads android/app/google-services.json natively, so its options are
/// null. Web reads the values passed with
/// `--dart-define-from-file=firebase-config.json`.
class DefaultFirebaseOptions {
  static FirebaseOptions? get currentPlatform => kIsWeb ? web : null;

  /// OAuth web client used by Google sign-in on the web build.
  static const String googleWebClientId =
      String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');

  static const String _apiKey = String.fromEnvironment('FIREBASE_API_KEY');

  /// Why the web build cannot start Firebase, or null when its config is set.
  static String? get missingWebConfig => _apiKey.isEmpty
      ? 'Missing Firebase web config: build with '
          '--dart-define-from-file=firebase-config.json '
          '(see docs/firebase-config.md).'
      : null;

  static FirebaseOptions get web {
    final missing = missingWebConfig;
    if (missing != null) throw StateError(missing);
    return const FirebaseOptions(
      apiKey: _apiKey,
      appId: String.fromEnvironment('FIREBASE_APP_ID'),
      messagingSenderId: String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID'),
      projectId: String.fromEnvironment('FIREBASE_PROJECT_ID'),
      authDomain: String.fromEnvironment('FIREBASE_AUTH_DOMAIN'),
      storageBucket: String.fromEnvironment('FIREBASE_STORAGE_BUCKET'),
    );
  }
}
