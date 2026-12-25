import 'package:budget/database/budgetHistoryPlan.dart';
import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart' show getBudgetDate;
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// The history of a budget: each period's réalisé against the plan in force
// at the end of that period, read through the plan store. Periods come from
// getBudgetDate, as on the history page.
void main() {
  late FinanceDatabase db;
  late AllWallets allWallets;

  setUp(() async {
    db = openInMemoryDatabase();
    // getBudgetDate normalises the budget through the global database.
    database = db;
    await db.into(db.wallets).insert(WalletsCompanion.insert(
        walletPk: const Value('0'), name: 'Compte', order: 0));
    final wallets = await db.select(db.wallets).get();
    allWallets = AllWallets(
        list: wallets, indexedByPk: {for (final w in wallets) w.walletPk: w});
    await db.into(db.categories).insert(CategoriesCompanion.insert(
        categoryPk: const Value('nourriture'), name: 'Nourriture', order: 0));
    await db.into(db.categories).insert(CategoriesCompanion.insert(
        categoryPk: const Value('transport'), name: 'Transport', order: 1));
  });
  tearDown(() => db.close());

  Future<Budget> createBudget({
    double amount = 100000,
    BudgetReoccurence reoccurrence = BudgetReoccurence.monthly,
    int periodLength = 1,
    DateTime? startDate,
  }) async {
    final start = startDate ?? DateTime(2026, 1, 1);
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: const Value('courses'),
          name: 'Courses',
          amount: amount,
          startDate: start,
          endDate: start,
          periodLength: periodLength,
          reoccurrence: Value(reoccurrence),
          order: 0,
          isAbsoluteSpendingLimit: const Value(true),
        ));
    return db.getBudgetInstance('courses');
  }

  // The history's periods for these dates, newest first as on the page.
  List<DateTimeRange> periodsAt(Budget budget, List<DateTime> dates) =>
      [for (final date in dates) getBudgetDate(budget, date)];

  Future<List<double>> plannedPerPeriod(
          Budget budget, List<DateTimeRange> periods) async =>
      plannedGlobalAmountsPerPeriod(
        plans: await db.watchBudgetPlans().first,
        budget: budget,
        periods: periods,
        allWallets: allWallets,
      );

  Future<void> spend(String category, double amount, DateTime date) =>
      db.into(db.transactions).insert(TransactionsCompanion.insert(
            name: 'Dépense',
            amount: -amount,
            note: '',
            categoryFk: category,
            walletFk: const Value('0'),
            dateCreated: Value(date),
            income: const Value(false),
            paid: const Value(true),
          ));

  // A history row's category breakdown: réalisé and prévu by category.
  Future<Map<String, ({double spent, double? planned})>> breakdown(
      Budget budget, DateTimeRange period) async {
    final rows = await db
        .watchTotalSpentInEachCategoryInTimeRangeFromCategories(
          allWallets: allWallets,
          start: period.start,
          end: period.end,
          categoryFks: null,
          categoryFksExclude: null,
          budgetTransactionFilters: null,
          memberTransactionFilters: null,
          budget: budget,
        )
        .first;
    return {
      for (final row in rows)
        row.category.categoryPk: (
          spent: -row.total,
          planned: row.categoryBudgetLimit?.amount
        )
    };
  }

  Future<double?> allocation(
          Budget budget, String category, DateTimeRange period) async =>
      (await db.getAllocation(budget, category, period))?.amount;

  test(
      'food raised from 10 000 to 12 000 mid-month, 11 000 spent: 11 000 '
      'out of 12 000', () async {
    final budget = await createBudget();
    final january = getBudgetDate(budget, DateTime(2026, 1, 10));
    await db.setAllocation(
        budget, 'nourriture', january, 10000, PlanChangeScope.fromThisPeriodOn);
    await spend('nourriture', 6000, DateTime(2026, 1, 8, 12));

    // On 15 January, the allocation goes up for good.
    await db.setAllocation(
        budget,
        'nourriture',
        getBudgetDate(budget, DateTime(2026, 1, 15)),
        12000,
        PlanChangeScope.fromThisPeriodOn);
    await spend('nourriture', 5000, DateTime(2026, 1, 20, 12));

    final food = (await breakdown(budget, january))['nourriture']!;
    expect((food.spent, food.planned), (11000, 12000));
  });

  test('each period of the history uses its own montant global', () async {
    final budget = await createBudget();
    await db.setGlobalAmount(
        budget,
        getBudgetDate(budget, DateTime(2026, 3, 5)),
        120000,
        PlanChangeScope.fromThisPeriodOn);
    await db.setGlobalAmount(
        budget,
        getBudgetDate(budget, DateTime(2026, 5, 5)),
        90000,
        PlanChangeScope.thisPeriodOnly);

    final periods = periodsAt(budget, [
      DateTime(2026, 6, 5),
      DateTime(2026, 5, 5),
      DateTime(2026, 4, 5),
      DateTime(2026, 3, 5),
      DateTime(2026, 2, 5),
    ]);

    expect(await plannedPerPeriod(budget, periods),
        [120000, 90000, 120000, 120000, 100000]);
  });

  test('each period of the history uses its own allocations', () async {
    final budget = await createBudget();
    final march = getBudgetDate(budget, DateTime(2026, 3, 5));
    final april = getBudgetDate(budget, DateTime(2026, 4, 5));
    final may = getBudgetDate(budget, DateTime(2026, 5, 5));
    await db.setAllocation(
        budget, 'transport', march, 20000, PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(
        budget, 'transport', april, 25000, PlanChangeScope.thisPeriodOnly);
    await spend('transport', 21000, DateTime(2026, 3, 10, 12));
    await spend('transport', 21000, DateTime(2026, 4, 10, 12));
    await spend('transport', 21000, DateTime(2026, 5, 10, 12));

    expect((await breakdown(budget, march))['transport']!.planned, 20000);
    expect((await breakdown(budget, april))['transport']!.planned, 25000);
    expect((await breakdown(budget, may))['transport']!.planned, 20000);
  });

  test('each watched category has its own allocation per period', () async {
    final budget = await createBudget(startDate: DateTime(2026, 1, 15));
    final periods = periodsAt(budget, [
      DateTime(2026, 5, 1), // 15 April – 14 May
      DateTime(2026, 4, 10), // 15 March – 14 April
      DateTime(2026, 3, 1), // 15 February – 14 March
    ]);
    await db.setAllocation(budget, 'nourriture', periods[2], 10000,
        PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(budget, 'nourriture', periods[1], 12000,
        PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'transport', periods[0], 5000, PlanChangeScope.thisPeriodOnly);

    final planned = db.watchPlannedAllocationsPerPeriod(
      budgetPk: budget.budgetPk,
      categoryPks: ['nourriture', 'transport'],
      periods: periods,
      allWallets: allWallets,
    );

    expect(await planned.first, {
      'nourriture': [10000, 12000, 10000],
      'transport': [5000, null, null],
    });
  });

  test('watched allocations per period follow a correction', () async {
    final budget = await createBudget();
    final periods =
        periodsAt(budget, [DateTime(2026, 2, 5), DateTime(2026, 1, 5)]);
    await db.setAllocation(budget, 'nourriture', periods[1], 10000,
        PlanChangeScope.fromThisPeriodOn);
    final planned = db.watchPlannedAllocationsPerPeriod(
      budgetPk: budget.budgetPk,
      categoryPks: ['nourriture'],
      periods: periods,
      allWallets: allWallets,
    );
    final values = <Map<String, List<double?>>>[];
    final subscription = planned.listen(values.add);
    await pumpEventQueue();

    await db.setAllocation(
        budget, 'nourriture', periods[1], 9000, PlanChangeScope.thisPeriodOnly);
    await pumpEventQueue();
    await subscription.cancel();

    expect(values.last, {
      'nourriture': [10000, 9000]
    });
  });

  test('a monthly budget starting on the 15th: each period its own prévu',
      () async {
    final budget = await createBudget(startDate: DateTime(2026, 1, 15));
    // 15 March – 14 April.
    await db.setGlobalAmount(
        budget,
        getBudgetDate(budget, DateTime(2026, 3, 20)),
        80000,
        PlanChangeScope.thisPeriodOnly);
    // From 15 April on.
    await db.setGlobalAmount(
        budget,
        getBudgetDate(budget, DateTime(2026, 4, 20)),
        110000,
        PlanChangeScope.fromThisPeriodOn);

    final periods = periodsAt(budget, [
      DateTime(2026, 5, 1), // 15 April – 14 May
      DateTime(2026, 4, 10), // 15 March – 14 April
      DateTime(2026, 3, 1), // 15 February – 14 March
    ]);

    expect(periods.map((p) => p.start),
        [DateTime(2026, 4, 15), DateTime(2026, 3, 15), DateTime(2026, 2, 15)]);
    expect(await plannedPerPeriod(budget, periods), [110000, 80000, 100000]);
  });

  test('a two-week cycle: each fortnight its own prévu', () async {
    final budget = await createBudget(
      amount: 30000,
      reoccurrence: BudgetReoccurence.weekly,
      periodLength: 2,
      startDate: DateTime(2026, 1, 5),
    );
    await db.setGlobalAmount(
        budget,
        getBudgetDate(budget, DateTime(2026, 1, 20)),
        45000,
        PlanChangeScope.thisPeriodOnly);

    final periods = periodsAt(budget, [
      DateTime(2026, 2, 3), // 2 – 15 February
      DateTime(2026, 1, 20), // 19 January – 1 February
      DateTime(2026, 1, 6), // 5 – 18 January
    ]);

    expect(await plannedPerPeriod(budget, periods), [30000, 45000, 30000]);
  });

  test('correcting a past period changes no other period', () async {
    final budget = await createBudget();
    final months =
        periodsAt(budget, [for (int m = 12; m >= 1; m--) DateTime(2026, m, 5)]);
    final march = getBudgetDate(budget, DateTime(2026, 3, 5));
    await db.setAllocation(budget, 'nourriture', months.last, 10000,
        PlanChangeScope.fromThisPeriodOn);
    final globalBefore = await plannedPerPeriod(budget, months);
    final foodBefore = [
      for (final m in months) await allocation(budget, 'nourriture', m)
    ];

    // A correction made by opening March: this period only.
    await db.setGlobalAmount(
        budget, march, 95000, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'nourriture', march, 13000, PlanChangeScope.thisPeriodOnly);

    final globalAfter = await plannedPerPeriod(budget, months);
    final foodAfter = [
      for (final m in months) await allocation(budget, 'nourriture', m)
    ];
    final marchIndex = months.indexWhere((m) => m.start == march.start);
    for (int i = 0; i < months.length; i++) {
      if (i == marchIndex) continue;
      expect(globalAfter[i], globalBefore[i], reason: '${months[i]}');
      expect(foodAfter[i], foodBefore[i], reason: '${months[i]}');
    }
    expect((globalAfter[marchIndex], foodAfter[marchIndex]), (95000, 13000));
  });

  test('correcting a past period through the budget editor stays in it',
      () async {
    final budget = await createBudget();
    final march = getBudgetDate(budget, DateTime(2026, 3, 5));

    await db.saveEditedBudget(budget.copyWith(amount: 95000),
        change: (
          viewedPeriod: march,
          amount: 95000,
          scope: PlanChangeScope.thisPeriodOnly,
        ),
        now: DateTime(2026, 12, 25));

    final periods = periodsAt(budget,
        [DateTime(2026, 4, 5), DateTime(2026, 3, 5), DateTime(2026, 2, 5)]);
    expect(await plannedPerPeriod(budget, periods), [100000, 95000, 100000]);
    expect(
        await plannedPerPeriod(
            budget, [getBudgetDate(budget, DateTime(2026, 12, 25))]),
        [100000]);
  });

  group('no carry-over between periods', () {
    test('an overrun in January leaves February\'s prévu unchanged', () async {
      final budget = await createBudget();
      final january = getBudgetDate(budget, DateTime(2026, 1, 5));
      final february = getBudgetDate(budget, DateTime(2026, 2, 5));
      await db.setAllocation(budget, 'nourriture', january, 10000,
          PlanChangeScope.fromThisPeriodOn);
      await spend('nourriture', 13000, DateTime(2026, 1, 10, 12));
      await spend('transport', 95000, DateTime(2026, 1, 11, 12));

      expect(await plannedPerPeriod(budget, [february, january]),
          [100000, 100000]);
      final food = (await breakdown(budget, february))['nourriture'];
      expect(food, isNull, reason: 'nothing spent in February');
      expect(await allocation(budget, 'nourriture', february), 10000);
    });

    test('savings in January leave February\'s prévu unchanged', () async {
      final budget = await createBudget();
      final january = getBudgetDate(budget, DateTime(2026, 1, 5));
      final february = getBudgetDate(budget, DateTime(2026, 2, 5));
      await db.setAllocation(budget, 'nourriture', january, 10000,
          PlanChangeScope.fromThisPeriodOn);
      await spend('nourriture', 4000, DateTime(2026, 1, 10, 12));
      await spend('nourriture', 7000, DateTime(2026, 2, 10, 12));

      final food = (await breakdown(budget, february))['nourriture']!;
      expect((food.spent, food.planned), (7000, 10000));
      expect(await plannedPerPeriod(budget, [february]), [100000]);
    });
  });
}
