import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Provides the plan of every budget to the widgets below, like
/// WatchAllWallets does for wallets.
class WatchBudgetPlans extends StatelessWidget {
  const WatchBudgetPlans({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return StreamProvider<BudgetPlans>.value(
      initialData: BudgetPlans(const []),
      value: database.watchBudgetPlans(),
      child: child,
    );
  }
}

/// The montant global of [budget] for [period], in the primary currency.
/// Replaces budgetAmountToPrimaryCurrency wherever a period is displayed.
double periodGlobalAmountToPrimaryCurrency(
    BuildContext context, Budget budget, DateTimeRange period) {
  final amount = Provider.of<BudgetPlans>(context, listen: true)
      .globalAmount(budget, period);
  return amount *
      amountRatioToPrimaryCurrencyGivenPk(
          Provider.of<AllWallets>(context, listen: true), budget.walletFk);
}
