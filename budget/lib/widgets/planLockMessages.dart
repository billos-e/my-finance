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

/// Why switching between percent and amount was refused, in the user's
/// language.
String percentSwitchRefusalMessage(
    BuildContext context, PercentSwitchRefusal refusal) {
  final strings = _strings[context.locale.languageCode] ?? _strings["en"]!;
  return switch (refusal) {
    PercentSwitchRefusal.lockedBudget => strings.percentMode,
    PercentSwitchRefusal.zeroReference => strings.zeroReference,
    PercentSwitchRefusal.noParentAllocation => strings.noParentAllocation,
  };
}

// Kept here rather than in Cashew's generated translation files.
typedef _LockStrings = ({
  String percentMode,
  String currency,
  String zeroReference,
  String noParentAllocation,
});
const Map<String, _LockStrings> _strings = {
  "en": (
    percentMode: "This budget has amounts planned per period, which a "
        "custom or shared budget can't convert: make it recurring again to "
        "switch between percent and amount.",
    currency: "This budget has amounts planned per period: changing its "
        "currency would not convert them.",
    zeroReference: "Can't switch: in some period, an allocation that isn't "
        "zero is over a global amount or a parent allocation of 0.",
    noParentAllocation: "Can't switch: in some period, a subcategory is "
        "planned while its parent category has no allocation.",
  ),
  "fr": (
    percentMode: "Ce budget a des montants prévus par période, qu'un budget "
        "personnalisé ou partagé ne peut pas convertir : repassez-le en budget "
        "récurrent pour passer du pourcentage au montant.",
    currency: "Ce budget a des montants prévus par période : changer sa "
        "devise ne les convertirait pas.",
    zeroReference: "Bascule impossible : dans une période, une allocation non "
        "nulle porte sur un montant global ou une allocation parente de 0.",
    noParentAllocation: "Bascule impossible : dans une période, une "
        "sous-catégorie a une allocation alors que sa catégorie parente n'en "
        "a pas.",
  ),
};
