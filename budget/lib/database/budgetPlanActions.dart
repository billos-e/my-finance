// Cashew's actions on budgets and categories, kept consistent with the plan
// per période budgétaire: switching between percentages and amounts,
// duplicating a budget, deleting a category. Part of the plan store, so that
// every deletion goes through its _deleteEntries.
part of 'budgetPlanStore.dart';

extension BudgetPlanActions on FinanceDatabase {
  /// Switches [budget] between percentages and amounts. Cashew's limits
  /// convert with the base amount, as in Cashew. Each allocation entry
  /// converts with the montant global of its period: a ponctuelle with its
  /// own period's, a récurrente with its start period's, so the prévu of a
  /// later period it covers changes when that period's montant global
  /// differs. A subcategory's entry converts with its parent's allocation in
  /// that period, or, without one, with the montant global, as Cashew does
  /// for its limits. Over zero, an amount becomes 0 %. Refused, with false,
  /// when the percent mode is locked (see [BudgetPlans.locksPercentModeOf]).
  Future<bool> switchPercentMode(Budget budget, AllWallets allWallets,
      {required bool toAmounts}) {
    return transaction(() async {
      final stored =
          limitBudgetPeriod(await getBudgetInstance(budget.budgetPk));
      final entries = await _entriesOf(stored.budgetPk);
      if (BudgetPlans(entries).locksPercentModeOf(stored)) return false;
      if (stored.isAbsoluteSpendingLimit == toAmounts) return true;
      // Read before anything converts: references are in the current mode.
      final inputs = await _readPlanInputs();
      final converted = <String, double>{};
      for (final entry in entries) {
        final amount = entry.amount;
        final categoryPk = entry.categoryFk;
        if (amount == null || categoryPk == null) continue;
        final reference = inputs.conversionReference(
            stored, categoryPk, _conversionPeriodOf(stored, entry), allWallets);
        converted[entry.planEntryPk] = toAmounts
            ? amount * reference / 100
            : reference == 0
                ? 0
                : amount * 100 / reference;
      }
      await toggleAbsolutePercentSpendingCategoryBudgetLimits(
        allWallets,
        stored.budgetPk,
        budgetAmountToPrimaryCurrency(allWallets, stored),
        !toAmounts,
      );
      final now = DateTime.now();
      for (final MapEntry(key: pk, value: amount) in converted.entries) {
        await (update(planEntries)..where((e) => e.planEntryPk.equals(pk)))
            .write(PlanEntriesCompanion(
                amount: Value(amount), dateTimeModified: Value(now)));
      }
      // Not saveEditedBudget: it keeps the percent mode of a budget with plan.
      await createOrUpdateBudget(
          stored.copyWith(isAbsoluteSpendingLimit: toAmounts));
      return true;
    });
  }

  /// Copies the plan of the budget [from] to the budget [to], as new entries
  /// modified now, so that sync sends them.
  Future<void> copyPlanOfBudget(
      {required String from, required String to}) async {
    final entries = await _entriesOf(from);
    final now = DateTime.now();
    await batch((batch) {
      batch.insertAll(planEntries, [
        for (final entry in entries)
          PlanEntriesCompanion.insert(
            budgetFk: to,
            categoryFk: Value(entry.categoryFk),
            kind: entry.kind,
            date: entry.date,
            amount: Value(entry.amount),
            dateTimeModified: Value(now),
          ),
      ]);
    });
  }

  /// Deletes the plan entries of [categoryPk] and of its subcategories, in
  /// every budget, when the category is deleted (Cashew deletes its
  /// subcategories with it). A merged category loses its plan, as Cashew
  /// drops its limits: its entries are not moved to the target category.
  Future<void> deletePlanOfCategory(String categoryPk) async {
    final subcategories = await (select(categories)
          ..where((c) => c.mainCategoryPk.equals(categoryPk)))
        .map((c) => c.categoryPk)
        .get();
    final deleted = {categoryPk, ...subcategories};
    await _deleteEntries(await (select(planEntries)
          ..where((e) => e.categoryFk.isIn(deleted)))
        .get());
  }
}

// The period whose montant global converts [entry]: a ponctuelle's own, the
// first period a récurrente applies to.
DateTimeRange _conversionPeriodOf(Budget budget, PlanEntry entry) {
  final day = calendarDay(entry.date);
  // Noon: getBudgetDate counts midnight on a first day in the period before.
  final period = _periodOf(budget, DateTime(day.year, day.month, day.day, 12));
  if (entry.kind == PlanEntryKind.oneOff || calendarDay(period.start) == day) {
    return period;
  }
  // A récurrente dated inside a period, after a change of cycle, starts
  // with the next one.
  final end = period.end;
  return _periodOf(budget, DateTime(end.year, end.month, end.day + 1, 12));
}

extension on _PlanInputs {
  // What an allocation of [categoryPk] in [period] is a percentage of, in
  // the budget's currency: the montant global, or the parent's allocation
  // for a subcategory, in the budget's current mode.
  double conversionReference(Budget budget, String categoryPk,
      DateTimeRange period, AllWallets allWallets) {
    final globalAmount =
        BudgetPlans(_entriesByBudget[budget.budgetPk] ?? const [])
            .globalAmount(budget, period);
    final parentPk = _parentOf[categoryPk];
    if (parentPk == null || parentPk == categoryPk) return globalAmount;
    final parent = allocations(budget, period)[parentPk];
    if (parent == null) return globalAmount;
    return parent.amount *
        amountRatioToPrimaryCurrencyGivenPk(allWallets, parent.walletFk) /
        amountRatioToPrimaryCurrencyGivenPk(allWallets, budget.walletFk);
  }
}
