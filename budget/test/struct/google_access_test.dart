import 'package:budget/struct/googleAccess.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('email scanning stays off even when a restored setting enables it', () {
    appStateSettings["emailScanning"] = true;
    addTearDown(() => appStateSettings.remove("emailScanning"));

    expect(emailScanningEnabled, isFalse);
  });

  test('sign-in only ever asks for drive.appdata and the sign-in basics', () {
    for (final gmail in [false, true]) {
      for (final attachments in [false, true]) {
        expect(
          googleSignInScopes(gmail: gmail, attachments: attachments),
          [
            "https://www.googleapis.com/auth/userinfo.profile",
            "https://www.googleapis.com/auth/userinfo.email",
            "https://www.googleapis.com/auth/drive.appdata",
          ],
        );
      }
    }
  });
}
