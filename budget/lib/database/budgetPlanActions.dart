// Cashew's actions on budgets and categories, kept consistent with the plan
// per période budgétaire: duplicating a budget, deleting a category. Part of
// the plan store, so that every deletion goes through its _deleteEntries.
part of 'budgetPlanStore.dart';

extension BudgetPlanActions on FinanceDatabase {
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
