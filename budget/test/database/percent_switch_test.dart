import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/planEntriesSync.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPeriod.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// Switching a budget between percentages and amounts changes only the unit:
// the prévu of every period, past or future, stays the same, or the switch
// is refused and nothing changes.
void main() {
  late FinanceDatabase db;
  final noWallets = AllWallets(list: [], indexedByPk: {});
  const categoryPks = ['transport', 'carburant', 'vetements'];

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

  Future<Budget> createBudget({
    required bool percent,
    double amount = 100000,
    BudgetReoccurence reoccurrence = BudgetReoccurence.monthly,
    int periodLength = 1,
    DateTime? startDate,
  }) async {
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: const Value('courses'),
          name: 'Courses',
          amount: amount,
          startDate: startDate ?? DateTime(2026, 1, 1),
          endDate: startDate ?? DateTime(2026, 1, 1),
          periodLength: periodLength,
          reoccurrence: Value(reoccurrence),
          order: 0,
          isAbsoluteSpendingLimit: Value(!percent),
        ));
    return db.getBudgetInstance('courses');
  }

  Future<Budget> current() => db.getBudgetInstance('courses');

  DateTimeRange month(int m, [int year = 2026]) =>
      DateTimeRange(start: DateTime(year, m, 1), end: DateTime(year, m + 1, 0));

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

  Future<double?> amountIn(String category, DateTimeRange period) async =>
      (await db.getAllocation(await current(), category, period))?.amount;

  // The prévu of the montant global and of each category, to the cent, in
  // each of the budget's periods from 2024 to 2028.
  Future<Map<String, double?>> plannedAmounts() async {
    final budget = await current();
    final cents = (double? v) => v == null ? null : (v * 100).round() / 100;
    final result = <String, double?>{};
    var day = DateTime(2024, 1, 2, 12);
    while (day.year < 2029) {
      final p = budgetPeriodContaining(
        cycle: BudgetCycle.values.byName(budget.reoccurrence!.name),
        periodLength: budget.periodLength,
        startDate: budget.startDate,
        endDate: budget.endDate,
        date: day,
      );
      final period = DateTimeRange(start: p.start, end: p.end);
      final label = '${p.start.toIso8601String().substring(0, 10)}';
      result['global $label'] = cents(await db.getGlobalAmount(budget, period));
      for (final c in categoryPks) {
        result['$c $label'] = cents(await amountIn(c, period));
      }
      // A custom budget has a single period.
      if (budget.reoccurrence == BudgetReoccurence.custom) break;
      day = DateTime(p.end.year, p.end.month, p.end.day + 1, 12);
    }
    return result;
  }

  Future<void> switchTo({required bool amounts}) async {
    expect(
        await db.switchPercentMode(await current(), noWallets,
            toAmounts: amounts),
        isNull);
    expect((await current()).isAbsoluteSpendingLimit, amounts);
  }

  // Switches to the other unit and back, the prévu of every period unchanged.
  Future<void> expectRoundTripKeepsPlannedAmounts() async {
    final before = await plannedAmounts();
    final inAmounts = (await current()).isAbsoluteSpendingLimit;
    await switchTo(amounts: !inAmounts);
    expect(await plannedAmounts(), before);
    await switchTo(amounts: inAmounts);
    expect(await plannedAmounts(), before);
  }

  // Tries to switch, refused for [block] at [period] for [category], with
  // nothing changed.
  Future<void> expectRefused(PercentSwitchBlock block,
      {DateTimeRange? period, String? category, String? parent}) async {
    final before = await plannedAmounts();
    final inAmounts = (await current()).isAbsoluteSpendingLimit;
    final entries = await db.select(db.planEntries).get();
    final limits = await db.select(db.categoryBudgetLimits).get();

    final refusal = await db.switchPercentMode(await current(), noWallets,
        toAmounts: !inAmounts);
    expect(refusal?.block, block);
    expect(refusal?.period, period);
    expect(refusal?.categoryName, category);
    expect(refusal?.parentName, parent);

    expect((await current()).isAbsoluteSpendingLimit, inAmounts);
    expect(await plannedAmounts(), before);
    // Nothing written: no modification for sync to send.
    expect(await db.select(db.planEntries).get(), entries);
    expect(await db.select(db.categoryBudgetLimits).get(), limits);
  }

  group('the prévu of every period stays the same', () {
    test(
        'carburant at 6 000 in June under transport at 20 000 from January, '
        'with June\'s montant global at 120 000', () async {
      final budget = await createBudget(percent: false);
      await db.setAllocation(budget, 'transport', month(1), 20000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'carburant', month(6), 6000, PlanChangeScope.thisPeriodOnly);
      final before = await plannedAmounts();

      await switchTo(amounts: false);
      expect(await plannedAmounts(), before);
      expect(await amountIn('carburant', month(6)), closeTo(6000, 0.005));
      expect(await amountIn('transport', month(6)), closeTo(20000, 0.005));

      await switchTo(amounts: true);
      expect(await plannedAmounts(), before);
      // Stored to the cent, without floating-point noise.
      expect(await amountIn('carburant', month(6)), 6000);
      expect(await amountIn('transport', month(6)), 20000);
    });

    test('a récurrente of 20 % keeps 24 000 in June and 20 000 elsewhere',
        () async {
      final budget = await createBudget(percent: true);
      await db.setAllocation(
          budget, 'transport', month(1), 20, PlanChangeScope.fromThisPeriodOn);
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);

      await switchTo(amounts: true);

      expect(await amountIn('transport', month(5)), 20000);
      expect(await amountIn('transport', month(6)), 24000);
      expect(await amountIn('transport', month(7)), 20000);
      await expectRoundTripKeepsPlannedAmounts();
    });

    test('Cashew\'s limits, with montants globaux that differ from the base',
        () async {
      final budget = await createBudget(percent: false);
      await addBaseLimit('transport', 20000);
      await addBaseLimit('carburant', 5000);
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
      await db.setGlobalAmount(
          budget, month(9), 150000, PlanChangeScope.fromThisPeriodOn);

      await expectRoundTripKeepsPlannedAmounts();
    });

    test('Cashew\'s percentages, with montants globaux that differ', () async {
      final budget = await createBudget(percent: true);
      await addBaseLimit('transport', 20);
      await addBaseLimit('carburant', 50);
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
      await db.setGlobalAmount(
          budget, month(9), 150000, PlanChangeScope.fromThisPeriodOn);

      await expectRoundTripKeepsPlannedAmounts();
    });

    test('a plan with every kind of entry, from amounts', () async {
      final budget = await createBudget(percent: false);
      await addBaseLimit('vetements', 8000);
      await db.setGlobalAmount(
          budget, month(3), 150000, PlanChangeScope.fromThisPeriodOn);
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
      await db.setGlobalAmount(
          budget, month(2, 2027), 90000, PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'transport', month(1), 30000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(
          budget, 'transport', month(3), 45000, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'transport', month(5), 0, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(budget, 'carburant', month(2), 6000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(
          budget, 'carburant', month(3), 9000, PlanChangeScope.thisPeriodOnly);
      // Under a parent at 0, a subcategory can only be 0 in percent mode.
      await db.setAllocation(
          budget, 'carburant', month(5), 0, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'vetements', month(4), 10000, PlanChangeScope.thisPeriodOnly);
      await db.stopAllocation(budget, 'carburant', month(10));
      await db.stopAllocation(budget, 'transport', month(11));

      await expectRoundTripKeepsPlannedAmounts();
    });

    test('a plan with every kind of entry, from percentages', () async {
      final budget = await createBudget(percent: true);
      await addBaseLimit('transport', 20);
      await db.setGlobalAmount(
          budget, month(3), 150000, PlanChangeScope.fromThisPeriodOn);
      await db.setGlobalAmount(
          budget, month(6), 120000, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'transport', month(2), 30, PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(
          budget, 'transport', month(5), 0, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'carburant', month(2), 50, PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(
          budget, 'carburant', month(3), 25, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'vetements', month(1), 10, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(budget, 'vetements', month(8), 33.3,
          PlanChangeScope.fromThisPeriodOn);
      await db.stopAllocation(budget, 'carburant', month(10));
      await db.stopAllocation(budget, 'transport', month(10));

      await expectRoundTripKeepsPlannedAmounts();
    });

    test('a subcategory under a stopped parent stays without allocation',
        () async {
      final budget = await createBudget(percent: true);
      await db.setAllocation(
          budget, 'transport', month(1), 20, PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(
          budget, 'carburant', month(1), 50, PlanChangeScope.fromThisPeriodOn);
      await db.stopAllocation(budget, 'transport', month(6));
      await db.setAllocation(
          budget, 'transport', month(9), 30, PlanChangeScope.fromThisPeriodOn);
      final before = await plannedAmounts();

      await switchTo(amounts: true);
      expect(await plannedAmounts(), before);
      expect(await amountIn('carburant', month(5)), 10000);
      expect(await amountIn('carburant', month(6)), isNull);
      expect(await amountIn('carburant', month(9)), 15000);
      await switchTo(amounts: false);
      expect(await plannedAmounts(), before);
    });

    test('a Cashew sub-limit without parent limit stays without allocation',
        () async {
      final budget = await createBudget(percent: true);
      await addBaseLimit('carburant', 50);
      await db.setAllocation(
          budget, 'transport', month(3), 20, PlanChangeScope.thisPeriodOnly);
      final before = await plannedAmounts();

      await switchTo(amounts: true);
      expect(await plannedAmounts(), before);
      expect(await amountIn('carburant', month(3)), 10000);
      expect(await amountIn('carburant', month(4)), isNull);

      await switchTo(amounts: false);
      expect(await plannedAmounts(), before);
    });

    test('a two-week cycle', () async {
      final budget = await createBudget(
        percent: false,
        reoccurrence: BudgetReoccurence.weekly,
        periodLength: 2,
        startDate: DateTime(2026, 1, 5),
      );
      DateTimeRange fortnight(DateTime start) => DateTimeRange(
          start: start, end: DateTime(start.year, start.month, start.day + 13));
      await db.setAllocation(
          budget,
          'transport',
          fortnight(DateTime(2026, 1, 5)),
          10000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setGlobalAmount(budget, fortnight(DateTime(2026, 2, 2)), 80000,
          PlanChangeScope.thisPeriodOnly);
      await db.setGlobalAmount(budget, fortnight(DateTime(2026, 3, 2)), 50000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(
          budget,
          'carburant',
          fortnight(DateTime(2026, 2, 2)),
          4000,
          PlanChangeScope.thisPeriodOnly);

      await expectRoundTripKeepsPlannedAmounts();
    });
  });

  test(
      'a récurrente overshadowed by a ponctuelle is converted too, '
      'with the period it would apply to', () async {
    final budget = await createBudget(percent: false);
    await db.setAllocation(
        budget, 'transport', month(1), 20000, PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(
        budget, 'transport', month(1), 25000, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'transport', month(2), 30000, PlanChangeScope.fromThisPeriodOn);

    await expectRoundTripKeepsPlannedAmounts();
    await switchTo(amounts: false);
    await db.removeAllocation(await current(), 'transport', month(1));

    // January's récurrente, 20 000 over January's 100 000.
    final january =
        await db.getAllocation(await current(), 'transport', month(1));
    expect(january!.percent, 20);
    expect(january.amount, 20000);
    expect(await amountIn('transport', month(2)), 30000);
  });

  test(
      'a récurrente overshadowed where its parent is at 0 converts with the '
      'nearest period where it is not', () async {
    final budget = await createBudget(percent: false);
    await db.setAllocation(
        budget, 'transport', month(1), 20000, PlanChangeScope.fromThisPeriodOn);
    await db.setAllocation(
        budget, 'transport', month(3), 0, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'carburant', month(3), 5000, PlanChangeScope.fromThisPeriodOn);
    // Hidden in March by a ponctuelle, then by the April récurrente.
    await db.setAllocation(
        budget, 'carburant', month(3), 0, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'carburant', month(4), 6000, PlanChangeScope.fromThisPeriodOn);

    await expectRoundTripKeepsPlannedAmounts();
    await switchTo(amounts: false);
    await db.removeAllocation(await current(), 'carburant', month(3));

    // 5 000 of April's 20 000; under March's transport at 0, it gives 0.
    final march =
        await db.getAllocation(await current(), 'carburant', month(3));
    expect(march!.percent, 25);
    expect(march.amount, 0);
  });

  group('refused, with nothing written', () {
    test(
        'carburant at 6 000 from February while transport only has an '
        'allocation from March', () async {
      final budget = await createBudget(percent: false);
      await db.setAllocation(budget, 'carburant', month(2), 6000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'transport', month(3), 30000,
          PlanChangeScope.fromThisPeriodOn);

      await expectRefused(PercentSwitchBlock.noParentAllocation,
          period: month(2), category: 'carburant', parent: 'transport');
    });

    test('carburant at 6 000 under transport at 0 for one period', () async {
      final budget = await createBudget(percent: false);
      await db.setAllocation(budget, 'transport', month(1), 30000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(budget, 'carburant', month(1), 6000,
          PlanChangeScope.fromThisPeriodOn);
      await db.setAllocation(
          budget, 'transport', month(5), 0, PlanChangeScope.thisPeriodOnly);

      await expectRefused(PercentSwitchBlock.zeroReference,
          period: month(5), category: 'carburant', parent: 'transport');
    });

    test('10 000 over a montant global of 0', () async {
      final budget = await createBudget(percent: false);
      await db.setGlobalAmount(
          budget, month(8), 0, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'vetements', month(8), 10000, PlanChangeScope.thisPeriodOnly);

      await expectRefused(PercentSwitchBlock.zeroReference,
          period: month(8), category: 'vetements');
    });

    test('the first period blocking, among every category', () async {
      final budget = await createBudget(percent: false);
      await db.setGlobalAmount(
          budget, month(3), 0, PlanChangeScope.thisPeriodOnly);
      await db.setGlobalAmount(
          budget, month(6, 2025), 0, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(
          budget, 'vetements', month(3), 10000, PlanChangeScope.thisPeriodOnly);
      await db.setAllocation(budget, 'transport', month(1, 2025), 5000,
          PlanChangeScope.fromThisPeriodOn);

      await expectRefused(PercentSwitchBlock.zeroReference,
          period: month(6, 2025), category: 'transport');
    });

    test('a Cashew limit over a base amount of 0, from the budget\'s start',
        () async {
      final budget = await createBudget(percent: false, amount: 0);
      await addBaseLimit('vetements', 10000);
      await db.setGlobalAmount(
          budget, month(3), 100000, PlanChangeScope.fromThisPeriodOn);

      await expectRefused(PercentSwitchBlock.zeroReference,
          period: month(1), category: 'vetements');
    });

    test('a custom budget with plan entries', () async {
      final budget = await createBudget(percent: true);
      await db.setAllocation(
          budget, 'transport', month(1), 20, PlanChangeScope.fromThisPeriodOn);
      // Made custom before a budget's type was fixed at its creation.
      await db.update(db.budgets).replace(
          budget.copyWith(reoccurrence: const Value(BudgetReoccurence.custom)));

      await expectRefused(PercentSwitchBlock.lockedBudget);
    });
  });

  test('zero over a montant global of 0 stays zero', () async {
    final budget = await createBudget(percent: false);
    await db.setGlobalAmount(
        budget, month(8), 0, PlanChangeScope.thisPeriodOnly);
    await db.setAllocation(
        budget, 'vetements', month(8), 0, PlanChangeScope.thisPeriodOnly);

    await expectRoundTripKeepsPlannedAmounts();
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
    await switchTo(amounts: false);
    // The budget itself syncs on its own, with Cashew's mechanism.
    final switched = await current();
    await pwa.into(pwa.budgets).insert(switched);
    await pwa.processSyncLogs(await db.getPlanEntrySyncLogs(lastSynced));

    for (final m in [5, 6, 7]) {
      expect((await pwa.getAllocation(switched, 'transport', month(m)))!.amount,
          closeTo(20000, 0.005));
    }
    expect((await pwa.getAllocation(switched, 'transport', month(5)))!.percent,
        20);
  });

  test('an entry of a category deleted on another device locks nothing',
      () async {
    final budget = await createBudget(percent: true);
    // Sync brings an entry whose category is already deleted here.
    await db.processSyncLogs([
      for (final log in await () async {
        final phone = openInMemoryDatabase();
        addTearDown(phone.close);
        await phone.into(phone.budgets).insert(budget);
        await phone.into(phone.categories).insert(CategoriesCompanion.insert(
            categoryPk: const Value('cadeaux'), name: 'cadeaux', order: 0));
        await phone.setAllocation(
            budget, 'cadeaux', month(1), 20, PlanChangeScope.fromThisPeriodOn);
        return phone.getPlanEntrySyncLogs(DateTime(0));
      }())
        log,
    ]);

    expect((await db.watchBudgetPlans().first).locksSettingsOf(budget), false);
    await db.saveEditedBudget(budget.copyWith(walletFk: 'autre'));
    expect((await current()).walletFk, 'autre');
    await switchTo(amounts: true);
  });
}
