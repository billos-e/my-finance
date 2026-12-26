import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/planBalance.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// The reste à répartir, or the excédent d'allocations, of a période
// budgétaire: its montant global minus the sum of its allocations. The
// example comes from docs/cashew-budgetisation.md.
void main() {
  late FinanceDatabase db;
  late AllWallets allWallets;

  DateTimeRange month(int year, int month) => DateTimeRange(
      start: DateTime(year, month, 1), end: DateTime(year, month + 1, 0));

  Future<Budget> createBudget({
    double amount = 100000,
    BudgetReoccurence reoccurrence = BudgetReoccurence.monthly,
    bool percent = false,
    String walletFk = '0',
    List<String>? categoryFksExclude,
  }) async {
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: const Value('courses'),
          name: 'Courses',
          amount: amount,
          startDate: DateTime(2026, 1, 1),
          endDate: DateTime(2026, 1, 31),
          periodLength: 1,
          reoccurrence: Value(reoccurrence),
          order: 0,
          isAbsoluteSpendingLimit: Value(!percent),
          walletFk: Value(walletFk),
          categoryFksExclude: Value(categoryFksExclude),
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

  // A Cashew category limit: the base plan of the category.
  Future<void> addBaseLimit(String category, double amount,
          {String walletFk = '0'}) =>
      db.createOrUpdateCategoryLimit(
        insert: true,
        CategoryBudgetLimit(
          categoryLimitPk: '-1',
          categoryFk: category,
          budgetFk: 'courses',
          amount: amount,
          walletFk: walletFk,
        ),
      );

  Future<void> loadWallets() async {
    final wallets = await db.select(db.wallets).get();
    allWallets = AllWallets(
        list: wallets, indexedByPk: {for (final w in wallets) w.walletPk: w});
  }

  Future<PlanBalance> balance(DateTimeRange period) async => (await db
      .watchPlanBalance('courses', period, allWallets: allWallets)
      .first)!;

  setUp(() async {
    db = openInMemoryDatabase();
    appStateSettings = {};
    await db.into(db.wallets).insert(WalletsCompanion.insert(
        walletPk: const Value('0'), name: 'Compte', order: 0));
    await loadWallets();
    await createCategory('transport');
    await createCategory('nourriture');
    await createCategory('vetements');
  });
  tearDown(() => db.close());

  test('110 000 allocated for a montant global of 100 000: 10 000 excédent',
      () async {
    final budget = await createBudget();
    await db.setAllocation(budget, 'transport', month(2026, 1), 50000,
        PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(budget, 'nourriture', month(2026, 1), 60000,
        PlanChangeScope.fromThisPeriodOn);

    final march = await balance(month(2026, 3));

    expect(march.globalAmount, 100000);
    expect(march.allocated, 110000);
    expect(march.remaining, -10000);
    expect(march.isExcess, isTrue);
  });

  test('90 000 allocated for a montant global of 100 000: 10 000 à répartir',
      () async {
    final budget = await createBudget();
    await db.setAllocation(budget, 'transport', month(2026, 1), 30000,
        PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(budget, 'nourriture', month(2026, 1), 60000,
        PlanChangeScope.fromThisPeriodOn);

    final march = await balance(month(2026, 3));

    expect(march.remaining, 10000);
    expect(march.isExcess, isFalse);
  });

  test('each period compares its own montant global and allocations', () async {
    final budget = await createBudget();
    await db.setAllocation(budget, 'transport', month(2026, 1), 30000,
        PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(budget, 'vetements', month(2026, 6), 10000,
        PlanChangeScope.thisPeriodOnly);
    await db.setGlobalAmount(
        budget, month(2026, 6), 120000, PlanChangeScope.thisPeriodOnly);

    expect((await balance(month(2026, 5))).remaining, 70000);
    expect((await balance(month(2026, 6))).remaining, 80000);
    expect((await balance(month(2026, 7))).remaining, 70000);
  });

  test('a subcategory\'s allocation lives inside its parent\'s', () async {
    final budget = await createBudget();
    await createCategory('carburant', parent: 'transport');
    await db.setAllocation(budget, 'transport', month(2026, 1), 30000,
        PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(budget, 'carburant', month(2026, 1), 20000,
        PlanChangeScope.fromThisPeriodOn);

    final january = await balance(month(2026, 1));

    expect(january.allocated, 30000);
    expect(january.remaining, 70000);
  });

  test('categories without allocation count for nothing, a zero for zero',
      () async {
    final budget = await createBudget();
    await db.setAllocation(budget, 'transport', month(2026, 1), 30000,
        PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(budget, 'nourriture', month(2026, 1), 20000,
        PlanChangeScope.fromThisPeriodOn);
    await db.stopAllocation(budget, 'nourriture', month(2026, 4));
    await db.setAllocation(
        budget, 'transport', month(2026, 5), 0, PlanChangeScope.thisPeriodOnly);

    expect((await balance(month(2026, 4))).allocated, 30000);
    expect((await balance(month(2026, 5))).allocated, 0);
    expect((await balance(month(2026, 5))).remaining, 100000);
  });

  test('without any allocation, the whole montant global is à répartir',
      () async {
    await createBudget();

    expect((await balance(month(2026, 2))).remaining, 100000);
  });

  test('in percent mode, the resolved amounts of the period are compared',
      () async {
    final budget = await createBudget(percent: true);
    await createCategory('carburant', parent: 'transport');
    await db.setAllocation(budget, 'transport', month(2026, 1), 20,
        PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(budget, 'nourriture', month(2026, 1), 50,
        PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(budget, 'carburant', month(2026, 1), 50,
        PlanChangeScope.fromThisPeriodOn);
    await db.setGlobalAmount(
        budget, month(2026, 6), 120000, PlanChangeScope.thisPeriodOnly);

    final may = await balance(month(2026, 5));
    final june = await balance(month(2026, 6));

    expect(may.allocated, closeTo(70000, 1e-6));
    expect(may.remaining, closeTo(30000, 1e-6));
    expect(june.allocated, closeTo(84000, 1e-6));
    expect(june.remaining, closeTo(36000, 1e-6));
  });

  test('percentages summing to 100 leave nothing à répartir, no excédent',
      () async {
    final budget = await createBudget(amount: 99999.99, percent: true);
    await db.setAllocation(budget, 'transport', month(2026, 1), 70.1,
        PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(budget, 'nourriture', month(2026, 1), 29.9,
        PlanChangeScope.fromThisPeriodOn);

    final january = await balance(month(2026, 1));

    expect(january.remaining, closeTo(0, 1e-6));
    expect(january.isExcess, isFalse);
  });

  group('a category without allocation counts its subcategories\' instead', () {
    setUp(() => createCategory('restaurants', parent: 'nourriture'));

    test('Food none, Restaurants 20 000: 80 000 à répartir', () async {
      final budget = await createBudget();
      await db.setAllocation(budget, 'restaurants', month(2026, 1), 20000,
          PlanChangeScope.fromThisPeriodOn);

      expect((await balance(month(2026, 1))).remaining, 80000);
    });

    test('Food 30 000 with Restaurants 20 000: 70 000 à répartir', () async {
      final budget = await createBudget();
      await db.setAllocation(budget, 'nourriture', month(2026, 1), 30000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'restaurants', month(2026, 1), 20000,
          PlanChangeScope.fromThisPeriodOn);

      expect((await balance(month(2026, 1))).remaining, 70000);
    });

    test('Food left out of the budget: Restaurants counts for nothing',
        () async {
      // Its transactions carry Food in categoryFk: the réalisé drops them.
      final budget = await createBudget(categoryFksExclude: ['nourriture']);
      await db.setAllocation(budget, 'restaurants', month(2026, 1), 20000,
          PlanChangeScope.fromThisPeriodOn);

      expect((await balance(month(2026, 1))).allocated, 0);
    });

    test('once Food stops, Restaurants counts', () async {
      final budget = await createBudget();
      await db.setAllocation(budget, 'nourriture', month(2026, 1), 30000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'restaurants', month(2026, 1), 20000,
          PlanChangeScope.fromThisPeriodOn);
      await db.stopAllocation(budget, 'nourriture', month(2026, 4));

      expect((await balance(month(2026, 3))).allocated, 30000);
      expect((await balance(month(2026, 4))).allocated, 20000);
    });
  });

  test('Cashew\'s base limits are allocations of every period', () async {
    await createBudget();
    await addBaseLimit('transport', 25000);

    expect((await balance(month(2026, 9))).remaining, 75000);
  });

  test('categories left out of the budget count for nothing', () async {
    final budget = await createBudget(categoryFksExclude: ['vetements']);
    await db.setAllocation(budget, 'transport', month(2026, 1), 30000,
        PlanChangeScope.fromThisPeriodOn);
    await addBaseLimit('vetements', 50000);

    expect((await balance(month(2026, 1))).allocated, 30000);
  });

  test('a base limit in another currency is converted to the budget\'s',
      () async {
    await db.into(db.wallets).insert(WalletsCompanion.insert(
        walletPk: const Value('eur'),
        name: 'Euros',
        order: 1,
        currency: const Value('eur')));
    await (db.update(db.wallets)..where((w) => w.walletPk.equals('0')))
        .write(const WalletsCompanion(currency: Value('xof')));
    await loadWallets();
    appStateSettings = {
      'selectedWalletPk': '0',
      'cachedCurrencyExchange': {'usd': 1, 'eur': 1, 'xof': 655},
    };
    await createBudget(walletFk: '0');
    await addBaseLimit('transport', 100, walletFk: 'eur');

    final january = await balance(month(2026, 1));

    expect(january.allocated, closeTo(65500, 1e-6));
    expect(january.walletFk, '0');
  });

  test('a custom budget compares its single amount and limits', () async {
    await createBudget(reoccurrence: BudgetReoccurence.custom);
    await addBaseLimit('transport', 40000);

    expect((await balance(month(2026, 1))).remaining, 60000);
  });

  test('the balance follows each change of the plan', () async {
    final budget = await createBudget();
    final seen = db
        .watchPlanBalance('courses', month(2026, 6), allWallets: allWallets)
        .map((b) => b!.remaining)
        .take(3)
        .toList();
    await Future.delayed(const Duration(milliseconds: 50));

    await db.setAllocation(budget, 'transport', month(2026, 6), 40000,
        PlanChangeScope.thisPeriodOnly);
    await Future.delayed(const Duration(milliseconds: 50));
    await db.setGlobalAmount(
        budget, month(2026, 6), 30000, PlanChangeScope.thisPeriodOnly);

    expect(await seen, [100000, 60000, -10000]);
  });

  test('a budget that does not exist has no balance', () async {
    expect(
        await db
            .watchPlanBalance('absent', month(2026, 1), allWallets: allWallets)
            .first,
        isNull);
  });
}
