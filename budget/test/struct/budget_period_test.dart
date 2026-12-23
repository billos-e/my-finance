import 'package:budget/struct/budgetPeriod.dart';
import 'package:flutter_test/flutter_test.dart';

// Pins Cashew's current period computation (getBudgetDate). Expected periods
// are worked out by hand; `end` is the last day of the period.
void main() {
  ({DateTime start, DateTime end}) period(
    BudgetCycle? cycle,
    int periodLength,
    DateTime startDate,
    DateTime date, {
    DateTime? endDate,
  }) =>
      budgetPeriodContaining(
        cycle: cycle,
        periodLength: periodLength,
        startDate: startDate,
        endDate: endDate ?? startDate,
        date: date,
      );

  group('monthly budget starting on the 15th', () {
    final start = DateTime(2026, 1, 15);

    test('a date after the start falls in its monthly period', () {
      expect(period(BudgetCycle.monthly, 1, start, DateTime(2026, 3, 20, 10)),
          (start: DateTime(2026, 3, 15), end: DateTime(2026, 4, 14)));
    });

    test('a date before the start falls in an earlier monthly period', () {
      expect(period(BudgetCycle.monthly, 1, start, DateTime(2025, 11, 2, 12)),
          (start: DateTime(2025, 10, 15), end: DateTime(2025, 11, 14)));
    });

    test('midnight on the first day of a period counts in the previous one',
        () {
      expect(period(BudgetCycle.monthly, 1, start, DateTime(2026, 1, 15)),
          (start: DateTime(2025, 12, 15), end: DateTime(2026, 1, 14)));
      expect(period(BudgetCycle.monthly, 1, start, DateTime(2026, 3, 15)),
          (start: DateTime(2026, 2, 15), end: DateTime(2026, 3, 14)));
    });
  });

  test('a three-month cycle groups three calendar months', () {
    expect(
        period(BudgetCycle.monthly, 3, DateTime(2026, 1, 1),
            DateTime(2026, 8, 10, 9)),
        (start: DateTime(2026, 7, 1), end: DateTime(2026, 9, 30)));
  });

  test('a monthly budget starting on the 31st drifts after short months', () {
    // DateTime(2026, 2, 31) rolls over to 3 March, and later periods follow.
    final start = DateTime(2026, 1, 31);
    expect(period(BudgetCycle.monthly, 1, start, DateTime(2026, 2, 15, 12)),
        (start: DateTime(2026, 1, 31), end: DateTime(2026, 3, 2)));
    expect(period(BudgetCycle.monthly, 1, start, DateTime(2026, 3, 20, 12)),
        (start: DateTime(2026, 3, 3), end: DateTime(2026, 4, 2)));
  });

  group('two-week cycle starting on Monday 5 January 2026', () {
    final start = DateTime(2026, 1, 5);

    test('a date after the start falls in its fortnight', () {
      expect(period(BudgetCycle.weekly, 2, start, DateTime(2026, 1, 27, 9)),
          (start: DateTime(2026, 1, 19), end: DateTime(2026, 2, 1)));
    });

    test('a date before the start falls in an earlier fortnight', () {
      expect(period(BudgetCycle.weekly, 2, start, DateTime(2025, 12, 25, 12)),
          (start: DateTime(2025, 12, 22), end: DateTime(2026, 1, 4)));
    });
  });

  test('a daily budget period is the day of the date', () {
    expect(
        period(BudgetCycle.daily, 1, DateTime(2026, 1, 1),
            DateTime(2026, 2, 10, 15)),
        (start: DateTime(2026, 2, 10), end: DateTime(2026, 2, 10)));
  });

  test('a yearly budget runs from its start day to the eve a year later', () {
    expect(
        period(BudgetCycle.yearly, 1, DateTime(2025, 4, 1),
            DateTime(2026, 3, 31, 18)),
        (start: DateTime(2025, 4, 1), end: DateTime(2026, 3, 31)));
  });

  test('a custom budget is its own date range whatever the date', () {
    final start = DateTime(2026, 2, 3);
    final end = DateTime(2026, 2, 20);
    for (final date in [DateTime(2025, 6, 1), DateTime(2027, 1, 1)]) {
      expect(period(BudgetCycle.custom, 1, start, date, endDate: end),
          (start: start, end: end));
    }
  });

  test('a budget without a cycle spans one year from its start', () {
    expect(period(null, 1, DateTime(2026, 1, 15), DateTime(2030, 1, 1)),
        (start: DateTime(2026, 1, 15), end: DateTime(2027, 1, 15)));
  });
}
