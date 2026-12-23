import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/budgetPeriod.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

void main() {
  setUp(() => database = openInMemoryDatabase());
  tearDown(() => database.close());

  test('getBudgetDate normalises the budget before finding the period', () {
    // Start time and a zero period length are fixed by limitBudgetPeriod.
    final budget = Budget(
      budgetPk: 'b',
      name: 'Courses',
      amount: 100000,
      startDate: DateTime(2026, 1, 15, 18, 30),
      endDate: DateTime(2026, 2, 14),
      income: false,
      archived: false,
      addedTransactionsOnly: false,
      periodLength: 0,
      reoccurrence: BudgetReoccurence.monthly,
      dateCreated: DateTime(2026, 1, 1),
      pinned: false,
      order: 0,
      walletFk: '0',
      isAbsoluteSpendingLimit: false,
    );

    final range = getBudgetDate(budget, DateTime(2026, 3, 20, 10));

    expect((range.start, range.end),
        (DateTime(2026, 3, 15), DateTime(2026, 4, 14)));
  });

  test('every Cashew recurrence has a budget cycle of the same name', () {
    // getBudgetDate converts by name; an upstream addition must be mirrored.
    for (final r in BudgetReoccurence.values) {
      expect(BudgetCycle.values.byName(r.name).name, r.name);
    }
  });
}
