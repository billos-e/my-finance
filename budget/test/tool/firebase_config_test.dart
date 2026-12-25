import 'package:budget/struct/gmailFeature.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/firebase_config.dart';

const _webConfig = {
  'apiKey': 'test-api-key',
  'authDomain': 'demo.firebaseapp.com',
  'projectId': 'demo',
  'storageBucket': 'demo.firebasestorage.app',
  'messagingSenderId': '123',
  'appId': 'test-app-id',
};

Map<String, dynamic> _googleServices(List<Map<String, dynamic>> oauthClients) =>
    {
      'client': [
        {'oauth_client': oauthClients}
      ]
    };

void main() {
  test('the web build gets the web config and the web OAuth client', () {
    final defines = firebaseDartDefines(
      webConfig: _webConfig,
      googleServices: _googleServices([
        {'client_id': 'android-client', 'client_type': 1},
        {'client_id': 'web-client', 'client_type': 3},
      ]),
    );

    expect(defines, {
      'FIREBASE_API_KEY': 'test-api-key',
      'FIREBASE_APP_ID': 'test-app-id',
      'FIREBASE_MESSAGING_SENDER_ID': '123',
      'FIREBASE_PROJECT_ID': 'demo',
      'FIREBASE_AUTH_DOMAIN': 'demo.firebaseapp.com',
      'FIREBASE_STORAGE_BUCKET': 'demo.firebasestorage.app',
      'GOOGLE_WEB_CLIENT_ID': 'web-client',
    });
  });

  test('a config without Google sign-in is refused', () {
    expect(
      () => firebaseDartDefines(
        webConfig: _webConfig,
        googleServices: _googleServices([
          {'client_id': 'android-client', 'client_type': 1},
        ]),
      ),
      throwsFormatException,
    );
  });

  test('an incomplete web config is refused', () {
    expect(
      () => firebaseDartDefines(
        webConfig: {..._webConfig}..remove('appId'),
        googleServices: _googleServices([
          {'client_id': 'web-client', 'client_type': 3},
        ]),
      ),
      throwsFormatException,
    );
  });

  test('email scanning stays off even when a restored setting enables it', () {
    appStateSettings["emailScanning"] = true;
    addTearDown(() => appStateSettings.remove("emailScanning"));

    expect(emailScanningEnabled, isFalse);
  });
}
