import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/planEntriesSync.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/syncClient.dart' show SyncLog;
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/in_memory_database.dart';

// Cashew's actions on budgets and categories keep the plan consistent:
// duplicating a budget copies its plan, deleting a budget or a category
// deletes the plan entries that belong to it.
void main() {
  late FinanceDatabase db;

  Future<void> createCategory(String pk, {String? parent}) =>
      db.into(db.categories).insert(CategoriesCompanion.insert(
            categoryPk: Value(pk),
            name: pk,
            order: 0,
            mainCategoryPk: Value(parent),
          ));

  setUp(() async {
    db = openInMemoryDatabase();
    // Cashew's delete and merge functions use the app's globals.
    database = db;
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    await createCategory('transport');
    await createCategory('carburant', parent: 'transport');
    await createCategory('vetements');
  });
  tearDown(() => db.close());

  Future<Budget> createBudget(String pk, {double amount = 100000}) async {
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: Value(pk),
          name: pk,
          amount: amount,
          startDate: DateTime(2026, 1, 1),
          endDate: DateTime(2026, 1, 1),
          periodLength: 1,
          reoccurrence: const Value(BudgetReoccurence.monthly),
          order: 0,
          isAbsoluteSpendingLimit: const Value(true),
        ));
    return db.getBudgetInstance(pk);
  }

  DateTimeRange month(int year, int month) => DateTimeRange(
      start: DateTime(year, month, 1), end: DateTime(year, month + 1, 0));

  Future<double?> allocation(
          Budget budget, String category, DateTimeRange period) async =>
      (await db.getAllocation(budget, category, period))?.amount;

  group('duplicating a budget', () {
    late Budget original;
    late Budget copy;

    setUp(() async {
      original = await createBudget('courses');
      await db.setGlobalAmount(
          original, month(2026, 3), 150000, PlanChangeScope.fromThisPeriodOn);
      await db.setGlobalAmount(
          original, month(2026, 6), 120000, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(original, 'transport', month(2026, 1), 25000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(original, 'vetements', month(2026, 2), 10000,
          PlanChangeScope.thisPeriodOnly);
      await db.stopAllocation(original, 'transport', month(2026, 8));
      copy = await createBudget('copie');
      await db.copyPlanOfBudget(from: original.budgetPk, to: copy.budgetPk);
    });

    test('gives the copy the same prévu in every period', () async {
      for (var m = 1; m <= 9; m++) {
        expect(await db.getGlobalAmount(copy, month(2026, m)),
            await db.getGlobalAmount(original, month(2026, m)),
            reason: 'montant global of month $m');
        for (final category in ['transport', 'vetements']) {
          expect(await allocation(copy, category, month(2026, m)),
              await allocation(original, category, month(2026, m)),
              reason: '$category in month $m');
        }
      }
      expect(await db.getGlobalAmount(copy, month(2026, 6)), 120000);
      expect(await allocation(copy, 'vetements', month(2026, 2)), 10000);
      expect(await db.getAllocation(copy, 'transport', month(2026, 8)), isNull);
    });

    test('leaves the two plans independent', () async {
      await db.setGlobalAmount(
          copy, month(2026, 6), 90000, PlanChangeScope.thisPeriodOnly);
      await db.removeAllocation(copy, 'vetements', month(2026, 2));
      await db.deletePlanOfBudget(original.budgetPk);

      expect(await db.getGlobalAmount(copy, month(2026, 6)), 90000);
      expect(await db.getGlobalAmount(copy, month(2026, 4)), 150000);
      expect(await db.getAllocation(copy, 'vetements', month(2026, 2)), isNull);
      expect(await allocation(copy, 'transport', month(2026, 5)), 25000);
      expect(await db.getGlobalAmount(original, month(2026, 6)), 100000);
    });
  });

  test('a copied plan breaks ties between changes as the original does',
      () async {
    // Two one-off changes, a second apart, in two fortnights...
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: const Value('quinzaine'),
          name: 'quinzaine',
          amount: 100000,
          startDate: DateTime(2026, 1, 5),
          endDate: DateTime(2026, 1, 5),
          periodLength: 2,
          reoccurrence: const Value(BudgetReoccurence.weekly),
          order: 0,
        ));
    final fortnightly = await db.getBudgetInstance('quinzaine');
    await db.setGlobalAmount(
        fortnightly,
        DateTimeRange(start: DateTime(2026, 1, 19), end: DateTime(2026, 2, 1)),
        60000,
        PlanChangeScope.thisPeriodOnly);
    await Future.delayed(const Duration(milliseconds: 1100));
    await db.setGlobalAmount(
        fortnightly,
        DateTimeRange(start: DateTime(2026, 1, 5), end: DateTime(2026, 1, 18)),
        40000,
        PlanChangeScope.thisPeriodOnly);
    // ...both in January once the budget is monthly.
    final original = fortnightly.copyWith(
      reoccurrence: const Value(BudgetReoccurence.monthly),
      periodLength: 1,
      startDate: DateTime(2026, 1, 1),
    );
    await db.update(db.budgets).replace(original);
    final copy = await createBudget('copie');

    await db.copyPlanOfBudget(from: original.budgetPk, to: copy.budgetPk);

    expect(await db.getGlobalAmount(original, month(2026, 1)), 40000);
    expect(await db.getGlobalAmount(copy, month(2026, 1)), 40000);
  });

  test('a custom budget has no plan to copy', () async {
    final original = await createBudget('courses');
    await db.setGlobalAmount(
        original, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await db.saveEditedBudget(
        original.copyWith(reoccurrence: const Value(BudgetReoccurence.custom)));
    final copy = await createBudget('copie');
    await db.saveEditedBudget(
        copy.copyWith(reoccurrence: const Value(BudgetReoccurence.custom)));

    await db.copyPlanOfBudget(from: original.budgetPk, to: copy.budgetPk);

    // The copy's settings stay free, and back to monthly it has no plan.
    final custom = await db.getBudgetInstance('copie');
    expect((await db.watchBudgetPlans().first).locksSettingsOf(custom), false);
    await db.saveEditedBudget(
        custom.copyWith(reoccurrence: const Value(BudgetReoccurence.monthly)));
    expect(
        await db.getGlobalAmount(
            await db.getBudgetInstance('copie'), month(2026, 3)),
        100000);
  });

  group('deleting a category', () {
    late Budget courses;
    late Budget maison;

    setUp(() async {
      courses = await createBudget('courses');
      maison = await createBudget('maison');
      for (final budget in [courses, maison]) {
        await db.setAllocation(budget, 'transport', month(2026, 1), 25000,
            PlanChangeScope.fromThisPeriodOn);
        await db.setAllocation(budget, 'carburant', month(2026, 3), 8000,
            PlanChangeScope.thisPeriodOnly);
        await db.setAllocation(budget, 'vetements', month(2026, 2), 10000,
            PlanChangeScope.fromThisPeriodOn);
      }
    });

    TransactionCategory category(String pk, {String? parent}) =>
        TransactionCategory(
          categoryPk: pk,
          name: pk,
          order: 0,
          income: false,
          dateCreated: DateTime(2026),
          mainCategoryPk: parent,
          methodAdded: null,
        );

    test('deletes its plan entries and its subcategories\' in every budget',
        () async {
      await db.deleteCategory('transport', 0);

      // A category later created with the same key starts without plan.
      await createCategory('transport');
      await createCategory('carburant', parent: 'transport');
      for (final budget in [courses, maison]) {
        expect(await db.getAllocation(budget, 'transport', month(2026, 2)),
            isNull);
        expect(await db.getAllocation(budget, 'carburant', month(2026, 3)),
            isNull);
        expect(await allocation(budget, 'vetements', month(2026, 4)), 10000);
      }
    });

    test('the deletion reaches the other device through sync', () async {
      final pwa = openInMemoryDatabase();
      addTearDown(pwa.close);
      // The PWA has the same categories, budget and plan, as after a sync.
      for (final c in await db.select(db.categories).get()) {
        await pwa.into(pwa.categories).insert(c);
      }
      await pwa.into(pwa.budgets).insert(courses);
      await pwa.processSyncLogs(await db.getPlanEntrySyncLogs(DateTime(0)));
      expect(await pwa.getAllocation(courses, 'transport', month(2026, 2)),
          isNotNull);

      // Times are stored to the second: delete in a later one.
      final now = DateTime.now();
      final lastSynced = DateTime(
          now.year, now.month, now.day, now.hour, now.minute, now.second + 1);
      await Future.delayed(
          lastSynced.difference(now) + const Duration(milliseconds: 5));
      await db.deleteCategory('transport', 0);
      // Only the plan's delete logs: the PWA keeps the category itself.
      await pwa.processSyncLogs([
        for (final log in await db.getAllNewDeleteLogs(lastSynced))
          if (log.type == DeleteLogType.PlanEntry)
            SyncLog(
              deleteLogType: log.type,
              pk: log.entryPk,
              transactionDateTime: log.dateTimeModified,
            ),
      ]);

      expect(await pwa.getAllocation(courses, 'transport', month(2026, 2)),
          isNull);
      expect(await pwa.getAllocation(courses, 'carburant', month(2026, 3)),
          isNull);
      expect(await pwa.getAllocation(courses, 'vetements', month(2026, 4)),
          isNotNull);
    });

    test('deleting a subcategory leaves its parent\'s plan', () async {
      await db.deleteCategory('carburant', 0);

      await createCategory('carburant', parent: 'transport');
      expect(
          await db.getAllocation(courses, 'carburant', month(2026, 3)), isNull);
      expect(await allocation(courses, 'transport', month(2026, 3)), 25000);
    });

    test('merging a subcategory into another deletes its plan', () async {
      await createCategory('peage', parent: 'transport');
      await db.mergeAndDeleteSubCategory(
          category('carburant', parent: 'transport'),
          category('peage', parent: 'transport'));

      await createCategory('carburant', parent: 'transport');
      expect(
          await db.getAllocation(courses, 'carburant', month(2026, 3)), isNull);
      expect(await db.getAllocation(courses, 'peage', month(2026, 3)), isNull);
    });

    test(
        'merging a category into another deletes its plan, keeps the target\'s '
        'and moves its subcategories with their plan', () async {
      await db.mergeAndDeleteCategory(
          category('transport'), category('vetements'));

      await createCategory('transport');
      expect(
          await db.getAllocation(courses, 'transport', month(2026, 2)), isNull);
      expect(await allocation(courses, 'vetements', month(2026, 2)), 10000);
      expect(await allocation(courses, 'carburant', month(2026, 3)), 8000);
    });
  });
}
