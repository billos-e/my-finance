import 'package:budget/functions.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/pastPeriodCorrection.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Asks whether a plan change applies to [period] only or from [period] on.
/// A period that has ended is corrected for itself only: the user confirms
/// that scope instead. Null when the user dismisses the question.
Future<PlanChangeScope?> askPlanChangeScope(
    BuildContext context, DateTimeRange period) async {
  final strings = _strings[context.locale.languageCode] ?? _strings["en"]!;
  final dates = getWordedDateShortMore(period.start) +
      " – " +
      getWordedDateShortMore(period.end);
  if (!planChangeScopesFor(
          (start: period.start, end: period.end), DateTime.now())
      .contains(PlanChangeScope.fromThisPeriodOn)) {
    final result = await openPopup(
      context,
      title: strings.pastPeriodTitle,
      description: dates + "\n\n" + strings.pastPeriodExplanation,
      icon: appStateSettings["outlinedIcons"]
          ? Icons.history_outlined
          : Icons.history_rounded,
      onSubmitLabel: strings.thisPeriodOnly,
      onSubmit: () => popRoute(context, PlanChangeScope.thisPeriodOnly),
    );
    return result is PlanChangeScope ? result : null;
  }
  final result = await openPopup(
    context,
    title: strings.title,
    description: dates,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.event_repeat_outlined
        : Icons.event_repeat_rounded,
    onCancelLabel: strings.thisPeriodOnly,
    onCancel: () => popRoute(context, PlanChangeScope.thisPeriodOnly),
    onSubmitLabel: strings.fromThisPeriodOn,
    onSubmit: () => popRoute(context, PlanChangeScope.fromThisPeriodOn),
  );
  return result is PlanChangeScope ? result : null;
}

// Kept here rather than in Cashew's generated translation files.
typedef _ScopeStrings = ({
  String title,
  String thisPeriodOnly,
  String fromThisPeriodOn,
  String pastPeriodTitle,
  String pastPeriodExplanation,
});
const Map<String, _ScopeStrings> _strings = {
  "en": (
    title: "Apply the new amount to",
    thisPeriodOnly: "This period only",
    fromThisPeriodOn: "From this period on",
    pastPeriodTitle: "Correct this past period",
    pastPeriodExplanation: "This period has ended: the correction applies to "
        "it only. To change later periods, open them.",
  ),
  "fr": (
    title: "Appliquer le nouveau montant à",
    thisPeriodOnly: "Cette période uniquement",
    fromThisPeriodOn: "À partir de cette période",
    pastPeriodTitle: "Corriger cette période passée",
    pastPeriodExplanation: "Cette période est terminée : la correction "
        "s’applique uniquement à elle. Pour modifier les périodes suivantes, "
        "ouvrez-les.",
  ),
};
