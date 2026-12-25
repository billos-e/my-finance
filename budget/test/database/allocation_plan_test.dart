import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// Category allocations of a budget per période budgétaire, read and written
// through the plan store. The examples come from docs/cashew-budgetisation.md.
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
    bool percent = false,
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
          isAbsoluteSpendingLimit: Value(!percent),
        ));
    return db.getBudgetInstance('courses');
  }

  Future<void> createCategory(String pk, {String? parent}) =>
      db.into(db.categories).insert(CategoriesCompanion.insert(
            categoryPk: Value(pk),
            name: pk,
            order: 0,
            mainCategoryPk: Value(parent),
          ));

  DateTimeRange month(int year, int month) => DateTimeRange(
      start: DateTime(year, month, 1), end: DateTime(year, month + 1, 0));

  Future<double?> allocation(
          Budget budget, String category, DateTimeRange period) async =>
      (await db.getAllocation(budget, category, period))?.amount;

  // A Cashew category limit: the base plan of the category.
  Future<void> addBaseLimit(String category, double amount) =>
      db.createOrUpdateCategoryLimit(
        insert: true,
        CategoryBudgetLimit(
          categoryLimitPk: '-1',
          categoryFk: category,
          budgetFk: 'courses',
          amount: amount,
          walletFk: '0',
        ),
      );

  setUp(() async {
    await createCategory('transport');
    await createCategory('vetements');
  });

  test('a one-off allocation in January leaves February on the recurring one',
      () async {
    final budget = await createBudget();
    await db.setAllocation(budget, 'transport', month(2026, 1), 20000,
        PlanChangeScope.fromThisPeriodOn);

    await db.setAllocation(budget, 'transport', month(2026, 1), 35000,
        PlanChangeScope.thisPeriodOnly);

    expect(await allocation(budget, 'transport', month(2026, 1)), 35000);
    expect(await allocation(budget, 'transport', month(2026, 2)), 20000);
  });

  test('10 000 for clothing in January only leaves February without allocation',
      () async {
    final budget = await createBudget();

    await db.setAllocation(budget, 'vetements', month(2026, 1), 10000,
        PlanChangeScope.thisPeriodOnly);

    expect(await allocation(budget, 'vetements', month(2026, 1)), 10000);
    expect(await db.getAllocation(budget, 'vetements', month(2026, 2)), isNull);
    expect(
        await db.getAllocation(budget, 'vetements', month(2025, 12)), isNull);
  });

  group('transport at 30 000 in June against 25 000 from May', () {
    late Budget budget;
    setUp(() async {
      budget = await createBudget();
      await db.setAllocation(budget, 'transport', month(2026, 1), 20000,
          PlanChangeScope.fromThisPeriodOn);
      // June is prepared first, then the recurring amount changes from May.
      await db.setAllocation(budget, 'transport', month(2026, 6), 30000,
          PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(budget, 'transport', month(2026, 5), 25000,
          PlanChangeScope.fromThisPeriodOn);
    });

    test('June keeps 30 000, May and July use 25 000', () async {
      expect(await allocation(budget, 'transport', month(2026, 4)), 20000);
      expect(await allocation(budget, 'transport', month(2026, 5)), 25000);
      expect(await allocation(budget, 'transport', month(2026, 6)), 30000);
      expect(await allocation(budget, 'transport', month(2026, 7)), 25000);
    });

    test('removing the June one-off allocation brings back 25 000', () async {
      await db.removeAllocation(budget, 'transport', month(2026, 6));

      expect(await allocation(budget, 'transport', month(2026, 6)), 25000);
      expect(
          (await db.getAllocation(budget, 'transport', month(2026, 6)))!.origin,
          PlanOrigin.recurring);
    });

    test('a change from June on replaces the June one-off allocation',
        () async {
      await db.setAllocation(budget, 'transport', month(2026, 6), 28000,
          PlanChangeScope.fromThisPeriodOn);

      expect(await allocation(budget, 'transport', month(2026, 5)), 25000);
      expect(await allocation(budget, 'transport', month(2026, 6)), 28000);
      expect(await allocation(budget, 'transport', month(2026, 9)), 28000);
    });

    test('stopping from August leaves no allocation from then on', () async {
      await db.stopAllocation(budget, 'transport', month(2026, 8));

      expect(await allocation(budget, 'transport', month(2026, 7)), 25000);
      expect(
          await db.getAllocation(budget, 'transport', month(2026, 8)), isNull);
      expect(
          await db.getAllocation(budget, 'transport', month(2027, 1)), isNull);
    });

    test('stopping from June also drops the June one-off allocation', () async {
      await db.stopAllocation(budget, 'transport', month(2026, 6));

      expect(await allocation(budget, 'transport', month(2026, 5)), 25000);
      expect(
          await db.getAllocation(budget, 'transport', month(2026, 6)), isNull);
    });
  });

  group('in percent mode', () {
    test('20 % becomes 24 000 when June\'s montant global goes to 120 000',
        () async {
      final budget = await createBudget(amount: 100000, percent: true);
      await db.setAllocation(budget, 'transport', month(2026, 1), 20,
          PlanChangeScope.fromThisPeriodOn);
      expect(await allocation(budget, 'transport', month(2026, 6)), 20000);

      await db.setGlobalAmount(
          budget, month(2026, 6), 120000, PlanChangeScope.thisPeriodOnly);

      final june = await db.getAllocation(budget, 'transport', month(2026, 6));
      expect(june!.amount, 24000);
      expect(june.percent, 20);
      expect(await allocation(budget, 'transport', month(2026, 7)), 20000);
    });

    test('a subcategory is a percentage of its parent\'s allocation', () async {
      await createCategory('carburant', parent: 'transport');
      final budget = await createBudget(amount: 100000, percent: true);
      await db.setAllocation(budget, 'transport', month(2026, 1), 20,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'carburant', month(2026, 1), 50,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'transport', month(2026, 3), 30,
          PlanChangeScope.thisPeriodOnly);

      expect(await allocation(budget, 'carburant', month(2026, 2)), 10000);
      expect(await allocation(budget, 'carburant', month(2026, 3)), 15000);
    });

    test('a subcategory follows its parent\'s allocation, zero or stopped',
        () async {
      await createCategory('carburant', parent: 'transport');
      final budget = await createBudget(amount: 100000, percent: true);
      await db.setAllocation(budget, 'transport', month(2026, 4), 20,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'carburant', month(2026, 4), 50,
          PlanChangeScope.fromThisPeriodOn);

      await db.setAllocation(budget, 'transport', month(2026, 5), 0,
          PlanChangeScope.thisPeriodOnly);
      await db.stopAllocation(budget, 'transport', month(2026, 6));

      expect(await allocation(budget, 'carburant', month(2026, 4)), 10000);
      expect(await allocation(budget, 'carburant', month(2026, 5)), 0);
      expect(
          await db.getAllocation(budget, 'carburant', month(2026, 6)), isNull);
    });

    test('a subcategory whose parent never had an allocation has none',
        () async {
      await createCategory('carburant', parent: 'transport');
      final budget = await createBudget(amount: 100000, percent: true);
      await db.setAllocation(budget, 'carburant', month(2026, 1), 5,
          PlanChangeScope.fromThisPeriodOn);

      expect(
          await db.getAllocation(budget, 'carburant', month(2026, 2)), isNull);
    });

    test('a Cashew sub-limit without parent limit gives no allocation',
        () async {
      await createCategory('carburant', parent: 'transport');
      final budget = await createBudget(amount: 100000, percent: true);
      await addBaseLimit('carburant', 50);

      expect(
          await db.getAllocation(budget, 'carburant', month(2026, 2)), isNull);

      await db.setAllocation(budget, 'transport', month(2026, 3), 20,
          PlanChangeScope.thisPeriodOnly);
      expect(await allocation(budget, 'carburant', month(2026, 3)), 10000);
    });
  });

  test('zero is an allocation that replaces the recurring one for the period',
      () async {
    final budget = await createBudget();
    await db.setAllocation(budget, 'transport', month(2026, 1), 20000,
        PlanChangeScope.fromThisPeriodOn);

    await db.setAllocation(
        budget, 'transport', month(2026, 3), 0, PlanChangeScope.thisPeriodOnly);

    final march = await db.getAllocation(budget, 'transport', month(2026, 3));
    expect(march, isNotNull);
    expect(march!.amount, 0);
    expect(await allocation(budget, 'transport', month(2026, 4)), 20000);
  });

  group('Cashew\'s category limits are the base plan', () {
    test('a base limit applies from the budget\'s start until a change',
        () async {
      final budget = await createBudget();
      await addBaseLimit('transport', 15000);

      await db.setAllocation(budget, 'transport', month(2026, 4), 18000,
          PlanChangeScope.fromThisPeriodOn);

      final january =
          await db.getAllocation(budget, 'transport', month(2026, 1));
      expect(january!.amount, 15000);
      expect(january.origin, PlanOrigin.base);
      expect(await allocation(budget, 'transport', month(2026, 3)), 15000);
      expect(await allocation(budget, 'transport', month(2026, 4)), 18000);
    });

    test('no change ever rewrites a base limit of a recurring budget',
        () async {
      final budget = await createBudget();
      await addBaseLimit('transport', 15000);

      await db.setAllocation(budget, 'transport', month(2026, 2), 0,
          PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(budget, 'transport', month(2026, 4), 18000,
          PlanChangeScope.fromThisPeriodOn);
      await db.removeAllocation(budget, 'transport', month(2026, 2));
      await db.stopAllocation(budget, 'transport', month(2026, 6));

      // Periods before the changes still resolve to the base limit.
      for (final m in [1, 2, 3]) {
        final earlier =
            await db.getAllocation(budget, 'transport', month(2026, m));
        expect(earlier!.amount, 15000);
        expect(earlier.origin, PlanOrigin.base);
      }
      expect(await allocation(budget, 'transport', month(2026, 5)), 18000);
      expect(
          await db.getAllocation(budget, 'transport', month(2026, 6)), isNull);
    });

    test('a custom budget keeps a single limit, zero included', () async {
      final budget = await createBudget(
        reoccurrence: BudgetReoccurence.custom,
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 3, 31),
      );
      final range = DateTimeRange(
          start: DateTime(2026, 1, 1), end: DateTime(2026, 3, 31));

      await db.setAllocation(
          budget, 'transport', range, 12000, PlanChangeScope.thisPeriodOnly);
      final set = await db.getAllocation(budget, 'transport', range);
      expect(set!.amount, 12000);
      expect(set.origin, PlanOrigin.base);

      // Whatever the scope, the same single limit changes.
      await db.setAllocation(
          budget, 'transport', range, 0, PlanChangeScope.fromThisPeriodOn);
      final zero = await db.getAllocation(budget, 'transport', range);
      expect(zero!.amount, 0);
      expect(zero.origin, PlanOrigin.base);

      await db.removeAllocation(budget, 'transport', range);
      expect(await db.getAllocation(budget, 'transport', range), isNull);
    });
  });

  test('an allocation set on a period\'s first day stays in that period',
      () async {
    // Monthly from the 15th: the period 15 March – 14 April.
    final budget = await createBudget(startDate: DateTime(2026, 1, 15));
    final march =
        DateTimeRange(start: DateTime(2026, 3, 15), end: DateTime(2026, 4, 14));

    await db.setAllocation(
        budget, 'vetements', march, 8000, PlanChangeScope.thisPeriodOnly);

    expect(await allocation(budget, 'vetements', march), 8000);
    expect(
        await db.getAllocation(
            budget,
            'vetements',
            DateTimeRange(
                start: DateTime(2026, 2, 15), end: DateTime(2026, 3, 14))),
        isNull);
  });

  test('a two-week cycle plans each fortnight\'s allocations on their own',
      () async {
    final budget = await createBudget(
      reoccurrence: BudgetReoccurence.weekly,
      periodLength: 2,
      startDate: DateTime(2026, 1, 5),
    );
    DateTimeRange fortnight(DateTime start) =>
        DateTimeRange(start: start, end: start.add(const Duration(days: 13)));
    await db.setAllocation(budget, 'transport', fortnight(DateTime(2026, 1, 5)),
        5000, PlanChangeScope.fromThisPeriodOn);

    await db.setAllocation(budget, 'transport',
        fortnight(DateTime(2026, 1, 19)), 9000, PlanChangeScope.thisPeriodOnly);

    expect(
        await allocation(budget, 'transport', fortnight(DateTime(2026, 1, 5))),
        5000);
    expect(
        await allocation(budget, 'transport', fortnight(DateTime(2026, 1, 19))),
        9000);
    expect(
        await allocation(budget, 'transport', fortnight(DateTime(2026, 2, 2))),
        5000);
  });

  group('switching between percentages and amounts', () {
    final noWallets = AllWallets(list: [], indexedByPk: {});

    test('converts Cashew\'s limits while the plan has no entries', () async {
      final budget = await createBudget(amount: 100000, percent: true);
      await addBaseLimit('transport', 20);

      expect(
          await db.switchPercentMode(budget, noWallets, toAmounts: true), true);

      final switched = await db.getBudgetInstance('courses');
      expect(switched.isAbsoluteSpendingLimit, true);
      final march =
          await db.getAllocation(switched, 'transport', month(2026, 3));
      expect(march!.amount, 20000);
      expect(march.percent, isNull);
    });

    test('is refused once the plan has entries, changing nothing', () async {
      final budget = await createBudget(amount: 100000, percent: true);
      await addBaseLimit('transport', 20);
      await db.setGlobalAmount(
          budget, month(2026, 6), 120000, PlanChangeScope.thisPeriodOnly);

      expect(await db.switchPercentMode(budget, noWallets, toAmounts: true),
          false);

      final kept = await db.getBudgetInstance('courses');
      expect(kept.isAbsoluteSpendingLimit, false);
      expect(await allocation(kept, 'transport', month(2026, 5)), 20000);
      expect(await allocation(kept, 'transport', month(2026, 6)), 24000);
    });
  });

  test('a budget whose plan has entries keeps its currency and percent mode',
      () async {
    final budget = await createBudget(amount: 100000, percent: true);
    await db.setAllocation(budget, 'transport', month(2026, 1), 20,
        PlanChangeScope.fromThisPeriodOn);

    await db.saveEditedBudget(budget.copyWith(
        walletFk: 'autre', isAbsoluteSpendingLimit: true, name: 'Maison'));

    final saved = await db.getBudgetInstance('courses');
    expect(saved.name, 'Maison');
    expect(saved.walletFk, budget.walletFk);
    expect(await allocation(saved, 'transport', month(2026, 3)), 20000);
  });

  test('a shared budget keeps Cashew\'s limit: zero removes it', () async {
    final created = await createBudget();
    await db
        .update(db.budgets)
        .replace(created.copyWith(sharedKey: const Value('partage')));
    final budget = await db.getBudgetInstance('courses');

    await db.setAllocation(budget, 'transport', month(2026, 3), 12000,
        PlanChangeScope.thisPeriodOnly);
    expect(await allocation(budget, 'transport', month(2026, 1)), 12000);
    expect(await allocation(budget, 'transport', month(2026, 7)), 12000);

    await db.setAllocation(
        budget, 'transport', month(2026, 3), 0, PlanChangeScope.thisPeriodOnly);
    expect(await db.getAllocation(budget, 'transport', month(2026, 3)), isNull);
  });

  test('a round trip through custom can\'t bypass the locks', () async {
    final budget = await createBudget(amount: 100000, percent: true);
    await db.setAllocation(budget, 'transport', month(2026, 1), 20,
        PlanChangeScope.fromThisPeriodOn);

    await db.saveEditedBudget(budget.copyWith(
        reoccurrence: const Value(BudgetReoccurence.custom),
        walletFk: 'autre'));
    final custom = await db.getBudgetInstance('courses');
    expect(custom.walletFk, budget.walletFk);
    expect(
        await db.switchPercentMode(
            custom, AllWallets(list: [], indexedByPk: {}),
            toAmounts: true),
        false);
    await db.saveEditedBudget(
        custom.copyWith(reoccurrence: const Value(BudgetReoccurence.monthly)));

    final back = await db.getBudgetInstance('courses');
    expect(back.walletFk, budget.walletFk);
    expect(back.isAbsoluteSpendingLimit, false);
    expect(await allocation(back, 'transport', month(2026, 3)), 20000);
  });

  test('a shared budget keeps Cashew\'s subcategory percentage of the global',
      () async {
    await createCategory('carburant', parent: 'transport');
    final created = await createBudget(amount: 100000, percent: true);
    await db
        .update(db.budgets)
        .replace(created.copyWith(sharedKey: const Value('partage')));
    final budget = await db.getBudgetInstance('courses');

    await db.setAllocation(
        budget, 'carburant', month(2026, 1), 5, PlanChangeScope.thisPeriodOnly);

    expect(await allocation(budget, 'carburant', month(2026, 2)), 5000);
  });
}
