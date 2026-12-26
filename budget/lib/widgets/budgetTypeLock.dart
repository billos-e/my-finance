import 'package:budget/functions.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// The recurrences an edited budget can pick, given its [current] one
/// (Cashew's "Custom", "Monthly"…): a budget's type, periodic or custom, is
/// fixed at its creation (spec #2), so only those of the same type.
List<String> recurrencesKeepingType(List<String> all, String current) =>
    all.where((r) => (r == "Custom") == (current == "Custom")).toList();

/// Why the edit page doesn't offer the other budget type, in the user's
/// language.
String budgetTypeLockMessage(BuildContext context) => _stringsOf(context).lock;

/// Tells the user the save was refused because the budget's type changed
/// while its edit page was open (e.g. through shared sync).
void openBudgetTypeChangedPopup(BuildContext context) {
  final strings = _stringsOf(context);
  openPopup(
    context,
    title: strings.changedTitle,
    description: strings.changedDescription,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.event_busy_outlined
        : Icons.event_busy_rounded,
    onSubmitLabel: "ok".tr(),
    onSubmit: () => popRoute(context),
  );
}

_TypeStrings _stringsOf(BuildContext context) =>
    _strings[context.locale.languageCode] ?? _strings["en"]!;

// Kept here rather than in Cashew's generated translation files.
typedef _TypeStrings = ({
  String lock,
  String changedTitle,
  String changedDescription,
});
const Map<String, _TypeStrings> _strings = {
  "en": (
    lock: "A budget stays periodic or custom: create a new budget to change "
        "its type.",
    changedTitle: "Budget not saved",
    changedDescription: "This budget's type changed meanwhile: reopen it to "
        "edit it.",
  ),
  "fr": (
    lock: "Un budget reste périodique ou personnalisé : créez un nouveau "
        "budget pour changer de type.",
    changedTitle: "Budget non enregistré",
    changedDescription: "Le type de ce budget a changé entre-temps : "
        "rouvrez-le pour le modifier.",
  ),
};
