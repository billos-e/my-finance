// Labels of the plan editor: the amount still à répartir of the period, or
// its excédent d'allocations, and whether each allocation is ponctuelle or
// récurrente (docs/cashew-budgetisation.md, GLOSSARY.md).

import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/planBalance.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/widgets.dart';

/// Whether an allocation is ponctuelle or récurrente. The base plan (the
/// amount or limit kept from Cashew) applies to every period from the
/// budget's start until a récurrente replaces it, so it reads as récurrente.
String planOriginLabel(BuildContext context, PlanOrigin origin) {
  final strings = _stringsOf(context);
  return origin == PlanOrigin.oneOff ? strings.oneOff : strings.recurring;
}

/// The reste à répartir of [balance], or its excédent d'allocations, with
/// [amount] its absolute value already formatted.
String planBalanceLabel(
    BuildContext context, PlanBalance balance, String amount) {
  final strings = _stringsOf(context);
  return (balance.isExcess ? strings.excess : strings.toAllocate) + amount;
}

_LabelStrings _stringsOf(BuildContext context) =>
    _strings[context.locale.languageCode] ?? _strings["en"]!;

// Kept here rather than in Cashew's generated translation files.
typedef _LabelStrings = ({
  String oneOff,
  String recurring,
  String toAllocate,
  String excess,
});
const Map<String, _LabelStrings> _strings = {
  "en": (
    oneOff: "One-off",
    recurring: "Recurring",
    toAllocate: "Left to allocate: ",
    excess: "Over-allocated by ",
  ),
  "fr": (
    oneOff: "Ponctuelle",
    recurring: "Récurrente",
    toAllocate: "Reste à répartir : ",
    excess: "Excédent d’allocations : ",
  ),
};
