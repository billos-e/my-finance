import 'package:budget/functions.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Asks whether a plan change applies to [period] only or from [period] on.
/// Null when the user dismisses the question.
Future<PlanChangeScope?> askPlanChangeScope(
    BuildContext context, DateTimeRange period) async {
  final strings = _strings[context.locale.languageCode] ?? _strings["en"]!;
  final result = await openPopup(
    context,
    title: strings.title,
    description: getWordedDateShortMore(period.start) +
        " – " +
        getWordedDateShortMore(period.end),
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
  String fromThisPeriodOn
});
const Map<String, _ScopeStrings> _strings = {
  "en": (
    title: "Apply the new amount to",
    thisPeriodOnly: "This period only",
    fromThisPeriodOn: "From this period on",
  ),
  "fr": (
    title: "Appliquer le nouveau montant à",
    thisPeriodOnly: "Cette période uniquement",
    fromThisPeriodOn: "À partir de cette période",
  ),
};
