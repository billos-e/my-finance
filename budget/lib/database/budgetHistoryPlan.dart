// The prévu of each period shown in a budget's history (pastBudgetsPage.dart),
// read through the plan store (budgetPlanStore.dart).

import 'dart:async';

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

extension BudgetHistoryPlan on FinanceDatabase {
  /// The allocation of each of [categoryPks] in the budget [budgetPk] for
  /// each of [periods], in the same order, converted to the primary
  /// currency; null for a period without allocation. Updated on each change
  /// of the plan.
  Stream<Map<String, List<double?>>> watchPlannedAllocationsPerPeriod({
    required String budgetPk,
    required List<String> categoryPks,
    required List<DateTimeRange> periods,
    required AllWallets allWallets,
  }) =>
      _combineLatestAll([
        for (final period in periods) watchAllocations(budgetPk, period)
      ]).map((perPeriod) => {
            for (final categoryPk in categoryPks)
              categoryPk: [
                for (final allocations in perPeriod)
                  allocations[categoryPk] == null
                      ? null
                      : allocationToPrimaryCurrency(
                          allWallets, allocations[categoryPk]!)
              ]
          });
}

// The latest value of every stream, once each has one.
Stream<List<T>> _combineLatestAll<T>(List<Stream<T>> streams) {
  if (streams.isEmpty) return Stream.value(<T>[]);
  return Stream.multi((controller) {
    final latest = List<T?>.filled(streams.length, null);
    final has = List<bool>.filled(streams.length, false);
    final subscriptions = [
      for (int i = 0; i < streams.length; i++)
        streams[i].listen((value) {
          latest[i] = value;
          has[i] = true;
          if (has.every((h) => h)) controller.add(List<T>.from(latest));
        }, onError: controller.addError)
    ];
    controller.onCancel =
        () => Future.wait([for (final s in subscriptions) s.cancel()]);
  });
}
