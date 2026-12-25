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
/// otherwise. Returns once the initialisation has succeeded.
Future<void> askCashewImportStartDate(BuildContext context) async {
  if (!await database.isCashewImportPending()) return;
  final strings = _strings[context.locale.languageCode] ?? _strings["en"]!;
  DateTime startDate = DateTime.now();
  // Without a budget having a plan, there is nothing to ask.
  final ask = await database.hasBudgetsUsingPlan();
  while (ask) {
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
  // Startup, and sync, wait until the initialisation succeeds: on failure
  // nothing is written and the import stays pending.
  while (true) {
    Object? error;
    await openLoadingPopupTryCatch(
      () => database.initializePlanFromCashewImport(startDate: startDate),
      context: context,
      onError: (e) => error = e,
    );
    if (error == null) break;
    await openPopup(
      context,
      title: strings.failed,
      description: error.toString(),
      icon: appStateSettings["outlinedIcons"]
          ? Icons.warning_outlined
          : Icons.warning_rounded,
      barrierDismissible: false,
      onSubmitLabel: strings.retry,
      onSubmit: () => popRoute(context),
    );
  }
  if (ask)
    openSnackbar(SnackbarMessage(
      title: strings.done,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.check_circle_outlined
          : Icons.check_circle_rounded,
    ));
}

// Kept here rather than in Cashew's generated translation files.
typedef _ImportStrings = ({
  String title,
  String Function(String date) description,
  String chooseDate,
  String confirm,
  String done,
  String failed,
  String retry,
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
    failed: "The budget plans could not be initialised",
    retry: "Retry",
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
    failed: "Le prévu des budgets n’a pas pu être initialisé",
    retry: "Réessayer",
  ),
};
