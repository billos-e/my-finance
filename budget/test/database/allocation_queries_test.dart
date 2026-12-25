import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/spendingSummaryHelper.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// The queries joining category limits return the allocation of the period
// they are asked for, already converted to an amount.
void main() {
  late FinanceDatabase db;
  late AllWallets allWallets;
  late Budget budget;

  DateTimeRange month(int year, int month) => DateTimeRange(
      start: DateTime(year, month, 1), end: DateTime(year, month + 1, 0));

  Future<void> createCategory(String pk, {String? parent}) =>
      db.into(db.categories).insert(CategoriesCompanion.insert(
            categoryPk: Value(pk),
            name: pk,
            order: 0,
            mainCategoryPk: Value(parent),
          ));

  Future<Budget> createBudget({bool percent = false}) async {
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

  Future<List<CategoryWithTotal>> spendingByCategory(DateTimeRange period) => db
      .watchTotalSpentInEachCategoryInTimeRangeFromCategories(
        allWallets: allWallets,
        start: period.start,
        end: period.end,
        categoryFks: null,
        categoryFksExclude: null,
        budgetTransactionFilters: null,
        memberTransactionFilters: null,
        budget: budget,
        // As on the budget page.
        countUnassignedTransactions: true,
        includeAllSubCategories: true,
      )
      .first;

  setUp(() async {
    db = openInMemoryDatabase();
    await db.into(db.wallets).insert(WalletsCompanion.insert(
        walletPk: const Value('0'), name: 'Compte', order: 0));
    final wallets = await db.select(db.wallets).get();
    allWallets = AllWallets(
        list: wallets, indexedByPk: {for (final w in wallets) w.walletPk: w});
    await createCategory('transport');
    await createCategory('vetements');
    await createCategory('nourriture');
  });
  tearDown(() => db.close());

  group('spending by category', () {
    test('carries each category\'s allocation for the period', () async {
      budget = await createBudget();
      await db.setAllocation(budget, 'transport', month(2026, 1), 25000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'transport', month(2026, 6), 30000,
          PlanChangeScope.thisPeriodOnly);
      await spend('transport', 12000, DateTime(2026, 6, 10, 12));
      await spend('transport', 9000, DateTime(2026, 7, 10, 12));

      final june = await spendingByCategory(month(2026, 6));
      final july = await spendingByCategory(month(2026, 7));

      expect(june.single.categoryBudgetLimit!.amount, 30000);
      expect(july.single.categoryBudgetLimit!.amount, 25000);
    });

    test('3 000 spent on a zero allocation is a 3 000 overrun', () async {
      budget = await createBudget();
      await db.setAllocation(budget, 'transport', month(2026, 1), 20000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'transport', month(2026, 3), 0,
          PlanChangeScope.thisPeriodOnly);
      await spend('transport', 3000, DateTime(2026, 3, 5, 12));

      final transport = (await spendingByCategory(month(2026, 3))).single;

      final planned = transport.categoryBudgetLimit!.amount;
      expect(transport.total.abs() - planned, 3000);
    });

    test('spending without allocation still counts in the réalisé', () async {
      budget = await createBudget();
      await db.setAllocation(budget, 'transport', month(2026, 1), 20000,
          PlanChangeScope.fromThisPeriodOn);
      await spend('transport', 5000, DateTime(2026, 2, 3, 12));
      await spend('nourriture', 7000, DateTime(2026, 2, 4, 12));

      final february = await spendingByCategory(month(2026, 2));

      final food =
          february.singleWhere((c) => c.category.categoryPk == 'nourriture');
      expect(food.categoryBudgetLimit, isNull);
      // The budget page's réalisé.
      final summary = watchTotalSpentInTimeRangeHelper(
          dataInput: february,
          showAllSubcategories: false,
          multiplyTotalBy: -1);
      expect(summary.totalSpent, 12000);
    });

    test('converts a percentage with the period\'s montant global', () async {
      budget = await createBudget(percent: true);
      await db.setAllocation(budget, 'transport', month(2026, 1), 20,
          PlanChangeScope.fromThisPeriodOn);
      await db.setGlobalAmount(
          budget, month(2026, 6), 120000, PlanChangeScope.thisPeriodOnly);
      await spend('transport', 1000, DateTime(2026, 6, 2, 12));

      final june = await spendingByCategory(month(2026, 6));

      expect(june.single.categoryBudgetLimit!.amount, 24000);
    });

    test('follows a change of the plan', () async {
      budget = await createBudget();
      await spend('transport', 1000, DateTime(2026, 6, 2, 12));
      final stream = db.watchTotalSpentInEachCategoryInTimeRangeFromCategories(
        allWallets: allWallets,
        start: month(2026, 6).start,
        end: month(2026, 6).end,
        categoryFks: null,
        categoryFksExclude: null,
        budgetTransactionFilters: null,
        memberTransactionFilters: null,
        budget: budget,
      );
      final limits = stream
          .map((list) => list.single.categoryBudgetLimit?.amount)
          .distinct();

      final seen = limits.take(2).toList();
      await Future.delayed(const Duration(milliseconds: 50));
      await db.setAllocation(budget, 'transport', month(2026, 6), 4000,
          PlanChangeScope.thisPeriodOnly);

      expect(await seen, [null, 4000]);
    });
  });

  test('every category with its allocation for the period', () async {
    budget = await createBudget();
    await db.setAllocation(budget, 'transport', month(2026, 1), 20000,
        PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(budget, 'vetements', month(2026, 1), 10000,
        PlanChangeScope.thisPeriodOnly);

    Future<Map<String, double?>> limitsIn(DateTimeRange period) async => {
          for (final c in await db
              .watchAllCategoryLimitsInBudgetWithCategory('courses',
                  period: period)
              .first)
            c.category.categoryPk: c.categoryBudgetLimit?.amount
        };

    expect(await limitsIn(month(2026, 1)),
        {'transport': 20000, 'vetements': 10000, 'nourriture': null});
    expect(await limitsIn(month(2026, 2)),
        {'transport': 20000, 'vetements': null, 'nourriture': null});
  });

  test('the allocation of one category for the period', () async {
    budget = await createBudget(percent: true);
    await db.setAllocation(budget, 'transport', month(2026, 1), 20,
        PlanChangeScope.fromThisPeriodOn);
    await db.setGlobalAmount(
        budget, month(2026, 6), 120000, PlanChangeScope.thisPeriodOnly);

    final (stream, future) =
        db.getCategoryLimit('courses', 'transport', month(2026, 6));

    expect((await future)!.amount, 24000);
    expect((await stream.first)!.percent, 20);
    expect(await db.getCategoryLimit('courses', 'vetements', month(2026, 6)).$2,
        isNull);
  });

  group('totals of the allocations of the period', () {
    test('in amounts, of the main categories', () async {
      budget = await createBudget();
      await createCategory('carburant', parent: 'transport');
      await db.setAllocation(budget, 'transport', month(2026, 1), 20000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'carburant', month(2026, 1), 8000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'vetements', month(2026, 3), 10000,
          PlanChangeScope.thisPeriodOnly);

      Future<double?> total(DateTimeRange period) => db
          .watchTotalOfCategoryLimitsInBudgetWithCategories(
            allWallets: allWallets,
            budgetPk: 'courses',
            period: period,
            categoryPks: null,
            categoryPksExclude: null,
            isAbsoluteSpendingLimit: true,
          )
          .first;

      expect(await total(month(2026, 2)), 20000);
      expect(await total(month(2026, 3)), 30000);
    });

    test('in percentages, of the subcategories of a category', () async {
      budget = await createBudget(percent: true);
      await createCategory('carburant', parent: 'transport');
      await createCategory('peage', parent: 'transport');
      await db.setAllocation(budget, 'transport', month(2026, 1), 20,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'carburant', month(2026, 1), 50,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(
          budget, 'peage', month(2026, 4), 30, PlanChangeScope.thisPeriodOnly);

      Future<double?> total(DateTimeRange period) => db
          .watchTotalOfCategoryLimitsInBudgetWithSubCategories(
            allWallets: allWallets,
            mainCategoryPk: 'transport',
            budgetPk: 'courses',
            period: period,
            categoryPks: null,
            categoryPksExclude: null,
            isAbsoluteSpendingLimit: false,
          )
          .first;

      expect(await total(month(2026, 3)), 50);
      expect(await total(month(2026, 4)), 80);
    });
  });

  test('every listener of the allocations sees each change', () async {
    budget = await createBudget();
    final first = db.watchAllocations('courses', month(2026, 6));
    final firstSeen = first.map((a) => a['transport']?.amount).take(2).toList();
    await Future.delayed(const Duration(milliseconds: 50));
    // A later listener starts from the current plan.
    final second = db.watchAllocations('courses', month(2026, 6));
    expect((await second.first)['transport'], isNull);

    await db.setAllocation(budget, 'transport', month(2026, 6), 4000,
        PlanChangeScope.thisPeriodOnly);

    expect(await firstSeen, [null, 4000]);
    expect((await second.first)['transport']!.amount, 4000);
  });

  test('the allocation of a category read right after a change is fresh',
      () async {
    budget = await createBudget();
    // A screen keeps the period's allocations watched.
    final watched =
        db.watchAllocations('courses', month(2026, 6)).listen((_) {});
    await Future.delayed(const Duration(milliseconds: 50));

    await db.setAllocation(budget, 'transport', month(2026, 6), 4000,
        PlanChangeScope.thisPeriodOnly);
    final read =
        await db.getCategoryLimit('courses', 'transport', month(2026, 6)).$2;
    await watched.cancel();

    expect(read!.amount, 4000);
  });
}
