// Budget period computation extracted from Cashew's getBudgetDate
// (functions.dart) so it can be tested without Flutter or the app database.
// getBudgetDate delegates here; keep the behaviour identical.

/// How a budget repeats. Mirrors BudgetReoccurence (database/tables.dart)
/// value for value, so convert with `BudgetCycle.values.byName(r.name)`.
enum BudgetCycle { custom, daily, weekly, monthly, yearly }

/// A budget period; `end` is its last day.
typedef BudgetPeriodRange = ({DateTime start, DateTime end});

/// The budget period containing [date].
///
/// A custom budget returns [startDate]..[endDate]. A recurring budget repeats
/// every [periodLength] units of [cycle] from [startDate], forwards and
/// backwards. A null [cycle] returns
/// [startDate] to one year later. Callers are expected to have normalised
/// [startDate] to midnight and [periodLength] to at least 1, as
/// `FinanceDatabase.limitBudgetPeriod` does.
///
/// At exactly midnight on a period's first day, [date] is counted in the
/// previous period.
BudgetPeriodRange budgetPeriodContaining({
  required BudgetCycle? cycle,
  required int periodLength,
  required DateTime startDate,
  required DateTime endDate,
  required DateTime date,
}) {
  if (cycle == BudgetCycle.custom) {
    return (start: startDate, end: endDate);
  }
  if (cycle != null) {
    DateTime step(DateTime from, int direction) {
      final n = periodLength * direction;
      switch (cycle) {
        case BudgetCycle.daily:
          return _offset(from, days: n);
        case BudgetCycle.weekly:
          return _offset(from, days: n * 7);
        case BudgetCycle.monthly:
          return _offset(from, months: n);
        case BudgetCycle.yearly:
          return _offset(from, years: n);
        case BudgetCycle.custom:
          throw StateError('unreachable');
      }
    }

    final at = date.millisecondsSinceEpoch;
    DateTime loopStart = startDate;
    DateTime loopEnd = step(loopStart, 1);
    if (at <= loopEnd.millisecondsSinceEpoch) {
      for (int i = 0; i < 10000; i++) {
        // Strictly after the start, as in Cashew.
        if (at > loopStart.millisecondsSinceEpoch &&
            at <= loopEnd.millisecondsSinceEpoch) {
          return (start: loopStart, end: _offset(loopEnd, days: -1));
        }
        loopStart = step(loopStart, -1);
        loopEnd = step(loopEnd, -1);
      }
    } else {
      for (int i = 0; i < 10000; i++) {
        if (at >= loopStart.millisecondsSinceEpoch &&
            at <= loopEnd.millisecondsSinceEpoch) {
          return (start: loopStart, end: _offset(loopEnd, days: -1));
        }
        loopStart = step(loopStart, 1);
        loopEnd = step(loopEnd, 1);
      }
    }
  }
  return (start: startDate, end: _offset(startDate, years: 1));
}

// Same as the DateTime.justDay extension in functions.dart: drops the time.
DateTime _offset(DateTime d, {int years = 0, int months = 0, int days = 0}) =>
    DateTime(d.year + years, d.month + months, d.day + days);
