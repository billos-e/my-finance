// Resolution of the prévu of a période budgétaire from its plan entries
// (see GLOSSARY.md). Free of Flutter and of the database: the plan store in
// database/budgetPlanStore.dart is its only caller.

import 'package:budget/struct/budgetPeriod.dart';

/// Ponctuelle: applies to the period containing its date only.
/// Récurrente: applies to the periods starting on or after its date, until
/// the next récurrente.
// Stored by index: only append values.
enum PlanEntryKind { oneOff, recurring }

/// Where a plan change applies, chosen by the user on each change.
enum PlanChangeScope { thisPeriodOnly, fromThisPeriodOn }

/// What resolution needs from a plan entry. A null [amount] means no
/// allocation.
typedef PlanEntryFacts = ({
  PlanEntryKind kind,
  DateTime date,
  double? amount,
  DateTime modified,
});

/// Where the prévu of a period comes from: the base plan (the budget's
/// amount or Cashew's category limit), a ponctuelle or a récurrente.
enum PlanOrigin { base, oneOff, recurring }

/// The prévu for [period] (its `end` is its last day): the ponctuelle in the
/// period, else the latest récurrente starting no later than the period's
/// start, else [base]. Entries are compared by calendar day, so an entry
/// dated at midnight on a period's first day belongs to that period.
double? resolvePlannedAmount({
  required Iterable<PlanEntryFacts> entries,
  required BudgetPeriodRange period,
  required double? base,
}) =>
    resolvePlannedValue(entries: entries, period: period, base: base).amount;

/// [resolvePlannedAmount] with the origin of the amount.
({double? amount, PlanOrigin origin}) resolvePlannedValue({
  required Iterable<PlanEntryFacts> entries,
  required BudgetPeriodRange period,
  required double? base,
}) {
  final start = calendarDay(period.start);
  PlanEntryFacts? oneOff;
  PlanEntryFacts? recurring;
  for (final entry in entries) {
    final date = calendarDay(entry.date);
    if (entry.kind == PlanEntryKind.oneOff) {
      if (!isInPeriod(period, date)) continue;
      // Several ponctuelles in one period: the most recently modified wins.
      if (oneOff == null || entry.modified.isAfter(oneOff.modified)) {
        oneOff = entry;
      }
    } else {
      if (date.isAfter(start)) continue;
      if (recurring == null || _isLater(entry, recurring)) recurring = entry;
    }
  }
  if (oneOff != null) return (amount: oneOff.amount, origin: PlanOrigin.oneOff);
  if (recurring != null) {
    return (amount: recurring.amount, origin: PlanOrigin.recurring);
  }
  return (amount: base, origin: PlanOrigin.base);
}

/// What resolving a category's allocation needs: its parent, its base limit
/// (an amount in the currency of `walletFk`) and its plan entries.
typedef CategoryPlanFacts = ({
  String? mainCategoryPk,
  ({double amount, String walletFk})? base,
  Iterable<PlanEntryFacts> entries,
});

/// The allocation of a category for one period.
class PeriodAllocation {
  const PeriodAllocation({
    required this.categoryPk,
    required this.mainCategoryPk,
    required this.amount,
    required this.walletFk,
    required this.percent,
    required this.origin,
  });

  final String categoryPk;
  final String? mainCategoryPk;

  /// The prévu as an amount, in the currency of the wallet [walletFk], with
  /// percentages already converted.
  final double amount;
  final String walletFk;

  /// The planned percentage, for a budget in percent mode: of the montant
  /// global, or of the parent's allocation for a subcategory.
  final double? percent;
  final PlanOrigin origin;
}

/// The allocations of a budget for [period], by category; a category
/// without allocation is absent, one allocated zero is present. Plan entries
/// are in the budget's currency ([budgetWalletFk]), base limits in their own.
/// In percent mode, a percentage applies to [globalAmount], the montant
/// global of the period, or for a subcategory to its parent's allocation;
/// a subcategory whose parent has no allocation for the period has none, or
/// with [subcategoryWithoutParentOfGlobal], as in Cashew, is of
/// [globalAmount].
Map<String, PeriodAllocation> resolveAllocations({
  required Map<String, CategoryPlanFacts> categories,
  required BudgetPeriodRange period,
  required double globalAmount,
  required String budgetWalletFk,
  required bool inPercent,
  bool subcategoryWithoutParentOfGlobal = false,
}) {
  final result = <String, PeriodAllocation>{};
  PeriodAllocation? resolve(String categoryPk) {
    if (result.containsKey(categoryPk)) return result[categoryPk];
    final facts = categories[categoryPk];
    if (facts == null) return null;
    final value = resolvePlannedValue(
        entries: facts.entries, period: period, base: facts.base?.amount);
    final planned = value.amount;
    if (planned == null) return null;
    final PeriodAllocation allocation;
    if (inPercent) {
      final parentPk = facts.mainCategoryPk;
      double reference = globalAmount;
      if (parentPk != null && parentPk != categoryPk) {
        // Owner's rule, unlike Cashew: no parent allocation, none here.
        final parent = resolve(parentPk);
        if (parent != null) {
          reference = parent.amount;
        } else if (!subcategoryWithoutParentOfGlobal) {
          return null;
        }
      }
      allocation = PeriodAllocation(
        categoryPk: categoryPk,
        mainCategoryPk: facts.mainCategoryPk,
        amount: planned * reference / 100,
        walletFk: budgetWalletFk,
        percent: planned,
        origin: value.origin,
      );
    } else {
      allocation = PeriodAllocation(
        categoryPk: categoryPk,
        mainCategoryPk: facts.mainCategoryPk,
        amount: planned,
        walletFk: value.origin == PlanOrigin.base
            ? facts.base!.walletFk
            : budgetWalletFk,
        percent: null,
        origin: value.origin,
      );
    }
    return result[categoryPk] = allocation;
  }

  categories.keys.forEach(resolve);
  return result;
}

bool _isLater(PlanEntryFacts a, PlanEntryFacts b) {
  final byDate = calendarDay(a.date).compareTo(calendarDay(b.date));
  return byDate != 0 ? byDate > 0 : a.modified.isAfter(b.modified);
}

/// Whether [date]'s calendar day lies in [period], first and last days
/// included. Unlike budgetPeriodContaining, midnight on the first day is in.
bool isInPeriod(BudgetPeriodRange period, DateTime date) {
  final day = calendarDay(date);
  return !day.isBefore(calendarDay(period.start)) &&
      !day.isAfter(calendarDay(period.end));
}

DateTime calendarDay(DateTime d) => DateTime(d.year, d.month, d.day);
