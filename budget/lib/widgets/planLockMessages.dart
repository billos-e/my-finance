import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// A budget setting locked while the budget's plan has entries (see
/// BudgetPlans.locksSettingsOf): changing it would not convert them.
enum PlanLockedSetting { percentMode, currency }

/// Why [setting] can't be changed, in the user's language.
String planLockMessage(BuildContext context, PlanLockedSetting setting) {
  final strings = _strings[context.locale.languageCode] ?? _strings["en"]!;
  return switch (setting) {
    PlanLockedSetting.percentMode => strings.percentMode,
    PlanLockedSetting.currency => strings.currency,
  };
}

// Kept here rather than in Cashew's generated translation files.
typedef _LockStrings = ({String percentMode, String currency});
const Map<String, _LockStrings> _strings = {
  "en": (
    percentMode: "This budget has amounts planned per period: switching "
        "between percent and amount would not convert them.",
    currency: "This budget has amounts planned per period: changing its "
        "currency would not convert them.",
  ),
  "fr": (
    percentMode: "Ce budget a des montants prévus par période : passer du "
        "pourcentage au montant ne les convertirait pas.",
    currency: "Ce budget a des montants prévus par période : changer sa "
        "devise ne les convertirait pas.",
  ),
};
