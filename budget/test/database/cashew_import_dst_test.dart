import 'package:budget/database/budgetPlanImport.dart';
import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// The initialisation of a Cashew import walks periods across daylight saving
// changes, where a day lasts 23 or 25 hours. Only meaningful in a time zone
// with daylight saving: CI runs this file with TZ=Europe/Paris. The dates
// cross the 2025-2026 changes of both Europe/Paris and America/Toronto.
void main() {
  final hasDaylightSaving = DateTime(2025, 1, 1).timeZoneOffset !=
      DateTime(2025, 7, 1).timeZoneOffset;
  final skip = hasDaylightSaving
      ? null
      : 'Run with a daylight saving time zone, e.g. TZ=Europe/Paris';

  late FinanceDatabase db;

  setUp(() async {
    db = openInMemoryDatabase();
    await db.into(db.wallets).insert(WalletsCompanion.insert(
        walletPk: const Value('0'), name: 'Compte', order: 0));
    await db.into(db.categories).insert(CategoriesCompanion.insert(
        categoryPk: const Value('nourriture'), name: 'Nourriture', order: 0));
    await db.markCashewImportPending();
  });
  tearDown(() => db.close());

  Future<Budget> createBudget(
      BudgetReoccurence reoccurrence, DateTime start) async {
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: const Value('courses'),
          name: 'Courses',
          amount: 100000,
          startDate: start,
          endDate: start,
          periodLength: 1,
          reoccurrence: Value(reoccurrence),
          order: 0,
          isAbsoluteSpendingLimit: const Value(true),
        ));
    return db.getBudgetInstance('courses');
  }

  // 1 000 spent at noon on each day from [first] to [last].
  Future<void> spendDaily(DateTime first, DateTime last) async {
    for (var day = first;
        !day.isAfter(last);
        day = DateTime(day.year, day.month, day.day + 1)) {
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            name: 'Dépense',
            amount: -1000,
            note: '',
            categoryFk: 'nourriture',
            walletFk: const Value('0'),
            dateCreated: Value(DateTime(day.year, day.month, day.day, 12)),
            income: const Value(false),
            paid: const Value(true),
          ));
    }
  }

  DateTimeRange day(int year, int month, int d) => DateTimeRange(
      start: DateTime(year, month, d), end: DateTime(year, month, d));

  test('a daily budget is planned on every day across the autumn change',
      () async {
    final budget =
        await createBudget(BudgetReoccurence.daily, DateTime(2025, 10, 20));
    await spendDaily(DateTime(2025, 10, 20), DateTime(2025, 11, 9));

    await db.initializePlanFromCashewImport(startDate: DateTime(2025, 11, 10));

    for (var d = DateTime(2025, 10, 20);
        d.isBefore(DateTime(2025, 11, 10));
        d = DateTime(d.year, d.month, d.day + 1)) {
      expect(
          await db.getGlobalAmount(budget, day(d.year, d.month, d.day)), 1000,
          reason: '$d');
    }
    expect(await db.getGlobalAmount(budget, day(2025, 11, 10)), 100000);
  }, skip: skip);

  test('a daily budget is planned on every day across the spring change',
      () async {
    final budget =
        await createBudget(BudgetReoccurence.daily, DateTime(2026, 3, 1));
    await spendDaily(DateTime(2026, 3, 1), DateTime(2026, 4, 4));

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 4, 5));

    for (var d = DateTime(2026, 3, 1);
        d.isBefore(DateTime(2026, 4, 5));
        d = DateTime(d.year, d.month, d.day + 1)) {
      expect(
          await db.getGlobalAmount(budget, day(d.year, d.month, d.day)), 1000,
          reason: '$d');
    }
  }, skip: skip);

  test('a weekly budget is planned on every week across both changes',
      () async {
    // Mondays.
    final budget =
        await createBudget(BudgetReoccurence.weekly, DateTime(2025, 10, 6));
    await spendDaily(DateTime(2025, 10, 6), DateTime(2026, 4, 5));

    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 4, 6));

    for (var monday = DateTime(2025, 10, 6);
        monday.isBefore(DateTime(2026, 4, 6));
        monday = DateTime(monday.year, monday.month, monday.day + 7)) {
      final week = DateTimeRange(
          start: monday,
          end: DateTime(monday.year, monday.month, monday.day + 6));
      expect(await db.getGlobalAmount(budget, week), 7000, reason: '$monday');
    }
  }, skip: skip);

  test('a monthly budget is planned on every month across several years',
      () async {
    final budget =
        await createBudget(BudgetReoccurence.monthly, DateTime(2021, 1, 1));
    await spendDaily(DateTime(2021, 1, 1), DateTime(2022, 12, 31));

    await db.initializePlanFromCashewImport(startDate: DateTime(2023, 1, 1));

    for (var m = DateTime(2021, 1, 1);
        m.isBefore(DateTime(2023, 1, 1));
        m = DateTime(m.year, m.month + 1, 1)) {
      final month =
          DateTimeRange(start: m, end: DateTime(m.year, m.month + 1, 0));
      expect(await db.getGlobalAmount(budget, month), 1000.0 * (month.end.day),
          reason: '$m');
    }
  }, skip: skip);
}
