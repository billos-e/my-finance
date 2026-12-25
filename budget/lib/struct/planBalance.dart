// The amount still à répartir of a période budgétaire, or its excédent
// d'allocations (docs/cashew-budgetisation.md): its montant global minus the
// sum of its allocations. Free of Flutter and of the database: the plan
// store in database/budgetPlanBalance.dart reads it.

import 'package:budget/struct/budgetPlan.dart';

/// What the montant global of a period leaves once its allocations are
/// made, in the currency of the wallet [walletFk].
class PlanBalance {
  const PlanBalance({
    required this.globalAmount,
    required this.allocated,
    required this.walletFk,
  });

  final double globalAmount;

  /// The sum of the allocations of the main categories: a subcategory's
  /// allocation lives inside its parent's.
  final double allocated;
  final String walletFk;

  /// Positive: the reste à répartir. Negative: the excédent d'allocations.
  double get remaining => globalAmount - allocated;

  /// Whether the allocations exceed the montant global by a cent or more
  /// once rounded: converted percentages leave residues below a cent.
  bool get isExcess => remaining <= -0.005;
}

/// The balance of a period whose montant global is [globalAmount], with the
/// period's [allocations] (amounts already resolved, percentages converted).
/// Only main categories count; a category without allocation is absent and
/// counts for nothing. [inBudgetCurrency] converts an allocation's amount to
/// the currency of [walletFk], the budget's.
PlanBalance balanceOfPeriod({
  required double globalAmount,
  required String walletFk,
  required Iterable<PeriodAllocation> allocations,
  required double Function(PeriodAllocation allocation) inBudgetCurrency,
}) =>
    PlanBalance(
      globalAmount: globalAmount,
      allocated: allocations
          .where((a) =>
              a.mainCategoryPk == null || a.mainCategoryPk == a.categoryPk)
          .fold(0.0, (sum, a) => sum + inBudgetCurrency(a)),
      walletFk: walletFk,
    );
