// The only entry point to the plan of a budget per période budgétaire
// (GLOSSARY.md): read the prévu of a period, write a change with its scope.
// Resolution itself lives in struct/budgetPlan.dart.

import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPeriod.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:drift/drift.dart';
import 'package:flutter/material.dart' show DateTimeRange;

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

  /// The plan of every budget, updated on each change. Widgets read it from
  /// the provider in widgets/watchBudgetPlans.dart.
  Stream<BudgetPlans> watchBudgetPlans() =>
      select(planEntries).watch().map(BudgetPlans.new);

  /// Saves an edited budget. A budget using the plan keeps its stored base
  /// amount whatever [edited] carries, and [change] goes to its plan, in the
  /// period of the edited cycle the user is viewing: the current one ([now])
  /// if [GlobalAmountChange.viewedPeriod] contains it, else the one holding
  /// the middle of the viewed period. Other budgets, and a budget becoming
  /// recurring, are saved as they are.
  Future<int> saveEditedBudget(Budget edited,
      {GlobalAmountChange? change, DateTime? now}) async {
    if (!budgetUsesPlan(edited)) return createOrUpdateBudget(edited);
    return transaction(() async {
      final stored = await getBudgetInstance(edited.budgetPk);
      // A budget becoming recurring takes its amount as base, as on creation.
      if (!budgetUsesPlan(stored)) return createOrUpdateBudget(edited);
      final budget = edited.copyWith(amount: stored.amount);
      final result = await createOrUpdateBudget(budget);
      if (change != null) {
        final period = _periodOf(
            limitBudgetPeriod(budget), _viewedDate(change.viewedPeriod, now));
        await setGlobalAmount(budget, period, change.amount, change.scope);
      }
      return result;
    });
  }

  /// Sets the montant global of [budget] to [amount] for [period] only, or
  /// from [period] on (see [PlanChangeScope]).
  Future<void> setGlobalAmount(Budget budget, DateTimeRange period,
          double amount, PlanChangeScope scope) =>
      _setPlannedAmount(budget.budgetPk, null, period, amount, scope);

  // A category allocation (ticket #9) is the same with a category.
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
