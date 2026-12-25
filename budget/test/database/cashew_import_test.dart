import 'package:budget/database/budgetPlanImport.dart';
import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPeriod.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/spendingSummaryHelper.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// The initialisation of the plan after a Cashew backup is restored: each
// period before the chosen one gets its réalisé as prévu, once. The example
// comes from docs/cashew-budgetisation.md, "Sauvegardes et reprise depuis
// Cashew".
void main() {
  late FinanceDatabase db;

  DateTimeRange month(int year, int month) => DateTimeRange(
      start: DateTime(year, month, 1), end: DateTime(year, month + 1, 0));

  Future<Budget> createBudget({
    String pk = 'courses',
    double amount = 100000,
    BudgetReoccurence reoccurrence = BudgetReoccurence.monthly,
    int periodLength = 1,
    DateTime? startDate,
    bool percent = false,
    String? sharedKey,
    bool addedTransactionsOnly = false,
    bool archived = false,
    bool income = false,
    List<String>? categoryFksExclude,
    List<String>? walletFks,
    List<BudgetTransactionFilters>? budgetTransactionFilters,
    String walletFk = '0',
  }) async {
    final start = startDate ?? DateTime(2026, 1, 1);
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: Value(pk),
          name: pk,
          amount: amount,
          startDate: start,
          endDate: reoccurrence == BudgetReoccurence.custom
              ? DateTime(2026, 12, 31)
              : start,
          periodLength: periodLength,
          reoccurrence: Value(reoccurrence),
          order: 0,
          isAbsoluteSpendingLimit: Value(!percent),
          sharedKey: Value(sharedKey),
          addedTransactionsOnly: Value(addedTransactionsOnly),
          archived: Value(archived),
          income: Value(income),
          categoryFksExclude: Value(categoryFksExclude),
          walletFks: Value(walletFks),
          budgetTransactionFilters: Value(budgetTransactionFilters),
          walletFk: Value(walletFk),
        ));
    return db.getBudgetInstance(pk);
  }

  Future<void> createCategory(String pk, {String? parent}) =>
      db.into(db.categories).insert(CategoriesCompanion.insert(
            categoryPk: Value(pk),
            name: 'Catégorie $pk',
            order: 0,
            mainCategoryPk: Value(parent),
          ));

  // A Cashew category limit: the base allocation of the category.
  Future<void> addBaseLimit(String budgetPk, String category, double amount) =>
      db.createOrUpdateCategoryLimit(
        insert: true,
        CategoryBudgetLimit(
          categoryLimitPk: '-1',
          categoryFk: category,
          budgetFk: budgetPk,
          amount: amount,
          walletFk: '0',
        ),
      );

  Future<void> spend(String category, double amount, DateTime date,
          {String? subcategory,
          String wallet = '0',
          String? addedToBudget,
          bool income = false}) =>
      db.into(db.transactions).insert(TransactionsCompanion.insert(
            name: 'Dépense $category',
            amount: income ? amount : -amount,
            note: '',
            categoryFk: category,
            subCategoryFk: Value(subcategory),
            walletFk: Value(wallet),
            dateCreated: Value(date),
            income: Value(income),
            paid: const Value(true),
            sharedReferenceBudgetPk: Value(addedToBudget),
          ));

  Future<AllWallets> allWallets() async {
    final wallets = await db.select(db.wallets).get();
    return AllWallets(
        list: wallets, indexedByPk: {for (final w in wallets) w.walletPk: w});
  }

  // The réalisé of a period as the budget page computes it.
  Future<double> realised(Budget budget, DateTimeRange period) async {
    final rows = await db
        .watchTotalSpentInEachCategoryInTimeRangeFromCategories(
          allWallets: await allWallets(),
          start: period.start,
          end: period.end,
          categoryFks: budget.categoryFks,
          categoryFksExclude: budget.categoryFksExclude,
          budgetTransactionFilters: budget.budgetTransactionFilters,
          memberTransactionFilters: budget.memberTransactionFilters,
          budget: budget,
          countUnassignedTransactions: true,
          includeAllSubCategories: true,
        )
        .first;
    return watchTotalSpentInTimeRangeHelper(
            dataInput: rows, showAllSubcategories: false, multiplyTotalBy: -1)
        .totalSpent;
  }

  Future<double?> allocation(
          Budget budget, String category, DateTimeRange period) async =>
      (await db.getAllocation(budget, category, period))?.amount;

  Future<bool> hasPlanEntries(Budget budget) async =>
      (await db.watchBudgetPlans().first).locksSettingsOf(budget);

  setUp(() async {
    db = openInMemoryDatabase();
    appStateSettings = {};
    await db.into(db.wallets).insert(WalletsCompanion.insert(
        walletPk: const Value('0'), name: 'Compte', order: 0));
    await createCategory('nourriture');
    await createCategory('fruits', parent: 'nourriture');
    await createCategory('transport');
    await createCategory('loisirs');
    await db.markCashewImportPending();
  });
  tearDown(() {
    appStateSettings = {};
    return db.close();
  });

  test(
      'May imported with 80 000 spent plans 80 000; 5 000 more is a 5 000 '
      'overrun', () async {
    final budget = await createBudget();
    await spend('nourriture', 50000, DateTime(2026, 5, 3, 12));
    await spend('loisirs', 30000, DateTime(2026, 5, 20, 12));

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 6, 15));
    await spend('nourriture', 5000, DateTime(2026, 5, 25, 12));

    final may = month(2026, 5);
    final planned = await db.getGlobalAmount(budget, may);
    expect(planned, 80000);
    expect(await realised(budget, may), 85000);
    expect(await realised(budget, may) - planned, 5000);
    // The current Cashew amount applies from the chosen period on.
    expect(await db.getGlobalAmount(budget, month(2026, 6)), 100000);
    expect(await db.getGlobalAmount(budget, month(2026, 9)), 100000);
  });

  test('periods go back to the budget\'s start date, zeros included', () async {
    final budget = await createBudget();
    await spend('nourriture', 20000, DateTime(2026, 3, 10, 12));

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 6, 1));

    // Before the budget's start: the Cashew amount, untouched.
    expect(await db.getGlobalAmount(budget, month(2025, 12)), 100000);
    expect(await db.getGlobalAmount(budget, month(2026, 1)), 0);
    expect(await db.getGlobalAmount(budget, month(2026, 2)), 0);
    expect(await db.getGlobalAmount(budget, month(2026, 3)), 20000);
    expect(await db.getGlobalAmount(budget, month(2026, 5)), 0);
    expect(await db.getGlobalAmount(budget, month(2026, 6)), 100000);
  });

  test(
      'a budget starting in March with 20 000 counted in January plans '
      'January at 20 000', () async {
    final budget = await createBudget(startDate: DateTime(2026, 3, 1));
    await spend('nourriture', 20000, DateTime(2026, 1, 10, 12));
    await spend('nourriture', 7000, DateTime(2026, 4, 10, 12));

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

    final january = month(2026, 1);
    expect(await db.getGlobalAmount(budget, january), 20000);
    expect(await realised(budget, january), 20000);
    expect(await db.getGlobalAmount(budget, month(2026, 2)), 0);
    expect(await db.getGlobalAmount(budget, month(2026, 3)), 0);
    expect(await db.getGlobalAmount(budget, month(2026, 4)), 7000);
    expect(await db.getGlobalAmount(budget, month(2025, 12)), 100000);
  });

  test('a budget without counted transaction gets zeros from its start date',
      () async {
    final budget = await createBudget(startDate: DateTime(2026, 2, 1));
    await addBaseLimit('courses', 'nourriture', 30000);

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

    expect(await db.getGlobalAmount(budget, month(2026, 1)), 100000);
    for (final m in [2, 3, 4]) {
      expect(await db.getGlobalAmount(budget, month(2026, m)), 0);
      expect(await allocation(budget, 'nourriture', month(2026, m)), 0);
    }
    expect(await db.getGlobalAmount(budget, month(2026, 5)), 100000);
  });

  test(
      'each category with a base allocation gets its réalisé, zero '
      'included; the others get none', () async {
    final budget = await createBudget();
    await addBaseLimit('courses', 'nourriture', 30000);
    await addBaseLimit('courses', 'fruits', 8000);
    await addBaseLimit('courses', 'transport', 20000);
    await spend('nourriture', 12000, DateTime(2026, 4, 2, 12));
    await spend('nourriture', 6000, DateTime(2026, 4, 3, 12),
        subcategory: 'fruits');
    await spend('loisirs', 9000, DateTime(2026, 4, 4, 12));

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

    final april = month(2026, 4);
    expect(await allocation(budget, 'nourriture', april), 18000);
    expect(await allocation(budget, 'fruits', april), 6000);
    expect(await allocation(budget, 'transport', april), 0);
    expect(await allocation(budget, 'loisirs', april), isNull);
    expect(await db.getGlobalAmount(budget, april), 27000);
    // From the chosen period on, Cashew's limits.
    expect(await allocation(budget, 'transport', month(2026, 5)), 20000);
  });

  group('runs once', () {
    test('a transaction added afterwards never changes the prévu', () async {
      final budget = await createBudget();
      await addBaseLimit('courses', 'nourriture', 30000);
      await spend('nourriture', 10000, DateTime(2026, 4, 2, 12));

      expect(
          await db.initializePlanFromCashewImport(
              startDate: DateTime(2026, 5, 1)),
          isTrue);
      expect(await db.isCashewImportPending(), isFalse);
      await spend('nourriture', 4000, DateTime(2026, 4, 9, 12));
      expect(
          await db.initializePlanFromCashewImport(
              startDate: DateTime(2026, 5, 1)),
          isFalse);

      expect(await db.getGlobalAmount(budget, month(2026, 4)), 10000);
      expect(await allocation(budget, 'nourriture', month(2026, 4)), 10000);
    });

    test('nothing happens without a restored Cashew backup', () async {
      final fresh = openInMemoryDatabase();
      addTearDown(fresh.close);
      final previous = db;
      db = fresh;
      try {
        await db.into(db.wallets).insert(WalletsCompanion.insert(
            walletPk: const Value('0'), name: 'Compte', order: 0));
        await createCategory('nourriture');
        final budget = await createBudget();
        await spend('nourriture', 10000, DateTime(2026, 4, 2, 12));

        expect(await db.isCashewImportPending(), isFalse);
        expect(
            await db.initializePlanFromCashewImport(
                startDate: DateTime(2026, 5, 1)),
            isFalse);
        expect(await hasPlanEntries(budget), isFalse);
      } finally {
        db = previous;
      }
    });
  });

  test(
      'giving up the initialisation clears the pending import and writes '
      'nothing', () async {
    final budget = await createBudget();
    await addBaseLimit('courses', 'nourriture', 30000);
    await spend('nourriture', 10000, DateTime(2026, 4, 2, 12));

    await db.abandonCashewImport();

    expect(await db.isCashewImportPending(), isFalse);
    expect(await hasPlanEntries(budget), isFalse);
    // Past periods keep the Cashew amounts as prévu.
    expect(await db.getGlobalAmount(budget, month(2026, 4)), 100000);
    expect(await allocation(budget, 'nourriture', month(2026, 4)), 30000);
    // And the initialisation never runs afterwards.
    expect(
        await db.initializePlanFromCashewImport(
            startDate: DateTime(2026, 5, 1)),
        isFalse);
    expect(await hasPlanEntries(budget), isFalse);
  });

  test(
      'a balance correction before the start adds no period when the '
      'budget leaves corrections out, as Cashew does by default', () async {
    await createCategory('0');
    final budget = await createBudget(
        startDate: DateTime(2026, 3, 1),
        budgetTransactionFilters: [
          BudgetTransactionFilters.defaultBudgetTransactionFilters
        ]);
    await spend('0', 50000, DateTime(2025, 6, 1, 12));
    await spend('nourriture', 7000, DateTime(2026, 4, 10, 12));

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

    expect(await db.getGlobalAmount(budget, month(2025, 6)), 100000);
    expect(await db.getGlobalAmount(budget, month(2026, 2)), 100000);
    expect(await db.getGlobalAmount(budget, month(2026, 3)), 0);
    expect(await db.getGlobalAmount(budget, month(2026, 4)), 7000);
  });

  test(
      'the default start date is today: the current period keeps Cashew\'s '
      'amount', () async {
    final now = DateTime.now();
    final budget = await createBudget(startDate: DateTime(now.year - 1, 1, 1));
    final current = month(now.year, now.month);
    final previous = month(now.year, now.month - 1);
    await spend('nourriture', 15000, previous.start.add(Duration(hours: 12)));
    await spend('nourriture', 2000, current.start.add(Duration(hours: 12)));

    await db.initializePlanFromCashewImport();

    expect(await db.getGlobalAmount(budget, previous), 15000);
    expect(await db.getGlobalAmount(budget, current), 100000);
  });

  test('a future start date counts as today', () async {
    final budget = await createBudget();
    await spend('nourriture', 15000, DateTime(2026, 4, 10, 12));
    await spend('nourriture', 2000, DateTime(2026, 5, 3, 12));

    await db.initializePlanFromCashewImport(
        startDate: DateTime(2026, 9, 1), now: DateTime(2026, 5, 10, 9));

    expect(await db.getGlobalAmount(budget, month(2026, 4)), 15000);
    expect(await db.getGlobalAmount(budget, month(2026, 5)), 100000);
    expect(await db.getGlobalAmount(budget, month(2026, 7)), 100000);
  });

  group('percent mode', () {
    test(
        'allocations are the réalisé as a percent of the montant global, '
        'or of the parent for a subcategory', () async {
      final budget = await createBudget(percent: true);
      await addBaseLimit('courses', 'nourriture', 30);
      await addBaseLimit('courses', 'fruits', 50);
      await addBaseLimit('courses', 'transport', 20);
      await spend('nourriture', 30000, DateTime(2026, 4, 2, 12));
      await spend('nourriture', 10000, DateTime(2026, 4, 3, 12),
          subcategory: 'fruits');
      await spend('loisirs', 40000, DateTime(2026, 4, 4, 12));

      await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

      final april = month(2026, 4);
      expect(await db.getGlobalAmount(budget, april), 80000);
      final nourriture = await db.getAllocation(budget, 'nourriture', april);
      final fruits = await db.getAllocation(budget, 'fruits', april);
      final transport = await db.getAllocation(budget, 'transport', april);
      expect((nourriture!.percent, nourriture.amount), (50, 40000));
      expect((fruits!.percent, fruits.amount), (25, 10000));
      expect((transport!.percent, transport.amount), (0, 0));
      // From the chosen period on, Cashew's percentages.
      expect(
          (await db.getAllocation(budget, 'nourriture', month(2026, 5)))!
              .percent,
          30);
    });

    test('a subcategory whose parent has no allocation still has none',
        () async {
      final budget = await createBudget(percent: true);
      await addBaseLimit('courses', 'fruits', 50);
      await spend('nourriture', 10000, DateTime(2026, 4, 3, 12),
          subcategory: 'fruits');

      await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

      expect(await db.getAllocation(budget, 'fruits', month(2026, 4)), isNull);
    });

    test('a period without réalisé plans 0 %, never NaN', () async {
      final budget = await createBudget(percent: true);
      await addBaseLimit('courses', 'nourriture', 30);
      await addBaseLimit('courses', 'fruits', 50);
      await spend('nourriture', 10000, DateTime(2026, 3, 2, 12));

      await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

      final april = month(2026, 4);
      expect(await db.getGlobalAmount(budget, april), 0);
      expect((await db.getAllocation(budget, 'nourriture', april))!.percent, 0);
      expect((await db.getAllocation(budget, 'fruits', april))!.percent, 0);
    });
  });

  test('a non-calendar cycle seeds its own periods', () async {
    // Months running from the 15th.
    final budget = await createBudget(startDate: DateTime(2026, 1, 15));
    await spend('nourriture', 7000, DateTime(2026, 2, 20, 12));
    await spend('nourriture', 3000, DateTime(2026, 3, 10, 12));
    await spend('nourriture', 4000, DateTime(2026, 3, 20, 12));

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 4, 20));

    DateTimeRange cycle(int month) => DateTimeRange(
        start: DateTime(2026, month, 15), end: DateTime(2026, month + 1, 14));
    expect(await db.getGlobalAmount(budget, cycle(1)), 0);
    expect(await db.getGlobalAmount(budget, cycle(2)), 10000);
    expect(await db.getGlobalAmount(budget, cycle(3)), 4000);
    expect(await db.getGlobalAmount(budget, cycle(4)), 100000);
  });

  for (final (reoccurrence, length, start) in [
    (BudgetReoccurence.monthly, 1, DateTime(2025, 1, 31)),
    (BudgetReoccurence.monthly, 2, DateTime(2025, 3, 30)),
    (BudgetReoccurence.weekly, 2, DateTime(2025, 2, 5)),
    (BudgetReoccurence.daily, 3, DateTime(2025, 2, 1)),
    (BudgetReoccurence.yearly, 1, DateTime(2024, 2, 29)),
  ]) {
    test(
        'every period of a $length-${reoccurrence.name} cycle from $start '
        'plans its réalisé', () async {
      final budget = await createBudget(
          reoccurrence: reoccurrence, periodLength: length, startDate: start);
      // Every day, from before the budget's start.
      for (var d = DateTime(2024, 11, 1);
          d.isBefore(DateTime(2025, 9, 1));
          d = DateTime(d.year, d.month, d.day + 1)) {
        await spend('nourriture', d.day.toDouble(),
            DateTime(d.year, d.month, d.day, 12));
      }

      await db.initializePlanFromCashewImport(startDate: DateTime(2025, 9, 1));

      BudgetPeriodRange periodOf(DateTime d) => budgetPeriodContaining(
            cycle: BudgetCycle.values.byName(reoccurrence.name),
            periodLength: length,
            startDate: start,
            endDate: start,
            date: DateTime(d.year, d.month, d.day, 12),
          );
      final starting = periodOf(DateTime(2025, 9, 1));
      for (var d = DateTime(2025, 1, 1);
          d.isBefore(starting.start);
          d = DateTime(d.year, d.month, d.day + 1)) {
        final p = periodOf(d);
        final period = DateTimeRange(start: p.start, end: p.end);
        expect(await db.getGlobalAmount(budget, period),
            await realised(budget, period),
            reason: '$period');
      }
    });
  }

  test('custom and shared budgets keep their single amount', () async {
    final custom = await createBudget(
        pk: 'custom', reoccurrence: BudgetReoccurence.custom);
    final shared = await createBudget(pk: 'shared', sharedKey: 'key');
    await addBaseLimit('custom', 'nourriture', 30000);
    await addBaseLimit('shared', 'nourriture', 30000);
    await spend('nourriture', 10000, DateTime(2026, 4, 2, 12),
        addedToBudget: 'shared');

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

    expect(await hasPlanEntries(custom), isFalse);
    expect(await hasPlanEntries(shared), isFalse);
    expect(await db.getGlobalAmount(shared, month(2026, 4)), 100000);
    expect(await allocation(shared, 'nourriture', month(2026, 4)), 30000);
    expect(await db.isCashewImportPending(), isFalse);
  });

  test('an archived budget is initialised like the others', () async {
    final budget = await createBudget(archived: true);
    await spend('nourriture', 10000, DateTime(2026, 4, 2, 12));

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

    expect(await db.getGlobalAmount(budget, month(2026, 4)), 10000);
  });

  group('the réalisé follows the budget\'s own counting', () {
    test('excluded categories do not count', () async {
      final budget = await createBudget(categoryFksExclude: ['loisirs']);
      await spend('nourriture', 10000, DateTime(2026, 4, 2, 12));
      await spend('loisirs', 9000, DateTime(2026, 4, 3, 12));

      await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

      expect(await db.getGlobalAmount(budget, month(2026, 4)), 10000);
    });

    test('only the budget\'s wallets count', () async {
      await db.into(db.wallets).insert(WalletsCompanion.insert(
          walletPk: const Value('1'), name: 'Épargne', order: 1));
      final budget = await createBudget(walletFks: ['0']);
      await spend('nourriture', 10000, DateTime(2026, 4, 2, 12));
      await spend('nourriture', 9000, DateTime(2026, 4, 3, 12), wallet: '1');

      await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

      expect(await db.getGlobalAmount(budget, month(2026, 4)), 10000);
    });

    test('an "added only" budget counts its added transactions only', () async {
      final budget = await createBudget(addedTransactionsOnly: true);
      await spend('nourriture', 10000, DateTime(2026, 4, 2, 12),
          addedToBudget: 'courses');
      await spend('nourriture', 9000, DateTime(2026, 4, 3, 12));

      await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

      expect(await db.getGlobalAmount(budget, month(2026, 4)), 10000);
    });

    test('a savings budget counts income', () async {
      final budget = await createBudget(income: true);
      await spend('nourriture', 10000, DateTime(2026, 4, 2, 12), income: true);

      await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

      expect(await db.getGlobalAmount(budget, month(2026, 4)), 10000);
    });

    test('amounts are planned in the budget\'s currency', () async {
      await db.into(db.wallets).insert(WalletsCompanion.insert(
          walletPk: const Value('eur'),
          name: 'Euros',
          order: 1,
          currency: const Value('eur')));
      await (db.update(db.wallets)..where((w) => w.walletPk.equals('0')))
          .write(const WalletsCompanion(currency: Value('xof')));
      // The primary currency is the selected wallet's: francs.
      appStateSettings = {
        'selectedWalletPk': '0',
        'cachedCurrencyExchange': {'usd': 1, 'eur': 1, 'xof': 655},
      };
      final budget = await createBudget(walletFk: 'eur');
      await addBaseLimit('courses', 'nourriture', 100);
      await spend('nourriture', 65500, DateTime(2026, 4, 2, 12));

      await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

      final april = month(2026, 4);
      expect(await db.getGlobalAmount(budget, april), closeTo(100, 1e-9));
      expect(await allocation(budget, 'nourriture', april), closeTo(100, 1e-9));
    });
  });

  test('labels and links between accounts, categories and transactions stay',
      () async {
    await createBudget();
    await addBaseLimit('courses', 'nourriture', 30000);
    await spend('nourriture', 6000, DateTime(2026, 4, 3, 12),
        subcategory: 'fruits');
    await spend('loisirs', 9000, DateTime(2026, 4, 4, 12));
    Future<List<Object>> snapshot() async => [
          for (final w in await db.select(db.wallets).get())
            (w.walletPk, w.name),
          for (final c in await db.select(db.categories).get())
            (c.categoryPk, c.name, c.mainCategoryPk),
          for (final t in await db.select(db.transactions).get())
            (
              t.transactionPk,
              t.name,
              t.amount,
              t.categoryFk,
              t.subCategoryFk,
              t.walletFk,
              t.dateCreated,
            ),
          for (final l in await db.getAllCategorySpendingLimits())
            (l.categoryFk, l.budgetFk, l.amount),
        ];
    final before = await snapshot();

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));

    expect(await snapshot(), before);
  });
}
