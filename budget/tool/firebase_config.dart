// Installs a Firebase config kept outside git (see docs/firebase-config.md).
//
//   cd budget && dart run tool/firebase_config.dart [config-dir]
//
// config-dir (default ../.secrets/firebase) holds the two files downloaded
// from the Firebase console: google-services.json and
// firebase-web-config.json. Writes the gitignored
// android/app/google-services.json and firebase-config.json. Never prints
// config values.
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  final dir = args.isEmpty ? '../.secrets/firebase' : args.first;
  final googleServicesFile = File('$dir/google-services.json');
  final webConfigFile = File('$dir/firebase-web-config.json');
  for (final file in [googleServicesFile, webConfigFile]) {
    if (!file.existsSync()) {
      stderr.writeln('Missing ${file.path}');
      exit(1);
    }
  }
  final Map<String, String> defines;
  try {
    defines = firebaseDartDefines(
      webConfig: jsonDecode(webConfigFile.readAsStringSync()),
      googleServices: jsonDecode(googleServicesFile.readAsStringSync()),
    );
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    exit(1);
  }
  googleServicesFile.copySync('android/app/google-services.json');
  File('firebase-config.json')
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(defines));
  stdout.writeln('Wrote android/app/google-services.json and '
      'firebase-config.json for project ${defines['FIREBASE_PROJECT_ID']}.');
}

/// The `--dart-define-from-file` values read by lib/firebase_options.dart.
Map<String, String> firebaseDartDefines({
  required Map<String, dynamic> webConfig,
  required Map<String, dynamic> googleServices,
}) {
  String requiredWebValue(String key) {
    final value = webConfig[key];
    if (value is! String || value.isEmpty) {
      throw FormatException('firebase-web-config.json has no "$key"');
    }
    return value;
  }

  final webClientId = (googleServices['client'] as List? ?? [])
      .expand((client) => (client['oauth_client'] as List? ?? []))
      .where((oauth) => oauth['client_type'] == 3)
      .map((oauth) => oauth['client_id'])
      .whereType<String>()
      .firstOrNull;
  if (webClientId == null) {
    throw const FormatException('google-services.json has no web OAuth client '
        '(client_type 3): enable Google sign-in, then download it again');
  }

  return {
    'FIREBASE_API_KEY': requiredWebValue('apiKey'),
    'FIREBASE_APP_ID': requiredWebValue('appId'),
    'FIREBASE_MESSAGING_SENDER_ID': requiredWebValue('messagingSenderId'),
    'FIREBASE_PROJECT_ID': requiredWebValue('projectId'),
    'FIREBASE_AUTH_DOMAIN': requiredWebValue('authDomain'),
    'FIREBASE_STORAGE_BUCKET': requiredWebValue('storageBucket'),
    'GOOGLE_WEB_CLIENT_ID': webClientId,
  };
}
