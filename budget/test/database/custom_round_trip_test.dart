import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// A recurring budget turned custom, then recurring again (#19). Each save
// passes what the edit page sends: the amount shown in its field, which is
// the montant global of the viewed period for a recurring budget and the
// single amount for a custom one, and no change when it is left untouched.
//
// Skipped until the owner decides what a custom budget's single amount is
// while custom (Budgets.amount is also the recurring base): see #19.
const _awaitingOwnerDecision = 'Awaiting the owner\'s decision on #19';

void main() {
  late FinanceDatabase db;

  setUp(() => db = openInMemoryDatabase());
  tearDown(() => db.close());

  DateTimeRange month(int year, int month) => DateTimeRange(
      start: DateTime(year, month, 1), end: DateTime(year, month + 1, 0));

  Future<Budget> createMonthlyBudget({bool percent = false}) async {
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
    await db.into(db.categories).insert(CategoriesCompanion.insert(
        categoryPk: const Value('transport'), name: 'transport', order: 0));
    await db.createOrUpdateCategoryLimit(
      insert: true,
      CategoryBudgetLimit(
        categoryLimitPk: '-1',
        categoryFk: 'transport',
        budgetFk: 'courses',
        amount: percent ? 20 : 20000,
        walletFk: '0',
      ),
    );
    return db.getBudgetInstance('courses');
  }

  // Opened on December, switched to custom, saved; reopened, switched back
  // to monthly, saved. No amount is typed.
  Future<Budget> roundTripFromDecember(Budget budget) async {
    final december = await db.getGlobalAmount(budget, month(2026, 12));
    await db.saveEditedBudget(budget.copyWith(
      amount: december,
      reoccurrence: const Value(BudgetReoccurence.custom),
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2026, 12, 31),
    ));
    final custom = await db.getBudgetInstance('courses');
    await db.saveEditedBudget(custom.copyWith(
      reoccurrence: const Value(BudgetReoccurence.monthly),
      startDate: DateTime(2026, 1, 1),
    ));
    return db.getBudgetInstance('courses');
  }

  test(
      'base 100 000, December at 150 000 for this period only: after a round '
      'trip through custom, March shows 100 000', () async {
    final budget = await createMonthlyBudget();
    await db.setGlobalAmount(
        budget, month(2026, 12), 150000, PlanChangeScope.thisPeriodOnly);

    final back = await roundTripFromDecember(budget);

    expect(await db.getGlobalAmount(back, month(2026, 3)), 100000);
    expect(await db.getGlobalAmount(back, month(2026, 12)), 150000);
    expect(await db.getGlobalAmount(back, month(2027, 1)), 100000);
  }, skip: _awaitingOwnerDecision);

  test('a round trip through custom keeps the prévu of periods without entry',
      () async {
    final budget = await createMonthlyBudget(percent: true);
    await db.setGlobalAmount(
        budget, month(2026, 12), 150000, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(budget, 'transport', month(2026, 6), 30,
        PlanChangeScope.thisPeriodOnly);

    final back = await roundTripFromDecember(budget);

    // 20 % of the base 100 000, as before the round trip.
    expect((await db.getAllocation(back, 'transport', month(2026, 3)))!.amount,
        20000);
    expect((await db.getAllocation(back, 'transport', month(2026, 6)))!.amount,
        30000);
    expect((await db.getAllocation(back, 'transport', month(2026, 12)))!.amount,
        30000);
  }, skip: _awaitingOwnerDecision);
}
