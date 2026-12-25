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

  /// Gives up the initialisation of a restored Cashew backup: the import is
  /// no longer pending and nothing is written, so past periods keep the
  /// Cashew amounts as prévu.
  Future<void> abandonCashewImport() =>
      (delete(appSettings)..where((s) => s.settingsPk.equals(_pendingImportPk)))
          .go();

  /// Whether some budget has a plan to initialise: a recurring budget that is
  /// not shared (see [budgetUsesPlan]).
  Future<bool> hasBudgetsUsingPlan() async =>
      (await select(budgets).get()).any(budgetUsesPlan);

  /// Initialises the plan of a restored Cashew backup, once. The current
  /// Cashew amounts apply from the period containing [startDate] (default
  /// today). For each recurring budget that is not shared, archived ones
  /// included, every earlier period gets a ponctuelle equal to its réalisé:
  /// for the montant global, and for each category with a Cashew limit, zero
  /// included. Periods go back to the earliest known date: the budget's start
  /// date or its first counted transaction, whichever is earlier. A budget
  /// without counted transaction gets zeros from its start date on. A future
  /// [startDate] counts as today: the réalisé of a period still to come is
  /// not known. Returns false, writing nothing, when no import is pending.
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
      await abandonCashewImport();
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
    // Every counted transaction before the starting period, oldest first.
    final counted = await _countedTransactionDays(budget, starting.start);
    final from = counted.isNotEmpty && counted.first.isBefore(budget.startDate)
        ? counted.first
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

    // Each period before the starting one, with whether it counts a
    // transaction: a period without any has a réalisé of zero, unqueried.
    final periods = <(BudgetPeriodRange, bool)>[];
    for (final period in _periodsFrom(budget, from)) {
      if (!period.start.isBefore(starting.start)) break;
      final i = _firstOnOrAfter(counted, calendarDay(period.start));
      periods.add((
        period,
        i < counted.length && !counted[i].isAfter(calendarDay(period.end))
      ));
    }
    const nothing = (global: 0.0, byCategory: <String, double>{});
    // Queried together: the database runs them one after the other without
    // waiting for each result to come back.
    final realisedByPeriod = await Future.wait([
      for (final (period, hasTransactions) in periods)
        hasTransactions
            ? _realisedOf(budget, period, allWallets)
            : Future.value(nothing),
    ]);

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
    for (var i = 0; i < periods.length; i++) {
      final period = periods[i].$1;
      final realised = realisedByPeriod[i];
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

  // The calendar days of the transactions [budget] counts before [before],
  // oldest first, with the filters of the budget page. Balance corrections
  // are left out exactly as in the réalisé: both queries apply the budget's
  // filters through onlyShowIfFollowsFilters, which excludes them unless the
  // budget includes them.
  Future<List<DateTime>> _countedTransactionDays(
      Budget budget, DateTime before) async {
    final counted = await getTransactionsInTimeRangeFromCategories(
      DateTime(1900),
      DateTime(before.year, before.month, before.day - 1),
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
    return [for (final t in counted.reversed) calendarDay(t.dateCreated)];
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
      cycle: _cycleOf(budget),
      periodLength: budget.periodLength,
      startDate: budget.startDate,
      endDate: budget.endDate,
      // Noon: midnight on a first day counts in the period before.
      date: DateTime(date.year, date.month, date.day, 12),
    );

BudgetCycle? _cycleOf(Budget budget) => budget.reoccurrence == null
    ? null
    : BudgetCycle.values.byName(budget.reoccurrence!.name);

// The index of the first of the sorted [days] on or after [day].
int _firstOnOrAfter(List<DateTime> days, DateTime day) {
  var low = 0, high = days.length;
  while (low < high) {
    final mid = (low + high) ~/ 2;
    if (days[mid].isBefore(day)) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low;
}

// The successive periods of [budget] from the one containing [from], the
// same as _periodContaining gives. From the budget's start date on, each
// period follows the previous one as budgetPeriodContaining steps forward;
// before it, and into the first period from it, Cashew steps backwards,
// which month ends make irregular, so those periods are asked one by one.
// Dates are built from calendar fields: a Duration of days drifts across a
// daylight saving change.
// [budget] must have gone through limitBudgetPeriod.
Iterable<BudgetPeriodRange> _periodsFrom(Budget budget, DateTime from) sync* {
  final cycle = _cycleOf(budget);
  var period = _periodContaining(budget, from);
  while (true) {
    yield period;
    final end = period.end;
    final nextStart = DateTime(end.year, end.month, end.day + 1);
    final BudgetPeriodRange next;
    if (cycle == null || cycle == BudgetCycle.custom) {
      return; // A single period.
    } else if (period.start.isBefore(budget.startDate)) {
      next = _periodContaining(budget, nextStart);
    } else {
      final n = budget.periodLength;
      final nextEnd = switch (cycle) {
        BudgetCycle.daily =>
          DateTime(nextStart.year, nextStart.month, nextStart.day + n - 1),
        BudgetCycle.weekly =>
          DateTime(nextStart.year, nextStart.month, nextStart.day + 7 * n - 1),
        BudgetCycle.monthly =>
          DateTime(nextStart.year, nextStart.month + n, nextStart.day - 1),
        BudgetCycle.yearly =>
          DateTime(nextStart.year + n, nextStart.month, nextStart.day - 1),
        BudgetCycle.custom => throw StateError('unreachable'),
      };
      next = (start: nextStart, end: nextEnd);
    }
    // Never loop on a period that does not move forward.
    if (!next.start.isAfter(period.start)) return;
    period = next;
  }
}
