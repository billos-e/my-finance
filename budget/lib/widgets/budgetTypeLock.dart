import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// The recurrences an edited budget can pick, given its [current] one
/// (Cashew's "Custom", "Monthly"…): a budget's type, periodic or custom, is
/// fixed at its creation (spec #2), so only those of the same type.
List<String> recurrencesKeepingType(List<String> all, String current) =>
    all.where((r) => (r == "Custom") == (current == "Custom")).toList();

/// Why the edit page doesn't offer the other budget type, in the user's
/// language.
String budgetTypeLockMessage(BuildContext context) =>
    (_strings[context.locale.languageCode] ?? _strings["en"]!);

// Kept here rather than in Cashew's generated translation files.
const Map<String, String> _strings = {
  "en": "A budget stays periodic or custom: create a new budget to change "
      "its type.",
  "fr": "Un budget reste périodique ou personnalisé : créez un nouveau "
      "budget pour changer de type.",
};
