// The only entry point to the plan of a budget per période budgétaire
// (GLOSSARY.md): read the prévu of a period, write a change with its scope.
// Resolution itself lives in struct/budgetPlan.dart.

import 'dart:async';

import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPeriod.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/planBalance.dart';
import 'package:budget/struct/streamHelpers.dart';
import 'package:drift/drift.dart';
import 'package:flutter/material.dart' show DateTimeRange;

part 'budgetPlanActions.dart';
part 'budgetPlanBalance.dart';

/// A change of the montant global made while viewing [viewedPeriod].
typedef GlobalAmountChange = ({
  DateTimeRange viewedPeriod,
  double amount,
  PlanChangeScope scope,
});

/// Whether [budget]'s montant global is planned per period. A custom budget
/// is a single dated range and a shared budget keeps Cashew's single amount:
/// their `amount` is edited directly.
bool budgetUsesPlan(Budget budget) =>
    budget.reoccurrence != BudgetReoccurence.custom && budget.sharedKey == null;

extension BudgetPlanStore on FinanceDatabase {
  /// The montant global of [budget] for [period].
  Future<double> getGlobalAmount(Budget budget, DateTimeRange period) async =>
      BudgetPlans(await _entriesOf(budget.budgetPk))
          .globalAmount(budget, period);

  /// The plan of every budget, updated on each change, without the entries
  /// of a deleted category. Widgets read it from the provider in
  /// widgets/watchBudgetPlans.dart.
  Stream<BudgetPlans> watchBudgetPlans() =>
      _watchPlanTables(() async => BudgetPlans(await _liveEntries()));

  /// Saves an edited budget. A budget using the plan keeps its stored base
  /// amount whatever [edited] carries, and [change] goes to its plan, in the
  /// period of the edited cycle the user is viewing: the current one ([now])
  /// if [GlobalAmountChange.viewedPeriod] contains it, else the one holding
  /// the middle of the viewed period. Other budgets are saved as they are.
  /// Whatever its type, a budget whose plan has entries keeps its currency
  /// and percent mode (see [BudgetPlans.locksSettingsOf]).
  ///
  /// A budget's type, periodic or custom, is fixed at its creation (spec
  /// #2): an [edited] budget of the other type throws a
  /// [BudgetTypeChangeRefused] and nothing is saved.
  Future<int> saveEditedBudget(Budget edited,
      {GlobalAmountChange? change, DateTime? now}) {
    Future<int> save() async {
      final stored = await getBudgetInstance(edited.budgetPk);
      if (_isCustom(edited) != _isCustom(stored)) {
        throw BudgetTypeChangeRefused(edited.reoccurrence);
      }
      var budget = edited;
      if (BudgetPlans(await _liveEntries(stored.budgetPk))
          .locksSettingsOf(stored)) {
        budget = budget.copyWith(
            walletFk: stored.walletFk,
            isAbsoluteSpendingLimit: stored.isAbsoluteSpendingLimit);
      }
      if (!budgetUsesPlan(budget) || !budgetUsesPlan(stored)) {
        return createOrUpdateBudget(budget);
      }
      budget = budget.copyWith(amount: stored.amount);
      final result = await createOrUpdateBudget(budget);
      if (change != null) {
        final period = _periodOf(
            limitBudgetPeriod(budget), _viewedDate(change.viewedPeriod, now));
        await setGlobalAmount(budget, period, change.amount, change.scope);
      }
      return result;
    }

    // Saving a shared budget awaits Firestore (createOrUpdateBudget): inside
    // a local transaction, every other write would wait for Firebase.
    return edited.sharedKey != null ? save() : transaction(save);
  }

  /// Sets the montant global of [budget] to [amount] for [period] only, or
  /// from [period] on (see [PlanChangeScope]).
  Future<void> setGlobalAmount(Budget budget, DateTimeRange period,
          double amount, PlanChangeScope scope) =>
      _setPlannedAmount(budget.budgetPk, null, period, amount, scope);

  /// The allocation of [categoryPk] in [budget] for [period], null when the
  /// category has none.
  Future<PeriodAllocation?> getAllocation(
          Budget budget, String categoryPk, DateTimeRange period) async =>
      (await _readPlanInputs()).allocations(budget, period)[categoryPk];

  /// The allocations of the budget [budgetPk] for [period], by category,
  /// updated on each change of the budget, its plan, its base limits or the
  /// categories. Empty when the budget does not exist. Every listener shares
  /// one read of the plan per change.
  Stream<Map<String, PeriodAllocation>> watchAllocations(
          String budgetPk, DateTimeRange period) =>
      _sharedPlanInputs().map((inputs) {
        final budget = inputs.budgets[budgetPk];
        return budget == null
            ? <String, PeriodAllocation>{}
            : inputs.allocations(budget, period);
      });

  /// Sets the allocation of [categoryPk] in [budget] to [amount] (a
  /// percentage in percent mode, zero included) for [period] only, or from
  /// [period] on. A budget without plan (see [budgetUsesPlan]) keeps Cashew's
  /// single limit, in the currency of [walletFk]; for a shared budget, as in
  /// Cashew, zero removes it.
  Future<void> setAllocation(Budget budget, String categoryPk,
      DateTimeRange period, double amount, PlanChangeScope scope,
      {String? walletFk}) {
    if (budget.sharedKey != null && amount == 0) {
      return _deleteBaseLimit(budget, categoryPk);
    }
    if (!budgetUsesPlan(budget)) {
      return _setBaseLimit(
          budget, categoryPk, amount, walletFk ?? budget.walletFk);
    }
    return _setPlannedAmount(
        budget.budgetPk, categoryPk, period, amount, scope);
  }

  /// Removes the ponctuelle of [categoryPk] in [period], bringing back the
  /// récurrente of the period, if any. A budget without plan loses its limit.
  Future<void> removeAllocation(
      Budget budget, String categoryPk, DateTimeRange period) async {
    if (!budgetUsesPlan(budget)) return _deleteBaseLimit(budget, categoryPk);
    await _deleteEntries((await _entriesOf(budget.budgetPk)).where((e) =>
        e.categoryFk == categoryPk &&
        e.kind == PlanEntryKind.oneOff &&
        isInPeriod(_range(period), e.date)));
  }

  /// Leaves [categoryPk] without allocation from [period] on. A budget
  /// without plan loses its limit.
  Future<void> stopAllocation(
      Budget budget, String categoryPk, DateTimeRange period) {
    if (!budgetUsesPlan(budget)) return _deleteBaseLimit(budget, categoryPk);
    return _setPlannedAmount(budget.budgetPk, categoryPk, period, null,
        PlanChangeScope.fromThisPeriodOn);
  }

  /// [rows] with, for each category, its allocation of the budget [budgetPk]
  /// for [period] in place of Cashew's limit: a limit holding the allocation
  /// as an amount in the currency of its `walletFk`, or null without
  /// allocation. Read-only: never write such a limit back.
  Stream<List<CategoryWithTotal>> withPeriodAllocations(
          Stream<List<CategoryWithTotal>> rows,
          String budgetPk,
          DateTimeRange period) =>
      combineLatest(
        rows,
        watchAllocations(budgetPk, period),
        (List<CategoryWithTotal> rows,
                Map<String, PeriodAllocation> allocations) =>
            [
          for (final row in rows)
            CategoryWithTotal(
              category: row.category,
              total: row.total,
              transactionCount: row.transactionCount,
              categoryBudgetLimit:
                  _asLimit(budgetPk, allocations[row.category.categoryPk]),
            )
        ],
      );

  /// The sum of the allocations of [budgetPk] for [period]: of the main
  /// categories, or of the subcategories of [mainCategoryPk]. In amounts in
  /// the primary currency, or in planned percentages when [inAmounts] is
  /// false.
  Stream<double> watchTotalOfAllocations({
    required AllWallets allWallets,
    required String budgetPk,
    required DateTimeRange period,
    String? mainCategoryPk,
    required List<String>? categoryPks,
    required List<String>? categoryPksExclude,
    required bool inAmounts,
  }) =>
      watchAllocations(budgetPk, period).map((allocations) => allocations.values
          .where((a) =>
              a.mainCategoryPk == mainCategoryPk &&
              isInCategoryCheck(a.categoryPk, categoryPks, categoryPksExclude))
          .fold<double>(
              0,
              (sum, a) =>
                  sum +
                  (inAmounts
                      ? allocationToPrimaryCurrency(allWallets, a)
                      : a.percent ?? 0)));

  // What resolving any budget's allocations reads, in one go.
  Future<_PlanInputs> _readPlanInputs() async => _PlanInputs(
        budgets: await select(budgets).get(),
        categories: await select(categories).get(),
        limits: await select(categoryBudgetLimits).get(),
        entries: await select(planEntries).get(),
      );

  Stream<_PlanInputs> _sharedPlanInputs() =>
      _planInputsOf[this] ??= shareLatest(_watchPlanTables(_readPlanInputs));

  // Cashew's single limit, for a budget without plan.
  Future<void> _setBaseLimit(
      Budget budget, String categoryPk, double amount, String walletFk) async {
    final current = await _baseLimitOf(budget, categoryPk);
    await createOrUpdateCategoryLimit(
      insert: current == null,
      CategoryBudgetLimit(
        categoryLimitPk: current?.categoryLimitPk ?? "-1",
        categoryFk: categoryPk,
        budgetFk: budget.budgetPk,
        amount: amount,
        walletFk: walletFk,
      ),
    );
  }

  Future<void> _deleteBaseLimit(Budget budget, String categoryPk) async {
    final current = await _baseLimitOf(budget, categoryPk);
    if (current != null)
      await deleteCategoryBudgetLimit(current.categoryLimitPk);
  }

  Future<CategoryBudgetLimit?> _baseLimitOf(
          Budget budget, String categoryPk) async =>
      (await getAllCategorySpendingLimitsInBudget(budget.budgetPk))
          .where((l) => l.categoryFk == categoryPk)
          .firstOrNull;

  // Emits [read] now and again after each write to a table the plan reads.
  // Each listener gets its own reads, as with drift's watched queries.
  Stream<T> _watchPlanTables<T>(Future<T> Function() read) =>
      Stream.multi((controller) {
        var cancelled = false;
        var pending = Future<void>.value();
        // Reads one after the other, so the last value emitted is the latest.
        void refresh() => pending = pending.then((_) async {
              try {
                final value = await read();
                if (!cancelled) controller.add(value);
              } catch (e, s) {
                if (!cancelled) controller.addError(e, s);
              }
            });
        final updates = tableUpdates(TableUpdateQuery.onAllTables(
                [budgets, categories, categoryBudgetLimits, planEntries]))
            .listen((_) => refresh());
        refresh();
        controller.onCancel = () {
          cancelled = true;
          return updates.cancel();
        };
      });

  // A category allocation is the same with a category; a null amount stops it.
  Future<void> _setPlannedAmount(String budgetPk, String? categoryPk,
      DateTimeRange period, double? amount, PlanChangeScope scope) {
    final start = calendarDay(period.start);
    final kind = scope == PlanChangeScope.thisPeriodOnly
        ? PlanEntryKind.oneOff
        : PlanEntryKind.recurring;
    return transaction(() async {
      final entries = (await _entriesOf(budgetPk))
          .where((e) => e.categoryFk == categoryPk)
          .toList();
      // Update the entry deciding this period, if it is of the same kind.
      final current = entries
          .where((e) =>
              e.kind == kind &&
              (kind == PlanEntryKind.oneOff
                  ? isInPeriod(_range(period), e.date)
                  : calendarDay(e.date) == start))
          .fold<PlanEntry?>(
              null,
              (latest, e) => latest == null ||
                      e.dateTimeModified.isAfter(latest.dateTimeModified)
                  ? e
                  : latest);
      if (kind == PlanEntryKind.recurring) {
        // The user sets this period's amount explicitly: its own ponctuelle
        // would otherwise hide the change. Later ponctuelles keep priority.
        await _deleteEntries(entries.where((e) =>
            e.kind == PlanEntryKind.oneOff &&
            isInPeriod(_range(period), e.date)));
      }
      final now = DateTime.now();
      if (current != null) {
        await (update(planEntries)
              ..where((e) => e.planEntryPk.equals(current.planEntryPk)))
            .write(PlanEntriesCompanion(
                amount: Value(amount), dateTimeModified: Value(now)));
      } else {
        await into(planEntries).insert(PlanEntriesCompanion.insert(
          budgetFk: budgetPk,
          categoryFk: Value(categoryPk),
          kind: kind,
          date: start,
          amount: Value(amount),
          dateTimeModified: Value(now),
        ));
      }
    });
  }

  /// Deletes the whole plan of a budget, when the budget is deleted.
  Future<void> deletePlanOfBudget(String budgetPk) async =>
      _deleteEntries(await _entriesOf(budgetPk));

  // Every deletion of plan entries goes through here, so that each one is
  // logged for sync (database/planEntriesSync.dart).
  Future<void> _deleteEntries(Iterable<PlanEntry> entries) async {
    final pks = entries.map((e) => e.planEntryPk).toList();
    if (pks.isEmpty) return;
    await transaction(() async {
      // Not createDeleteLogs: it writes through the global database.
      for (final pk in pks) {
        await createDeleteLog(DeleteLogType.PlanEntry, pk);
      }
      await (delete(planEntries)..where((e) => e.planEntryPk.isIn(pks))).go();
    });
  }

  Future<List<PlanEntry>> _entriesOf(String budgetPk) =>
      (select(planEntries)..where((e) => e.budgetFk.equals(budgetPk))).get();
}

/// A snapshot of the plan entries of every budget, resolved synchronously.
class BudgetPlans {
  BudgetPlans(Iterable<PlanEntry> entries) {
    for (final entry in entries) {
      (_entriesByBudget[entry.budgetFk] ??= []).add(entry);
    }
  }

  final Map<String, List<PlanEntry>> _entriesByBudget = {};

  /// Whether the plan of [budget] has entries, whatever the budget's type.
  /// Its currency is then locked: changing it would not convert the entries.
  /// Its percent mode changes only through switchPercentMode (see
  /// locksPercentModeOf in database/budgetPlanActions.dart).
  bool locksSettingsOf(Budget budget) =>
      _entriesByBudget[budget.budgetPk]?.isNotEmpty ?? false;

  /// The montant global of [budget] for [period], in the budget's currency.
  double globalAmount(Budget budget, DateTimeRange period) =>
      !budgetUsesPlan(budget)
          ? budget.amount
          : resolvePlannedAmount(
                entries: (_entriesByBudget[budget.budgetPk] ?? [])
                    .where((e) => e.categoryFk == null)
                    .map(_facts),
                period: _range(period),
                base: budget.amount,
              ) ??
              0;
}

PlanEntryFacts _facts(PlanEntry e) => (
      kind: e.kind,
      date: e.date,
      amount: e.amount,
      modified: e.dateTimeModified,
    );

/// Thrown by [BudgetPlanStore.saveEditedBudget] when an edited budget
/// would switch between periodic and custom.
class BudgetTypeChangeRefused extends ArgumentError {
  BudgetTypeChangeRefused(BudgetReoccurence? reoccurrence)
      : super.value(reoccurrence, 'edited.reoccurrence',
            "A budget can't switch between periodic and custom");
}

bool _isCustom(Budget budget) =>
    budget.reoccurrence == BudgetReoccurence.custom;

BudgetPeriodRange _range(DateTimeRange period) =>
    (start: period.start, end: period.end);

DateTime _viewedDate(DateTimeRange viewed, DateTime? now) {
  final today = now ?? DateTime.now();
  if (isInPeriod(_range(viewed), today)) return today;
  final middle = viewed.start.add(viewed.end.difference(viewed.start) ~/ 2);
  // Noon: getBudgetDate counts midnight on a first day in the period before.
  return DateTime(middle.year, middle.month, middle.day, 12);
}

DateTimeRange _periodOf(Budget budget, DateTime date) {
  final period = budgetPeriodContaining(
    cycle: budget.reoccurrence == null
        ? null
        : BudgetCycle.values.byName(budget.reoccurrence!.name),
    periodLength: budget.periodLength,
    startDate: budget.startDate,
    endDate: budget.endDate,
    date: date,
  );
  return DateTimeRange(start: period.start, end: period.end);
}

/// [allocation]'s amount in the primary currency.
double allocationToPrimaryCurrency(
        AllWallets allWallets, PeriodAllocation allocation) =>
    allocation.amount *
    amountRatioToPrimaryCurrencyGivenPk(allWallets, allocation.walletFk);

CategoryBudgetLimit? _asLimit(String budgetPk, PeriodAllocation? allocation) =>
    allocation == null
        ? null
        : CategoryBudgetLimit(
            categoryLimitPk: '',
            categoryFk: allocation.categoryPk,
            budgetFk: budgetPk,
            amount: allocation.amount,
            walletFk: allocation.walletFk,
          );

// The shared plan stream of each open database.
final Expando<Stream<_PlanInputs>> _planInputsOf = Expando();

// A snapshot of everything allocations are resolved from.
class _PlanInputs {
  _PlanInputs({
    required Iterable<Budget> budgets,
    required Iterable<TransactionCategory> categories,
    required Iterable<CategoryBudgetLimit> limits,
    required Iterable<PlanEntry> entries,
  })  : budgets = {for (final b in budgets) b.budgetPk: b},
        _parentOf = {
          for (final c in categories) c.categoryPk: c.mainCategoryPk
        } {
    for (final limit in limits) {
      (_limitsByBudget[limit.budgetFk] ??= []).add(limit);
    }
    for (final entry in entries) {
      (_entriesByBudget[entry.budgetFk] ??= []).add(entry);
    }
  }

  final Map<String, Budget> budgets;
  final Map<String, String?> _parentOf;
  final Map<String, List<CategoryBudgetLimit>> _limitsByBudget = {};
  final Map<String, List<PlanEntry>> _entriesByBudget = {};

  Map<String, PeriodAllocation> allocations(
      Budget budget, DateTimeRange period) {
    final entries = budgetUsesPlan(budget)
        ? _entriesByBudget[budget.budgetPk] ?? const <PlanEntry>[]
        : const <PlanEntry>[];
    final limits = _limitsByBudget[budget.budgetPk] ?? const [];
    final allocated = {
      ...limits.map((l) => l.categoryFk),
      ...entries.map((e) => e.categoryFk).whereType<String>(),
    }.where(_parentOf.containsKey);
    final facts = <String, CategoryPlanFacts>{
      for (final pk in allocated)
        pk: (
          mainCategoryPk: _parentOf[pk],
          base: limits
              .where((l) => l.categoryFk == pk)
              .map((l) => (amount: l.amount, walletFk: l.walletFk))
              .firstOrNull,
          entries: entries.where((e) => e.categoryFk == pk).map(_facts),
        )
    };
    return resolveAllocations(
      categories: facts,
      period: _range(period),
      globalAmount: BudgetPlans(entries).globalAmount(budget, period),
      budgetWalletFk: budget.walletFk,
      inPercent: !budget.isAbsoluteSpendingLimit,
      // A shared budget keeps Cashew's behaviour (spec, Out of Scope).
      subcategoryWithoutParentOfGlobal: budget.sharedKey != null,
    );
  }
}
