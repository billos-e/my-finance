import 'package:budget/database/budgetPlanImport.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:budget/widgets/util/showDatePicker.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// After a Cashew backup is restored, asks the date from which the current
/// amounts of its budgets apply (default today), then initialises the plan
/// of the earlier periods (database/budgetPlanImport.dart). Does nothing
/// otherwise. Returns once the user has answered.
Future<void> askCashewImportStartDate(BuildContext context) async {
  if (!await database.isCashewImportPending()) return;
  // No budget has a plan: nothing to ask.
  if (!await database.hasBudgetsUsingPlan()) {
    await database.initializePlanFromCashewImport();
    return;
  }
  final strings = _strings[context.locale.languageCode] ?? _strings["en"]!;
  DateTime startDate = DateTime.now();
  while (true) {
    final result = await openPopup(
      context,
      title: strings.title,
      description: strings
          .description(getWordedDateShortMore(startDate, includeYear: true)),
      icon: appStateSettings["outlinedIcons"]
          ? Icons.settings_backup_restore_outlined
          : Icons.settings_backup_restore_rounded,
      barrierDismissible: false,
      onExtraLabel: strings.chooseDate,
      onExtra: () => popRoute(context, false),
      onSubmitLabel: strings.confirm,
      onSubmit: () => popRoute(context, true),
    );
    if (result == true) break;
    // Closed with the back button: ask again.
    if (result != false) continue;
    final picked = await showCustomDatePicker(context, startDate);
    // The réalisé of a period still to come is not known.
    if (picked != null) {
      startDate = picked.isAfter(DateTime.now()) ? DateTime.now() : picked;
    }
  }
  await openLoadingPopupTryCatch(
    () => database.initializePlanFromCashewImport(startDate: startDate),
    context: context,
    onSuccess: (_) => openSnackbar(SnackbarMessage(
      title: strings.done,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.check_circle_outlined
          : Icons.check_circle_rounded,
    )),
  );
}

// Kept here rather than in Cashew's generated translation files.
typedef _ImportStrings = ({
  String title,
  String Function(String date) description,
  String chooseDate,
  String confirm,
  String done,
});
final Map<String, _ImportStrings> _strings = {
  "en": (
    title: "Cashew backup restored",
    description: (date) =>
        "The current amounts of your budgets apply from the period containing "
        "$date. The planned amounts of each earlier period are set to its "
        "actual spending, once.",
    chooseDate: "Choose a date",
    confirm: "Confirm",
    done: "Budget plans initialised",
  ),
  "fr": (
    title: "Sauvegarde Cashew restaurée",
    description: (date) =>
        "Les montants actuels de vos budgets s’appliquent à partir de la "
        "période qui contient le $date. Le prévu de chaque période antérieure "
        "est initialisé une seule fois avec son réalisé.",
    chooseDate: "Choisir une date",
    confirm: "Confirmer",
    done: "Prévu des budgets initialisé",
  ),
};
