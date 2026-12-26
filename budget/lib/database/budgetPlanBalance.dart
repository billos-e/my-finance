// The reste à répartir of a budget's period, read from the same plan
// snapshot as its allocations. Part of the plan store; the computation
// itself lives in struct/planBalance.dart.
part of 'budgetPlanStore.dart';

extension BudgetPlanBalance on FinanceDatabase {
  /// The montant global of the budget [budgetPk] for [period] minus the sum
  /// of its allocations (see [balanceOfPeriod]), in the budget's currency,
  /// updated on each change. Only the categories the budget includes count,
  /// a subcategory through its main category.
  /// Null when the budget does not exist.
  Stream<PlanBalance?> watchPlanBalance(String budgetPk, DateTimeRange period,
          {required AllWallets allWallets}) =>
      _sharedPlanInputs().map((inputs) {
        final budget = inputs.budgets[budgetPk];
        if (budget == null) return null;
        final budgetRatio =
            amountRatioToPrimaryCurrencyGivenPk(allWallets, budget.walletFk);
        return balanceOfPeriod(
          globalAmount: inputs.globalAmount(budget, period),
          walletFk: budget.walletFk,
          // As for the réalisé: a subcategory's transactions carry their
          // main category in categoryFk, which the budget's filter checks.
          allocations: inputs.allocations(budget, period).values.where((a) =>
              isInCategoryCheck(a.mainCategoryPk ?? a.categoryPk,
                  budget.categoryFks, budget.categoryFksExclude)),
          inBudgetCurrency: (a) => a.walletFk == budget.walletFk
              ? a.amount
              : allocationToPrimaryCurrency(allWallets, a) / budgetRatio,
        );
      });
}

extension on _PlanInputs {
  double globalAmount(Budget budget, DateTimeRange period) =>
      BudgetPlans(_entriesByBudget[budget.budgetPk] ?? const <PlanEntry>[])
          .globalAmount(budget, period);
}
