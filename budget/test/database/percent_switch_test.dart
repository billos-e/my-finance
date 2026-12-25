import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/planEntriesSync.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// Switching a budget between percentages and amounts converts its plan
// entries, each with the montant global of its period: a ponctuelle with its
// own period's, a récurrente with its start period's. Examples from
// docs/cashew-budgetisation.md.
void main() {
  late FinanceDatabase db;
  final noWallets = AllWallets(list: [], indexedByPk: {});

  setUp(() async {
    db = openInMemoryDatabase();
    for (final (pk, parent) in [
      ('transport', null),
      ('carburant', 'transport'),
      ('vetements', null),
    ]) {
      await db.into(db.categories).insert(CategoriesCompanion.insert(
            categoryPk: Value(pk),
            name: pk,
            order: 0,
            mainCategoryPk: Value(parent),
          ));
    }
  });
  tearDown(() => db.close());

  Future<Budget> createBudget({required bool percent}) async {
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: const Value('courses'),
          name: 'Courses',
          amount: 100000,
          startDate: DateTime(2026, 1, 1),
          endDate: DateTime(2026, 1, 1),
          periodLength: 1,
          reoccurrence: const Value(BudgetReoccurence.monthly),
          order: 0,
          isAbsoluteSpendingLimit: Value(!percent),
        ));
    return db.getBudgetInstance('courses');
  }

  DateTimeRange month(int m) =>
      DateTimeRange(start: DateTime(2026, m, 1), end: DateTime(2026, m + 1, 0));

  Future<Budget> switchTo({required bool amounts}) async {
    final budget = await db.getBudgetInstance('courses');
    expect(await db.switchPercentMode(budget, noWallets, toAmounts: amounts),
        true);
    final switched = await db.getBudgetInstance('courses');
    expect(switched.isAbsoluteSpendingLimit, amounts);
    return switched;
  }

  Future<PeriodAllocation?> allocationIn(String category, int m) async => db
      .getAllocation(await db.getBudgetInstance('courses'), category, month(m));

  Future<double?> amountIn(String category, int m) async =>
      (await allocationIn(category, m))?.amount;

  Future<double?> percentIn(String category, int m) async =>
      (await allocationIn(category, m))?.percent;

  // Every allocation of every month of 2026, as amounts.
  Future<Map<String, double?>> yearOfAllocations() async => {
        for (var m = 1; m <= 12; m++)
          for (final c in ['transport', 'carburant', 'vetements'])
            '$c in month $m': await amountIn(c, m),
      };

  group('the scoping note\'s 20 % and 120 000 in June', () {
    test(
        'a récurrente of 20 000 from January becomes 20 %, '
        'so June\'s prévu goes to 24 000', () async {
      final budget = await createBudget(percent: false);
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(budget, 'transport', month(1), 20000,
          PlanChangeScope.fromThisPeriodOn);

      await switchTo(amounts: false);

      expect(await percentIn('transport', 1), 20);
      expect(await amountIn('transport', 5), 20000);
      expect(await amountIn('transport', 6), 24000);
      expect(await amountIn('transport', 7), 20000);
      // The montant global is an amount in both modes.
      final switched = await db.getBudgetInstance('courses');
      expect(await db.getGlobalAmount(switched, month(6)), 120000);
    });

    test(
        'a récurrente of 20 % from January becomes 20 000, '
        'so June\'s prévu goes from 24 000 to 20 000', () async {
      final budget = await createBudget(percent: true);
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'transport', month(1), 20, PlanChangeScope.fromThisPeriodOn);
      expect(await amountIn('transport', 6), 24000);

      await switchTo(amounts: true);

      expect(await amountIn('transport', 1), 20000);
      expect(await amountIn('transport', 6), 20000);
      expect(await amountIn('transport', 7), 20000);
      expect(await percentIn('transport', 6), isNull);
    });

    test(
        'a récurrente of 20 % from June becomes 24 000, '
        'so July\'s prévu goes from 20 000 to 24 000', () async {
      final budget = await createBudget(percent: true);
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'transport', month(6), 20, PlanChangeScope.fromThisPeriodOn);
      expect(await amountIn('transport', 7), 20000);

      await switchTo(amounts: true);

      expect(await amountIn('transport', 6), 24000);
      expect(await amountIn('transport', 7), 24000);
    });

    test('a ponctuelle converts with its own period\'s montant global',
        () async {
      final budget = await createBudget(percent: false);
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'transport', month(6), 30000, PlanChangeScope.thisPeriodOnly);

      await switchTo(amounts: false);
      expect(await percentIn('transport', 6), 25);
      expect(await amountIn('transport', 6), 30000);

      await switchTo(amounts: true);
      expect(await amountIn('transport', 6), 30000);
    });

    test('Cashew\'s limits still convert with the base amount', () async {
      final budget = await createBudget(percent: false);
      await db.createOrUpdateCategoryLimit(
        insert: true,
        CategoryBudgetLimit(
          categoryLimitPk: '-1',
          categoryFk: 'transport',
          budgetFk: 'courses',
          amount: 20000,
          walletFk: '0',
        ),
      );
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);

      await switchTo(amounts: false);

      expect(await percentIn('transport', 6), 20);
      expect(await amountIn('transport', 6), 24000);
      expect((await allocationIn('transport', 6))!.origin, PlanOrigin.base);
    });
  });

  test('a subcategory converts relative to its parent\'s allocation', () async {
    final budget = await createBudget(percent: false);
    await db.setAllocation(
        budget, 'transport', month(1), 30000, PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(
        budget, 'transport', month(3), 45000, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'carburant', month(2), 6000, PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(
        budget, 'carburant', month(3), 9000, PlanChangeScope.thisPeriodOnly);

    await switchTo(amounts: false);

    expect(await percentIn('carburant', 2), 20);
    expect(await amountIn('carburant', 2), 6000);
    expect(await percentIn('carburant', 3), 20);
    expect(await amountIn('carburant', 3), 9000);
  });

  test(
      'a subcategory without parent allocation converts with the montant '
      'global, as Cashew does for its limits', () async {
    final budget = await createBudget(percent: false);
    await db.setAllocation(
        budget, 'carburant', month(2), 5000, PlanChangeScope.thisPeriodOnly);

    await switchTo(amounts: false);
    // No parent allocation, none for the subcategory in percent mode.
    expect(await allocationIn('carburant', 2), isNull);

    await switchTo(amounts: true);
    expect(await amountIn('carburant', 2), 5000);
  });

  test(
      'a subcategory\'s récurrente starting without parent allocation is '
      'then a percentage of the parent\'s later allocation', () async {
    final budget = await createBudget(percent: false);
    await db.setAllocation(
        budget, 'carburant', month(2), 6000, PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(
        budget, 'transport', month(3), 30000, PlanChangeScope.fromThisPeriodOn);

    await switchTo(amounts: false);

    // 6 000 over February's montant global of 100 000, then of 30 000.
    expect(await percentIn('carburant', 4), 6);
    expect(await amountIn('carburant', 4), 1800);
  });

  test('zero stays zero, no allocation stays none', () async {
    final budget = await createBudget(percent: false);
    await db.setAllocation(
        budget, 'transport', month(1), 30000, PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(
        budget, 'transport', month(5), 0, PlanChangeScope.thisPeriodOnly);
    await db.stopAllocation(budget, 'transport', month(10));

    await switchTo(amounts: false);
    expect(await percentIn('transport', 5), 0);
    expect(await amountIn('transport', 5), 0);
    expect(await allocationIn('transport', 10), isNull);

    await switchTo(amounts: true);
    expect(await amountIn('transport', 5), 0);
    expect(await allocationIn('transport', 10), isNull);
  });

  test('an amount over a montant global of zero becomes 0 %', () async {
    final budget = await createBudget(percent: false);
    await db.setGlobalAmount(
        budget, month(8), 0, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'vetements', month(8), 10000, PlanChangeScope.thisPeriodOnly);

    await switchTo(amounts: false);

    expect(await percentIn('vetements', 8), 0);
    expect(await amountIn('vetements', 8), 0);
  });

  test('amounts to percentages and back gives the same plan', () async {
    final budget = await createBudget(percent: false);
    await db.setGlobalAmount(
        budget, month(3), 150000, PlanChangeScope.fromThisPeriodOn);
    await db.setGlobalAmount(
        budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'transport', month(1), 30000, PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(
        budget, 'transport', month(3), 45000, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'transport', month(5), 0, PlanChangeScope.thisPeriodOnly);
    await db.stopAllocation(budget, 'transport', month(10));
    await db.setAllocation(
        budget, 'carburant', month(2), 6000, PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(
        budget, 'carburant', month(3), 9000, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'vetements', month(1), 10000, PlanChangeScope.thisPeriodOnly);
    final before = await yearOfAllocations();

    await switchTo(amounts: false);
    await switchTo(amounts: true);

    expect(await yearOfAllocations(), before);
  });

  test('the converted plan reaches the other device through sync', () async {
    final budget = await createBudget(percent: false);
    await db.setGlobalAmount(
        budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'transport', month(1), 20000, PlanChangeScope.fromThisPeriodOn);
    final pwa = openInMemoryDatabase();
    addTearDown(pwa.close);
    for (final c in await db.select(db.categories).get()) {
      await pwa.into(pwa.categories).insert(c);
    }
    await pwa.processSyncLogs(await db.getPlanEntrySyncLogs(DateTime(0)));

    // Times are stored to the second: switch in a later one.
    final now = DateTime.now();
    final lastSynced = DateTime(
        now.year, now.month, now.day, now.hour, now.minute, now.second + 1);
    await Future.delayed(
        lastSynced.difference(now) + const Duration(milliseconds: 5));
    final switched = await switchTo(amounts: false);
    // The budget itself syncs on its own, with Cashew's mechanism.
    await pwa.into(pwa.budgets).insert(switched);
    await pwa.processSyncLogs(await db.getPlanEntrySyncLogs(lastSynced));

    final june = await pwa.getAllocation(switched, 'transport', month(6));
    expect(june!.percent, 20);
    expect(june.amount, 24000);
  });

  test('a custom budget with plan entries stays locked', () async {
    final budget = await createBudget(percent: true);
    await db.setAllocation(
        budget, 'transport', month(1), 20, PlanChangeScope.fromThisPeriodOn);
    await db.saveEditedBudget(
        budget.copyWith(reoccurrence: const Value(BudgetReoccurence.custom)));
    final custom = await db.getBudgetInstance('courses');

    expect(
        await db.switchPercentMode(custom, noWallets, toAmounts: true), false);
    expect(
        (await db.getBudgetInstance('courses')).isAbsoluteSpendingLimit, false);
  });
}
