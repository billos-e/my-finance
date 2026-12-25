// The initialisation of the plan after a Cashew backup is restored, part of
// the plan store (budgetPlanStore.dart). See "Sauvegardes et reprise depuis
// Cashew" in docs/cashew-budgetisation.md.
//
// A database upgraded from schema 46 or lower is a restored Cashew backup:
// the migration marks the import pending. On the next launch the user picks
// the date from which the current Cashew amounts apply; each earlier période
// budgétaire then gets ponctuelles equal to its réalisé, once.

import 'dart:convert';

import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/pages/budgetPage.dart' show determineBudgetPolarity;
import 'package:budget/struct/budgetPeriod.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/spendingSummaryHelper.dart';
import 'package:drift/drift.dart';

/// The last schema of Cashew. A database upgraded from it, or from an
/// earlier one, comes from a Cashew backup; My Finance starts at 47.
const int lastCashewSchemaVersion = 46;

// The pending import is a row of the app settings table, next to Cashew's
// settings row (settingsPk 0), so that it lives in the database it is about:
// restoring another backup replaces it, and a backup made before the
// initialisation still carries it.
const int _pendingImportPk = 47;

extension CashewImportPlan on FinanceDatabase {
  /// Records that the plan of a restored Cashew backup awaits its
  /// initialisation. Called by the migration only.
  Future<void> markCashewImportPending() =>
      into(appSettings).insertOnConflictUpdate(AppSettingsCompanion(
        settingsPk: const Value(_pendingImportPk),
        settingsJSON: Value(jsonEncode({"cashewImportPending": true})),
      ));

  /// Whether a restored Cashew backup awaits the initialisation of its plan.
  Future<bool> isCashewImportPending() async =>
      await (select(appSettings)
            ..where((s) => s.settingsPk.equals(_pendingImportPk)))
          .getSingleOrNull() !=
      null;

  /// Whether some budget has a plan to initialise: a recurring budget that is
  /// not shared (see [budgetUsesPlan]).
  Future<bool> hasBudgetsUsingPlan() async =>
      (await select(budgets).get()).any(budgetUsesPlan);

  /// Initialises the plan of a restored Cashew backup, once. The current
  /// Cashew amounts apply from the period containing [startDate] (default
  /// today). For each recurring budget that is not shared, archived ones
  /// included, every earlier period gets a ponctuelle equal to its réalisé:
  /// for the montant global, and for each category with a Cashew limit, zero
  /// included. Periods go back to the budget's start date, or to its first
  /// counted transaction if that is later. A future [startDate] counts as
  /// today: the réalisé of a period still to come is not known. Returns
  /// false, writing nothing, when no import is pending.
  Future<bool> initializePlanFromCashewImport(
      {DateTime? startDate, DateTime? now}) async {
    if (!await isCashewImportPending()) return false;
    final today = now ?? DateTime.now();
    final date =
        startDate == null || startDate.isAfter(today) ? today : startDate;
    final wallets = await getAllWallets();
    final allWallets = AllWallets(
        list: wallets, indexedByPk: {for (final w in wallets) w.walletPk: w});
    final parentOf = {
      for (final c in await select(categories).get())
        c.categoryPk: c.mainCategoryPk
    };
    final entries = <PlanEntriesCompanion>[
      for (final budget in await select(budgets).get())
        if (budgetUsesPlan(budget))
          ...await _importedPlanOf(budget, date, allWallets, parentOf),
    ];
    // The réalisé is read above, outside the transaction: the plan streams
    // the queries open would otherwise close with it.
    return transaction(() async {
      if (!await isCashewImportPending()) return false;
      await batch((b) => b.insertAll(planEntries, entries));
      await (delete(appSettings)
            ..where((s) => s.settingsPk.equals(_pendingImportPk)))
          .go();
      return true;
    });
  }

  Future<List<PlanEntriesCompanion>> _importedPlanOf(
    Budget budget,
    DateTime startDate,
    AllWallets allWallets,
    Map<String, String?> parentOf,
  ) async {
    budget = limitBudgetPeriod(budget);
    final starting = _periodContaining(budget, startDate);
    final firstCounted =
        await _firstCountedTransactionDate(budget, starting.start);
    if (firstCounted == null) return const [];
    final from = firstCounted.isAfter(budget.startDate)
        ? firstCounted
        : budget.startDate;
    final limitedCategories = {
      for (final limit
          in await getAllCategorySpendingLimitsInBudget(budget.budgetPk))
        if (parentOf.containsKey(limit.categoryFk)) limit.categoryFk
    };
    final inPercent = !budget.isAbsoluteSpendingLimit;
    // The réalisé is in the primary currency, plan entries in the budget's.
    final toBudgetCurrency =
        1 / amountRatioToPrimaryCurrencyGivenPk(allWallets, budget.walletFk);

    final result = <PlanEntriesCompanion>[];
    PlanEntriesCompanion entry(
            BudgetPeriodRange period, String? categoryPk, double amount) =>
        PlanEntriesCompanion.insert(
          budgetFk: budget.budgetPk,
          categoryFk: Value(categoryPk),
          kind: PlanEntryKind.oneOff,
          date: calendarDay(period.start),
          amount: Value(amount),
        );

    var period = _periodContaining(budget, from);
    while (period.start.isBefore(starting.start)) {
      final realised = await _realisedOf(budget, period, allWallets);
      // A negative réalisé, when income outweighs spending, plans nothing.
      final global = realised.global < 0 ? 0.0 : realised.global;
      result.add(entry(period, null, global * toBudgetCurrency));
      for (final categoryPk in limitedCategories) {
        final spent = realised.byCategory[categoryPk] ?? 0;
        final double amount;
        if (!inPercent) {
          amount = spent * toBudgetCurrency;
        } else {
          // A percentage of the montant global, or for a subcategory of its
          // parent's allocation, which is the parent's réalisé.
          final parentPk = parentOf[categoryPk];
          final reference = global == 0
              ? 0.0
              : parentPk == null || parentPk == categoryPk
                  ? global
                  : realised.byCategory[parentPk] ?? 0;
          amount = reference == 0 ? 0 : spent / reference * 100;
        }
        result.add(entry(period, categoryPk, amount));
      }
      final next = _periodContaining(budget, period.end.add(Duration(days: 1)));
      // A budget without cycle has a single period.
      if (!next.start.isAfter(period.start)) break;
      period = next;
    }
    return result;
  }

  // The réalisé of [period], in the primary currency, computed as on the
  // budget page: the montant global, and the spending of each category
  // (a main category's includes its subcategories').
  Future<({double global, Map<String, double> byCategory})> _realisedOf(
      Budget budget, BudgetPeriodRange period, AllWallets allWallets) async {
    final rows = await watchTotalSpentInEachCategoryInTimeRangeFromCategories(
      allWallets: allWallets,
      start: period.start,
      end: period.end,
      categoryFks: budget.categoryFks,
      categoryFksExclude: budget.categoryFksExclude,
      budgetTransactionFilters: budget.budgetTransactionFilters,
      memberTransactionFilters: budget.memberTransactionFilters,
      onlyShowTransactionsBelongingToBudgetPk: _addedOnlyBudgetPk(budget),
      budget: budget,
      countUnassignedTransactions: true,
      includeAllSubCategories: true,
    ).first;
    final summary = watchTotalSpentInTimeRangeHelper(
      dataInput: rows,
      showAllSubcategories: false,
      multiplyTotalBy: determineBudgetPolarity(budget),
    );
    return (
      global: summary.totalSpent,
      // Cashew compares a category's limit with its spending's absolute value.
      byCategory: {
        for (final row in rows) row.category.categoryPk: row.total.abs()
      },
    );
  }

  // The date of the first transaction [budget] counts from its start date
  // until [before], with the filters of the budget page.
  Future<DateTime?> _firstCountedTransactionDate(
      Budget budget, DateTime before) async {
    final end = before.subtract(Duration(days: 1));
    if (end.isBefore(budget.startDate)) return null;
    final counted = await getTransactionsInTimeRangeFromCategories(
      budget.startDate,
      end,
      budget.categoryFks,
      budget.categoryFksExclude,
      true,
      null,
      budget.budgetTransactionFilters,
      budget.memberTransactionFilters,
      onlyShowTransactionsBelongingToBudgetPk: _addedOnlyBudgetPk(budget),
      budget: budget,
    ).first;
    // Ordered from the latest.
    return counted.isEmpty ? null : counted.last.dateCreated;
  }
}

// As on the budget page: a shared or "added only" budget counts only the
// transactions added to it.
String? _addedOnlyBudgetPk(Budget budget) =>
    budget.sharedKey != null || budget.addedTransactionsOnly == true
        ? budget.budgetPk
        : null;

// [budget] must have gone through limitBudgetPeriod.
BudgetPeriodRange _periodContaining(Budget budget, DateTime date) =>
    budgetPeriodContaining(
      cycle: budget.reoccurrence == null
          ? null
          : BudgetCycle.values.byName(budget.reoccurrence!.name),
      periodLength: budget.periodLength,
      startDate: budget.startDate,
      endDate: budget.endDate,
      // Noon: midnight on a first day counts in the period before.
      date: DateTime(date.year, date.month, date.day, 12),
    );
