// The prévu of each period shown in a budget's history (pastBudgetsPage.dart),
// read from the plan snapshot of budgetPlanStore.dart.

import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:flutter/material.dart' show DateTimeRange;

/// The montant global of [budget] for each of [periods], in the same order,
/// converted to the primary currency: the plan in force at the end of each
/// period. Each period has its own prévu; nothing carries over from one to
/// the next.
List<double> plannedGlobalAmountsPerPeriod({
  required BudgetPlans plans,
  required Budget budget,
  required List<DateTimeRange> periods,
  required AllWallets allWallets,
}) {
  final ratio =
      amountRatioToPrimaryCurrencyGivenPk(allWallets, budget.walletFk);
  return [
    for (final period in periods) plans.globalAmount(budget, period) * ratio
  ];
}
