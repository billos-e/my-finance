import 'dart:convert';
import 'dart:io';

import 'package:budget/pages/premiumPage.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/myFinanceIdentity.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the app is named My Finance', () {
    expect(globalAppName, "My Finance");
  });

  test('Cashew store, rating and help features stay hidden', () {
    expect(purchasesAvailable, isFalse);
    expect(ratingAvailable, isFalse);
    expect(cashewHelpLinksAvailable, isFalse);
  });

  test('no Cashew Pro popup even for a user who never paid', () {
    appStateSettings["purchaseID"] = null;
    appStateSettings["previewDemo"] = false;
    addTearDown(() {
      appStateSettings.remove("purchaseID");
      appStateSettings.remove("previewDemo");
    });

    expect(hidePremiumPopup(), isTrue);
  });

  test('the About page credits Cashew and its GPL-3.0 license', () {
    for (final language in ["en", "fr", "de"]) {
      final strings = cashewOriginStrings(language);
      expect(strings.basedOnCashew, contains("Cashew"));
      expect(strings.basedOnCashew, contains("GPL-3.0"));
      expect(strings.cashewTeam, contains("Cashew"));
    }
    expect(cashewOriginStrings("fr").basedOnCashew, contains("Basé sur"));
  });

  test('English and French texts only name Cashew for its backups', () {
    for (final language in ["en", "fr"]) {
      final texts = jsonDecode(
        File("assets/translations/generated/$language.json").readAsStringSync(),
      ) as Map<String, dynamic>;
      final namingCashew = texts.entries
          .where((entry) => (entry.value as String).contains("Cashew"))
          .map((entry) => entry.key);
      expect(namingCashew, ["import-warning-description"], reason: language);
    }
  });

  test('the hosted asset links verify the release app', () {
    final statements = jsonDecode(
      File("web/.well-known/assetlinks.json").readAsStringSync(),
    ) as List<dynamic>;
    final target = statements.single["target"] as Map<String, dynamic>;
    final gradle = File("android/app/build.gradle").readAsStringSync();
    final manifest =
        File("android/app/src/main/AndroidManifest.xml").readAsStringSync();

    expect(statements.single["relation"],
        ["delegate_permission/common.handle_all_urls"]);
    expect(target["namespace"], "android_app");
    expect(gradle, contains('applicationId "${target["package_name"]}"'));
    expect(
      target["sha256_cert_fingerprints"].single,
      matches(RegExp(r"^([0-9A-F]{2}:){31}[0-9A-F]{2}$")),
    );
    expect(manifest, contains('android:autoVerify="true"'));
    expect(manifest, contains('android:host="my-finance-billos.web.app"'));
  });
}
