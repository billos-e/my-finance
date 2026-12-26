// The header of the plan editor: the allocations of the period against its
// montant global, and the reste à répartir or excédent d'allocations, read
// from the plan store (database/budgetPlanBalance.dart).

import 'package:budget/colors.dart';
import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/planBalance.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/countNumber.dart';
import 'package:budget/widgets/planBalanceLabels.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// The balance of the budget [budgetPk] for [period], in the primary
/// currency. In percent mode ([inAmounts] false) the allocations are still
/// compared through their resolved amounts, shown as a share of the montant
/// global.
class PlanBalanceHeader extends StatefulWidget {
  const PlanBalanceHeader({
    required this.budgetPk,
    required this.period,
    required this.inAmounts,
    super.key,
  });

  final String budgetPk;
  final DateTimeRange period;
  final bool inAmounts;

  @override
  State<PlanBalanceHeader> createState() => _PlanBalanceHeaderState();
}

class _PlanBalanceHeaderState extends State<PlanBalanceHeader> {
  // Created again only when the budget, the period or the wallets change.
  Stream<PlanBalance?>? balances;
  ({String budgetPk, DateTimeRange period, AllWallets allWallets})? inputs;

  Stream<PlanBalance?> balancesFor(AllWallets allWallets) {
    final current = (
      budgetPk: widget.budgetPk,
      period: widget.period,
      allWallets: allWallets,
    );
    final previous = inputs;
    if (balances == null ||
        previous == null ||
        previous.budgetPk != current.budgetPk ||
        previous.period != current.period ||
        !identical(previous.allWallets, current.allWallets)) {
      inputs = current;
      balances = database.watchPlanBalance(widget.budgetPk, widget.period,
          allWallets: allWallets);
    }
    return balances!;
  }

  @override
  Widget build(BuildContext context) {
    AllWallets allWallets = Provider.of<AllWallets>(context);
    bool inAmounts = widget.inAmounts;
    return StreamBuilder<PlanBalance?>(
      stream: balancesFor(allWallets),
      builder: (context, snapshot) {
        PlanBalance? balance = snapshot.data;
        if (balance == null) return SizedBox.shrink();
        double ratio =
            amountRatioToPrimaryCurrencyGivenPk(allWallets, balance.walletFk);
        double globalAmount = balance.globalAmount * ratio;
        return CountNumber(
          count: balance.allocated * ratio,
          duration: Duration(milliseconds: 700),
          initialCount: 0,
          textBuilder: (allocated) {
            // The balance as the count goes, so label and amount agree.
            PlanBalance shown = PlanBalance(
                globalAmount: globalAmount,
                allocated: allocated,
                walletFk: balance.walletFk);
            bool isOver = shown.isExcess;
            double remaining = shown.remaining.abs();
            Color textColor = isOver
                ? getColor(context, "expenseAmount")
                : getColor(context, "black").withOpacity(
                    appStateSettings["increaseTextContrast"] == true
                        ? 0.7
                        : 0.5);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                TextFont(
                  fontSize: 15,
                  textColor: textColor,
                  text: inAmounts
                      ? convertToMoney(allWallets, allocated,
                              finalNumber: allocated) +
                          " / " +
                          convertToMoney(allWallets, globalAmount)
                      : convertToPercent(
                              globalAmount == 0
                                  ? 0
                                  : allocated / globalAmount * 100,
                              numberDecimals: 2,
                              shouldRemoveTrailingZeroes: true) +
                          " / " +
                          "100%",
                ),
                Opacity(
                  opacity: appStateSettings["increaseTextContrast"] == false &&
                          isOver
                      ? 0.6
                      : 1,
                  child: TextFont(
                    fontSize: 15,
                    textColor: isOver
                        ? getColor(context, "expenseAmount")
                        : getColor(context, "textLight"),
                    text: planBalanceLabel(
                        context,
                        shown,
                        convertToMoney(allWallets, remaining,
                            finalNumber: remaining)),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
