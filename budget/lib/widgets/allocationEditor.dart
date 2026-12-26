// The allocation editor of the plan: an amount with its scope, or the
// removal or stop of the allocation (see database/budgetPlanStore.dart).

import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/pages/addCategoryPage.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/pastPeriodCorrection.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/planBalanceLabels.dart';
import 'package:budget/widgets/planChangeScopePopup.dart';
import 'package:budget/widgets/selectAmount.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

/// Edits the allocation of [category] in the budget [budgetPk] for [period],
/// in place of Cashew's limit editor. In a budget using the plan, a new
/// amount, zero included, applies to [period] only or from it on, as the user
/// chooses; dismissing the sheet changes nothing. A shared budget keeps
/// Cashew's editor.
void openAllocationEditor(
  context,
  TransactionCategory category,
  String budgetPk,
  DateTimeRange period,
  Function(double) setSelectedAmount,
  bool isAbsoluteSpendingLimit,
) async {
  Budget budget = await database.getBudgetInstance(budgetPk);
  PeriodAllocation? allocation =
      await database.getCategoryLimit(budgetPk, category.categoryPk, period).$2;
  bool usesPlan = budgetUsesPlan(budget);
  AllWallets allWallets = Provider.of<AllWallets>(context, listen: false);
  // Plan entries are in the budget's currency; a single limit has its own.
  String selectedWalletPk = usesPlan
      ? budget.walletFk
      : allocation?.walletFk ?? appStateSettings["selectedWalletPk"];
  double? initialAmount = allocation == null
      ? null
      : !isAbsoluteSpendingLimit
          ? allocation.percent ?? 0
          : allocation.walletFk == selectedWalletPk
              ? allocation.amount
              // A base limit in another currency, shown to the cent.
              : double.parse(
                  (allocationToPrimaryCurrency(allWallets, allocation) /
                          amountRatioToPrimaryCurrencyGivenPk(
                              allWallets, selectedWalletPk))
                      .toStringAsFixed(2));
  String initialWalletPk = selectedWalletPk;
  double amount = initialAmount ?? 0;
  bool confirmed = false;
  AllocationAction? action;
  // A shared budget keeps Cashew's editor exactly (spec, Out of Scope).
  bool isShared = budget.sharedKey != null;
  Widget? actions = isShared
      ? null
      : AllocationActions(
          allocation: allocation,
          usesPlan: usesPlan,
          // A period that has ended is corrected for itself only.
          canStop: planChangeScopesFor(
                  (start: period.start, end: period.end), DateTime.now())
              .contains(PlanChangeScope.fromThisPeriodOn),
          onAction: (selected) {
            action = selected;
            popRoute(context);
          },
        );
  await openBottomSheet(
    context,
    PopupFramework(
      title: "enter-limit".tr(),
      // Says whether the period's prévu is ponctuelle or récurrente.
      subtitle: usesPlan && allocation != null
          ? category.name + " · " + planOriginLabel(context, allocation.origin)
          : category.name,
      hasPadding: isAbsoluteSpendingLimit == false,
      icon: CategoryIcon(
        categoryPk: category.categoryPk,
        size: 35,
        borderRadius: 500,
        margin: EdgeInsetsDirectional.zero,
        canEditByLongPress: true,
        onLongPress: () {
          popRoute(context);
        },
        onTap: () {
          popRoute(context);
          pushRoute(
            context,
            AddCategoryPage(
              category: category,
              routesToPopAfterDelete: RoutesToPopAfterDelete.One,
            ),
          );
        },
      ),
      underTitleSpace: false,
      child: isAbsoluteSpendingLimit == false
          ? SelectAmountValue(
              setSelectedAmount: (selectedAmountPassed, _) async {
                if (selectedAmountPassed > 1000) {
                  selectedAmountPassed = 1000;
                }
                selectedAmountPassed = selectedAmountPassed.abs();
                amount = selectedAmountPassed;
              },
              // Keep all the decimals, so don't use convertToPercent(amount)
              amountPassed: removeTrailingZeroes(amount.toString()),
              next: () async {
                confirmed = true;
                popRoute(context);
              },
              nextLabel: "set-limit".tr(),
              allowZero: true,
              suffix: "%",
              extraWidgetAboveNumbers: actions,
            )
          : SelectAmount(
              amountPassed: amount.toString(),
              allowZero: true,
              setSelectedAmount: (selectedAmountPassed, _) async {
                selectedAmountPassed = selectedAmountPassed.abs();
                amount = selectedAmountPassed;
              },
              next: () async {
                confirmed = true;
                popRoute(context);
              },
              nextLabel: "set-limit".tr(),
              onlyShowCurrencyIcon: true,
              enableWalletPicker: !usesPlan,
              hideWalletPickerIfOneCurrency: true,
              padding: EdgeInsetsDirectional.symmetric(horizontal: 18),
              selectedWalletPk: selectedWalletPk,
              walletPkForCurrency: selectedWalletPk,
              setSelectedWalletPk: (walletPkPassed) {
                selectedWalletPk = walletPkPassed;
              },
              extraWidgetAboveNumbers: actions,
            ),
    ),
  );
  if (action == AllocationAction.remove) {
    await database.removeAllocation(budget, category.categoryPk, period);
    return;
  }
  if (action == AllocationAction.stop) {
    await database.stopAllocation(budget, category.categoryPk, period);
    return;
  }
  if (isShared) {
    // Cashew: dismissing the sheet saves too, and zero removes the limit.
    setSelectedAmount(amount);
    await database.setAllocation(budget, category.categoryPk, period, amount,
        PlanChangeScope.thisPeriodOnly,
        walletFk: selectedWalletPk);
    return;
  }
  if (!confirmed) return;
  setSelectedAmount(amount);
  if (amount == initialAmount && selectedWalletPk == initialWalletPk) return;
  PlanChangeScope? scope = PlanChangeScope.thisPeriodOnly;
  if (usesPlan) {
    scope = await askPlanChangeScope(context, period);
    if (scope == null) return;
  }
  await database.setAllocation(
      budget, category.categoryPk, period, amount, scope,
      walletFk: selectedWalletPk);
}

/// What the user can do to an allocation besides entering an amount.
enum AllocationAction { remove, stop }

/// Buttons of the allocation editor: remove the ponctuelle of the period
/// (the récurrente comes back), or stop the allocation from the period on,
/// unless [canStop] is false. A budget without plan only removes its single
/// limit. Empty when the category has no allocation.
class AllocationActions extends StatelessWidget {
  const AllocationActions({
    required this.allocation,
    required this.usesPlan,
    required this.canStop,
    required this.onAction,
    super.key,
  });

  final PeriodAllocation? allocation;
  final bool usesPlan;
  final bool canStop;
  final void Function(AllocationAction action) onAction;

  @override
  Widget build(BuildContext context) {
    final allocation = this.allocation;
    if (allocation == null) return const SizedBox.shrink();
    final strings = _strings[context.locale.languageCode] ?? _strings["en"]!;
    final buttons = [
      if (!usesPlan)
        (strings.removeLimit, AllocationAction.remove)
      else ...[
        if (allocation.origin == PlanOrigin.oneOff)
          (strings.removeOneOff, AllocationAction.remove),
        if (canStop) (strings.stopFromThisPeriodOn, AllocationAction.stop),
      ],
    ];
    return Padding(
      padding: const EdgeInsetsDirectional.only(bottom: 10),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (label, action) in buttons)
            Button(
              label: label,
              fontSize: 14,
              padding: const EdgeInsetsDirectional.symmetric(
                  horizontal: 14, vertical: 10),
              color: Theme.of(context).colorScheme.secondaryContainer,
              textColor: Theme.of(context).colorScheme.onSecondaryContainer,
              onTap: () => onAction(action),
            ),
        ],
      ),
    );
  }
}

// Kept here rather than in Cashew's generated translation files.
typedef _ActionStrings = ({
  String removeOneOff,
  String stopFromThisPeriodOn,
  String removeLimit,
});
const Map<String, _ActionStrings> _strings = {
  "en": (
    removeOneOff: "Remove the one-off allocation",
    stopFromThisPeriodOn: "Stop from this period on",
    removeLimit: "Remove the allocation",
  ),
  "fr": (
    removeOneOff: "Retirer l’allocation ponctuelle",
    stopFromThisPeriodOn: "Arrêter à partir de cette période",
    removeLimit: "Retirer l’allocation",
  ),
};
