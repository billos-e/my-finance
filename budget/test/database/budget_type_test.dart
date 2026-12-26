import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// A budget's type, periodic or custom, is fixed at its creation (spec #2,
// #19): a round trip through custom used to rewrite the base amount.
void main() {
  late FinanceDatabase db;

  setUp(() => db = openInMemoryDatabase());
  tearDown(() => db.close());

  DateTimeRange month(int year, int month) => DateTimeRange(
      start: DateTime(year, month, 1), end: DateTime(year, month + 1, 0));

  Future<Budget> createBudget(BudgetReoccurence reoccurrence,
      {double amount = 100000, DateTime? endDate}) async {
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: const Value('courses'),
          name: 'Courses',
          amount: amount,
          startDate: DateTime(2026, 1, 1),
          endDate: endDate ?? DateTime(2026, 1, 1),
          periodLength: 1,
          reoccurrence: Value(reoccurrence),
          order: 0,
          isAbsoluteSpendingLimit: const Value(true),
        ));
    await db.into(db.categories).insert(CategoriesCompanion.insert(
        categoryPk: const Value('transport'), name: 'transport', order: 0));
    return db.getBudgetInstance('courses');
  }

  test(
      'a periodic budget with base 100 000 and December at 150 000 can\'t '
      'become custom: March still shows 100 000', () async {
    final budget = await createBudget(BudgetReoccurence.monthly);
    await db.setGlobalAmount(
        budget, month(2026, 12), 150000, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(budget, 'transport', month(2026, 1), 20000,
        PlanChangeScope.fromThisPeriodOn);

    // What the edit page would send, opened on December.
    await expectLater(
        db.saveEditedBudget(budget.copyWith(
          amount: 150000,
          name: 'Maison',
          reoccurrence: const Value(BudgetReoccurence.custom),
          startDate: DateTime(2026, 12, 1),
          endDate: DateTime(2026, 12, 31),
        )),
        throwsA(isA<BudgetTypeChangeRefused>()));

    final saved = await db.getBudgetInstance('courses');
    expect(saved.reoccurrence, BudgetReoccurence.monthly);
    expect(saved.name, 'Courses');
    expect(await db.getGlobalAmount(saved, month(2026, 3)), 100000);
    expect(await db.getGlobalAmount(saved, month(2026, 12)), 150000);
    expect((await db.getAllocation(saved, 'transport', month(2026, 3)))!.amount,
        20000);
  });

  test('a custom budget can\'t become periodic', () async {
    final budget = await createBudget(BudgetReoccurence.custom,
        amount: 50000, endDate: DateTime(2026, 1, 31));

    await expectLater(
        db.saveEditedBudget(budget.copyWith(
            amount: 80000,
            reoccurrence: const Value(BudgetReoccurence.monthly))),
        throwsA(isA<BudgetTypeChangeRefused>()));

    final saved = await db.getBudgetInstance('courses');
    expect(saved.reoccurrence, BudgetReoccurence.custom);
    expect(saved.amount, 50000);
  });

  test('a periodic budget still changes its cycle, keeping its base', () async {
    final budget = await createBudget(BudgetReoccurence.monthly);

    await db.saveEditedBudget(budget.copyWith(
        amount: 150000, reoccurrence: const Value(BudgetReoccurence.weekly)));

    final saved = await db.getBudgetInstance('courses');
    expect(saved.reoccurrence, BudgetReoccurence.weekly);
    expect(
        await db.getGlobalAmount(
            saved,
            DateTimeRange(
                start: DateTime(2026, 3, 5), end: DateTime(2026, 3, 11))),
        100000);
  });
}
