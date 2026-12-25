import 'package:budget/struct/gmailFeature.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('email scanning stays off even when a restored setting enables it', () {
    appStateSettings["emailScanning"] = true;
    addTearDown(() => appStateSettings.remove("emailScanning"));

    expect(emailScanningEnabled, isFalse);
  });
}
