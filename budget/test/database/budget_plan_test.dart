import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPeriod.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/in_memory_database.dart';

// The montant global of a budget per période budgétaire, read and written
// through the plan store. Periods are worked out by hand; `end` is the last
// day, as getBudgetDate returns it.
void main() {
  late FinanceDatabase db;

  setUp(() => db = openInMemoryDatabase());
  tearDown(() => db.close());

  Future<Budget> createBudget({
    double amount = 100000,
    BudgetReoccurence reoccurrence = BudgetReoccurence.monthly,
    int periodLength = 1,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final start = startDate ?? DateTime(2026, 1, 1);
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: const Value('courses'),
          name: 'Courses',
          amount: amount,
          startDate: start,
          endDate: endDate ?? start,
          periodLength: periodLength,
          reoccurrence: Value(reoccurrence),
          order: 0,
        ));
    return db.getBudgetInstance('courses');
  }

  // The period containing [date], as Cashew computes it (getBudgetDate).
  DateTimeRange periodOf(Budget budget, DateTime date) {
    final p = budgetPeriodContaining(
      cycle: BudgetCycle.values.byName(budget.reoccurrence!.name),
      periodLength: budget.periodLength,
      startDate: budget.startDate,
      endDate: budget.endDate,
      date: date,
    );
    return DateTimeRange(start: p.start, end: p.end);
  }

  DateTimeRange range(DateTime start, DateTime end) =>
      DateTimeRange(start: start, end: end);

  DateTimeRange month(int year, int month) => DateTimeRange(
      start: DateTime(year, month, 1), end: DateTime(year, month + 1, 0));

  test('the base amount is the montant global before any change', () async {
    final budget = await createBudget(amount: 100000);

    expect(await db.getGlobalAmount(budget, month(2026, 3)), 100000);
    expect(await db.getGlobalAmount(budget, month(2025, 11)), 100000);
  });

  test('a change for this period only affects that period alone', () async {
    final budget = await createBudget(amount: 100000);

    await db.setGlobalAmount(
        budget, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);

    expect(await db.getGlobalAmount(budget, month(2026, 2)), 100000);
    expect(await db.getGlobalAmount(budget, month(2026, 3)), 150000);
    expect(await db.getGlobalAmount(budget, month(2026, 4)), 100000);
  });

  test('a change from this period on applies forward, not to earlier periods',
      () async {
    final budget = await createBudget(amount: 100000);

    await db.setGlobalAmount(
        budget, month(2026, 5), 120000, PlanChangeScope.fromThisPeriodOn);
    await db.setGlobalAmount(
        budget, month(2026, 9), 90000, PlanChangeScope.fromThisPeriodOn);

    expect(await db.getGlobalAmount(budget, month(2026, 4)), 100000);
    expect(await db.getGlobalAmount(budget, month(2026, 5)), 120000);
    expect(await db.getGlobalAmount(budget, month(2026, 8)), 120000);
    expect(await db.getGlobalAmount(budget, month(2026, 9)), 90000);
    expect(await db.getGlobalAmount(budget, month(2027, 2)), 90000);
  });

  test('a later change from an earlier period stops at the next one', () async {
    final budget = await createBudget(amount: 100000);

    await db.setGlobalAmount(
        budget, month(2026, 9), 90000, PlanChangeScope.fromThisPeriodOn);
    await db.setGlobalAmount(
        budget, month(2026, 5), 120000, PlanChangeScope.fromThisPeriodOn);

    expect(await db.getGlobalAmount(budget, month(2026, 8)), 120000);
    expect(await db.getGlobalAmount(budget, month(2026, 9)), 90000);
  });

  test('a change for one period keeps priority over a later recurring change',
      () async {
    final budget = await createBudget(amount: 100000);

    await db.setGlobalAmount(
        budget, month(2026, 6), 130000, PlanChangeScope.thisPeriodOnly);
    await db.setGlobalAmount(
        budget, month(2026, 5), 125000, PlanChangeScope.fromThisPeriodOn);

    expect(await db.getGlobalAmount(budget, month(2026, 5)), 125000);
    expect(await db.getGlobalAmount(budget, month(2026, 6)), 130000);
    expect(await db.getGlobalAmount(budget, month(2026, 7)), 125000);
  });

  test('changing the same period again replaces its amount', () async {
    final budget = await createBudget(amount: 100000);

    for (final amount in [110000.0, 115000.0]) {
      await db.setGlobalAmount(
          budget, month(2026, 3), amount, PlanChangeScope.thisPeriodOnly);
      await db.setGlobalAmount(
          budget, month(2026, 6), amount, PlanChangeScope.fromThisPeriodOn);
    }

    expect(await db.getGlobalAmount(budget, month(2026, 3)), 115000);
    expect(await db.getGlobalAmount(budget, month(2026, 6)), 115000);
  });

  test(
      'a change from a period on replaces that period\'s one-off change; '
      'later one-off changes stay', () async {
    final budget = await createBudget(amount: 100000);

    await db.setGlobalAmount(
        budget, month(2026, 5), 130000, PlanChangeScope.thisPeriodOnly);
    await db.setGlobalAmount(
        budget, month(2026, 6), 140000, PlanChangeScope.thisPeriodOnly);
    await db.setGlobalAmount(
        budget, month(2026, 5), 125000, PlanChangeScope.fromThisPeriodOn);

    expect(await db.getGlobalAmount(budget, month(2026, 5)), 125000);
    expect(await db.getGlobalAmount(budget, month(2026, 6)), 140000);
  });

  group('monthly budget starting on the 15th', () {
    test('a change made on the first day of a period lands in that period',
        () async {
      final budget = await createBudget(startDate: DateTime(2026, 1, 15));
      // Opened on 15 March in the morning.
      final march = periodOf(budget, DateTime(2026, 3, 15, 9));
      expect(march, range(DateTime(2026, 3, 15), DateTime(2026, 4, 14)));

      await db.setGlobalAmount(
          budget, march, 150000, PlanChangeScope.thisPeriodOnly);

      final february = range(DateTime(2026, 2, 15), DateTime(2026, 3, 14));
      expect(await db.getGlobalAmount(budget, february), 100000);
      expect(await db.getGlobalAmount(budget, march), 150000);
      expect(
          await db.getGlobalAmount(
              budget, range(DateTime(2026, 4, 15), DateTime(2026, 5, 14))),
          100000);
    });

    test('a change from the first day of a period starts with that period',
        () async {
      final budget = await createBudget(startDate: DateTime(2026, 1, 15));
      final march = periodOf(budget, DateTime(2026, 3, 15, 9));

      await db.setGlobalAmount(
          budget, march, 150000, PlanChangeScope.fromThisPeriodOn);

      expect(
          await db.getGlobalAmount(
              budget, range(DateTime(2026, 2, 15), DateTime(2026, 3, 14))),
          100000);
      expect(await db.getGlobalAmount(budget, march), 150000);
    });
  });

  test('a two-week cycle plans each fortnight on its own', () async {
    final budget = await createBudget(
      reoccurrence: BudgetReoccurence.weekly,
      periodLength: 2,
      startDate: DateTime(2026, 1, 5),
    );
    final fortnight = periodOf(budget, DateTime(2026, 1, 27, 12));
    expect(fortnight, range(DateTime(2026, 1, 19), DateTime(2026, 2, 1)));

    await db.setGlobalAmount(
        budget, fortnight, 40000, PlanChangeScope.thisPeriodOnly);

    expect(
        await db.getGlobalAmount(
            budget, range(DateTime(2026, 1, 5), DateTime(2026, 1, 18))),
        100000);
    expect(await db.getGlobalAmount(budget, fortnight), 40000);
    expect(
        await db.getGlobalAmount(
            budget, range(DateTime(2026, 2, 2), DateTime(2026, 2, 15))),
        100000);
  });

  test('a monthly budget starting on the 31st plans its drifting periods',
      () async {
    final budget = await createBudget(startDate: DateTime(2026, 1, 31));
    final second = periodOf(budget, DateTime(2026, 3, 20, 12));
    expect(second, range(DateTime(2026, 3, 3), DateTime(2026, 4, 2)));

    await db.setGlobalAmount(
        budget, second, 80000, PlanChangeScope.thisPeriodOnly);

    expect(
        await db.getGlobalAmount(
            budget, range(DateTime(2026, 1, 31), DateTime(2026, 3, 2))),
        100000);
    expect(await db.getGlobalAmount(budget, second), 80000);
  });

  test('changes keep their dates when the budget cycle changes', () async {
    final monthly = await createBudget(amount: 100000);
    await db.setGlobalAmount(
        monthly, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await db.setGlobalAmount(
        monthly, month(2026, 5), 120000, PlanChangeScope.fromThisPeriodOn);

    // Switch to fortnights starting on Monday 5 January 2026.
    final fortnightly = monthly.copyWith(
      reoccurrence: const Value(BudgetReoccurence.weekly),
      periodLength: 2,
      startDate: DateTime(2026, 1, 5),
    );
    await db.update(db.budgets).replace(fortnightly);

    // 1 March falls in the fortnight 16 Feb – 1 Mar.
    expect(
        await db.getGlobalAmount(
            fortnightly, range(DateTime(2026, 2, 16), DateTime(2026, 3, 1))),
        150000);
    expect(
        await db.getGlobalAmount(
            fortnightly, range(DateTime(2026, 3, 2), DateTime(2026, 3, 15))),
        100000);
    // 1 May falls inside 27 Apr – 10 May: the change starts with the next one.
    expect(
        await db.getGlobalAmount(
            fortnightly, range(DateTime(2026, 4, 27), DateTime(2026, 5, 10))),
        100000);
    expect(
        await db.getGlobalAmount(
            fortnightly, range(DateTime(2026, 5, 11), DateTime(2026, 5, 24))),
        120000);
  });

  test('adding or editing a transaction does not change the prévu', () async {
    final budget = await createBudget(amount: 100000);
    await db.setGlobalAmount(
        budget, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await db.into(db.categories).insert(CategoriesCompanion.insert(
        categoryPk: const Value('food'), name: 'Nourriture', order: 0));

    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          transactionPk: const Value('t1'),
          name: 'Marché',
          amount: -170000,
          note: '',
          categoryFk: 'food',
          walletFk: const Value('0'),
          dateCreated: Value(DateTime(2026, 3, 10, 12)),
          income: const Value(false),
        ));
    expect(await db.getGlobalAmount(budget, month(2026, 3)), 150000);

    await (db.update(db.transactions)
          ..where((t) => t.transactionPk.equals('t1')))
        .write(const TransactionsCompanion(amount: Value(-5000)));
    expect(await db.getGlobalAmount(budget, month(2026, 3)), 150000);
    expect(await db.getGlobalAmount(budget, month(2026, 4)), 100000);
  });

  test('deleting a budget deletes its plan', () async {
    final budget = await createBudget(amount: 100000);
    await db.setGlobalAmount(
        budget, month(2026, 3), 150000, PlanChangeScope.fromThisPeriodOn);

    // deleteBudget relies on the app's globals.
    database = db;
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    await db.deleteBudget(null, budget);

    // A budget later created with the same key starts from its base amount.
    final recreated = await createBudget(amount: 70000);
    expect(await db.getGlobalAmount(recreated, month(2026, 3)), 70000);
  });

  test('the watched plan of every budget follows each change', () async {
    final budget = await createBudget(amount: 100000);
    final plans = db.watchBudgetPlans();

    expect((await plans.first).globalAmount(budget, month(2026, 3)), 100000);

    await db.setGlobalAmount(
        budget, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    final updated = await plans.first;
    expect(updated.globalAmount(budget, month(2026, 3)), 150000);
    expect(updated.globalAmount(budget, month(2026, 4)), 100000);
  });

  test('several one-off changes in one period: the latest modified wins',
      () async {
    final fortnightly = await createBudget(
      reoccurrence: BudgetReoccurence.weekly,
      periodLength: 2,
      startDate: DateTime(2026, 1, 5),
    );
    await db.setGlobalAmount(
        fortnightly,
        range(DateTime(2026, 1, 19), DateTime(2026, 2, 1)),
        60000,
        PlanChangeScope.thisPeriodOnly);
    // Modification times are stored to the second.
    await Future.delayed(const Duration(milliseconds: 1100));
    await db.setGlobalAmount(
        fortnightly,
        range(DateTime(2026, 1, 5), DateTime(2026, 1, 18)),
        40000,
        PlanChangeScope.thisPeriodOnly);

    // Switched to months, both changes fall in January.
    final monthly = fortnightly.copyWith(
      reoccurrence: const Value(BudgetReoccurence.monthly),
      periodLength: 1,
      startDate: DateTime(2026, 1, 1),
    );
    await db.update(db.budgets).replace(monthly);

    expect(await db.getGlobalAmount(monthly, month(2026, 1)), 40000);
  });

  group('saving an edited budget', () {
    test('never changes the base amount of a recurring budget', () async {
      final budget = await createBudget(amount: 100000);
      await db.setGlobalAmount(
          budget, month(2026, 3), 120000, PlanChangeScope.fromThisPeriodOn);

      // The edit form, opened in April, carries April's montant global; the
      // spending goals page saves it when the limit type is switched.
      await db.saveEditedBudget(
          budget.copyWith(amount: 120000, isAbsoluteSpendingLimit: true));

      final saved = await db.getBudgetInstance('courses');
      expect(saved.isAbsoluteSpendingLimit, true);
      expect(await db.getGlobalAmount(saved, month(2026, 1)), 100000);
      expect(await db.getGlobalAmount(saved, month(2026, 2)), 100000);
      expect(await db.getGlobalAmount(saved, month(2026, 4)), 120000);
    });

    test('puts an amount change in the viewed period of the new cycle',
        () async {
      final budget = await createBudget(amount: 100000);
      final today = DateTime(2026, 12, 24, 10);

      // Viewing December, the user moves the start to the 15th and sets
      // 150 000 for this period only.
      await db.saveEditedBudget(
        budget.copyWith(startDate: DateTime(2026, 1, 15)),
        change: (
          viewedPeriod: month(2026, 12),
          amount: 150000,
          scope: PlanChangeScope.thisPeriodOnly,
        ),
        now: today,
      );

      final saved = await db.getBudgetInstance('courses');
      expect(
          await db.getGlobalAmount(
              saved, range(DateTime(2026, 11, 15), DateTime(2026, 12, 14))),
          100000);
      expect(
          await db.getGlobalAmount(
              saved, range(DateTime(2026, 12, 15), DateTime(2027, 1, 14))),
          150000);
    });

    test('puts a past period\'s change in the matching period of the new cycle',
        () async {
      final budget = await createBudget(amount: 100000);

      await db.saveEditedBudget(
        budget.copyWith(startDate: DateTime(2026, 1, 15)),
        change: (
          viewedPeriod: month(2026, 6),
          amount: 150000,
          scope: PlanChangeScope.thisPeriodOnly,
        ),
        now: DateTime(2026, 12, 24, 10),
      );

      final saved = await db.getBudgetInstance('courses');
      // Mid-June falls in 15 June – 14 July.
      expect(
          await db.getGlobalAmount(
              saved, range(DateTime(2026, 6, 15), DateTime(2026, 7, 14))),
          150000);
      expect(
          await db.getGlobalAmount(
              saved, range(DateTime(2026, 5, 15), DateTime(2026, 6, 14))),
          100000);
    });

    test('a custom budget keeps its amount when its dates move', () async {
      final budget = await createBudget(
        amount: 50000,
        reoccurrence: BudgetReoccurence.custom,
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 31),
      );

      await db.saveEditedBudget(budget.copyWith(
          startDate: DateTime(2026, 2, 1), endDate: DateTime(2026, 2, 28)));

      final saved = await db.getBudgetInstance('courses');
      expect(
          await db.getGlobalAmount(
              saved, range(DateTime(2026, 2, 1), DateTime(2026, 2, 28))),
          50000);
    });

    test('a custom budget takes a new amount as its base', () async {
      final budget = await createBudget(
        amount: 50000,
        reoccurrence: BudgetReoccurence.custom,
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 31),
      );

      await db.saveEditedBudget(budget.copyWith(
          amount: 65000,
          startDate: DateTime(2026, 2, 1),
          endDate: DateTime(2026, 2, 28)));

      final saved = await db.getBudgetInstance('courses');
      expect(saved.amount, 65000);
      expect(
          await db.getGlobalAmount(
              saved, range(DateTime(2026, 2, 1), DateTime(2026, 2, 28))),
          65000);
    });

    test('a custom budget becoming monthly takes its amount as base', () async {
      final budget = await createBudget(
        amount: 50000,
        reoccurrence: BudgetReoccurence.custom,
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 31),
      );

      await db.saveEditedBudget(budget.copyWith(
          amount: 80000, reoccurrence: const Value(BudgetReoccurence.monthly)));

      final saved = await db.getBudgetInstance('courses');
      expect(await db.getGlobalAmount(saved, month(2026, 5)), 80000);
    });
  });
}
