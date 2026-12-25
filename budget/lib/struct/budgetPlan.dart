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

/// The prévu for [period] (its `end` is its last day): the ponctuelle in the
/// period, else the latest récurrente starting no later than the period's
/// start, else [base]. Entries are compared by calendar day, so an entry
/// dated at midnight on a period's first day belongs to that period.
double? resolvePlannedAmount({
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
  if (oneOff != null) return oneOff.amount;
  if (recurring != null) return recurring.amount;
  return base;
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
