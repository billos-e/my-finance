import 'package:budget/database/budgetPlanStore.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// A budget setting locked while the budget's plan has entries (see
/// BudgetPlans.locksSettingsOf and locksPercentModeOf): changing it would
/// not convert them.
enum PlanLockedSetting { percentMode, currency }

/// Why [setting] can't be changed, in the user's language.
String planLockMessage(BuildContext context, PlanLockedSetting setting) {
  final strings = _strings[context.locale.languageCode] ?? _strings["en"]!;
  return switch (setting) {
    PlanLockedSetting.percentMode => strings.percentMode,
    PlanLockedSetting.currency => strings.currency,
  };
}

/// Why switching between percent and amount was refused, and the first
/// period and the category to look at, in the user's language: "Bascule
/// impossible — juin 2025, Vêtements : montant global à 0."
String percentSwitchRefusalMessage(
    BuildContext context, PercentSwitchRefusal refusal) {
  final strings = _strings[context.locale.languageCode] ?? _strings["en"]!;
  final period = refusal.period;
  final parent = refusal.parentName;
  final String why;
  switch (refusal.block) {
    case PercentSwitchBlock.lockedBudget:
      return strings.percentMode;
    case PercentSwitchBlock.zeroReference:
      why = parent == null
          ? strings.globalAtZero
          : strings.parentAtZero.replaceAll("{parent}", parent);
    case PercentSwitchBlock.noParentAllocation:
      why = strings.parentWithout.replaceAll("{parent}", parent ?? "");
  }
  final where = [
    if (period != null) _periodLabel(context, period),
    if (refusal.categoryName != null) refusal.categoryName!,
  ].join(", ");
  return "${strings.cantSwitch} — $where${strings.colon}$why.";
}

// "juin 2025" for a calendar month, else its first and last days.
String _periodLabel(BuildContext context, DateTimeRange period) {
  final locale = context.locale.toString();
  final start = period.start;
  final end = period.end;
  if (start.day == 1 &&
      end.month == start.month &&
      DateTime(end.year, end.month, end.day + 1).month != end.month) {
    return DateFormat.yMMMM(locale).format(start);
  }
  final day = DateFormat.yMMMd(locale);
  return "${day.format(start)} – ${day.format(end)}";
}

// Kept here rather than in Cashew's generated translation files.
typedef _LockStrings = ({
  String percentMode,
  String currency,
  String cantSwitch,
  String colon,
  String globalAtZero,
  String parentAtZero,
  String parentWithout,
});
const Map<String, _LockStrings> _strings = {
  "en": (
    percentMode: "This budget has amounts planned per period, which a "
        "custom or shared budget can't convert: make it recurring again to "
        "switch between percent and amount.",
    currency: "This budget has amounts planned per period: changing its "
        "currency would not convert them.",
    cantSwitch: "Can't switch",
    colon: ": ",
    globalAtZero: "global amount at 0",
    parentAtZero: "{parent} at 0",
    parentWithout: "{parent} has no allocation",
  ),
  "fr": (
    percentMode: "Ce budget a des montants prévus par période, qu'un budget "
        "personnalisé ou partagé ne peut pas convertir : repassez-le en budget "
        "récurrent pour passer du pourcentage au montant.",
    currency: "Ce budget a des montants prévus par période : changer sa "
        "devise ne les convertirait pas.",
    cantSwitch: "Bascule impossible",
    colon: " : ",
    globalAtZero: "montant global à 0",
    parentAtZero: "{parent} à 0",
    parentWithout: "{parent} sans allocation",
  ),
};
