import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/categoryLimits.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/widgets/watchBudgetPlans.dart';

class EditBudgetLimitsPage extends StatefulWidget {
  const EditBudgetLimitsPage(
      {required this.budget,
      this.currentIsAbsoluteSpendingLimit,
      this.period,
      Key? key})
      : super(key: key);
  final Budget budget;
  final bool? currentIsAbsoluteSpendingLimit;
  // The period whose montant global percentages refer to; current by default.
  final DateTimeRange? period;

  @override
  State<EditBudgetLimitsPage> createState() => _EditBudgetLimitsPageState();
}

class _EditBudgetLimitsPageState extends State<EditBudgetLimitsPage> {
  late bool selectedIsAbsoluteSpendingLimit =
      widget.currentIsAbsoluteSpendingLimit ??
          widget.budget.isAbsoluteSpendingLimit;

  @override
  void initState() {
    Future.delayed(Duration(milliseconds: 0), () async {
      await database.fixWanderingCategoryLimitsInBudget(
        allWallets: Provider.of<AllWallets>(context, listen: false),
      );
    });
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    DateTimeRange period =
        widget.period ?? getBudgetDate(widget.budget, DateTime.now());
    double budgetAmount =
        periodGlobalAmountToPrimaryCurrency(context, widget.budget, period);

    return PageFramework(
      dragDownToDismiss: true,
      title: widget.budget.income == true
          ? "saving-goals".tr()
          : "spending-goals".tr(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsetsDirectional.symmetric(
                horizontal: getHorizontalPaddingConstrained(context)),
            child: SettingsContainerDropdown(
              title: widget.budget.income == true
                  ? "saving-limit-type".tr()
                  : "spending-limit-type".tr(),
              icon: appStateSettings["outlinedIcons"]
                  ? Icons.confirmation_num_outlined
                  : Icons.confirmation_num_rounded,
              initial: selectedIsAbsoluteSpendingLimit.toString(),
              items: ["true", "false"],
              onChanged: (value) async {
                bool result = value == "true";
                if (result != selectedIsAbsoluteSpendingLimit) {
                  await database
                      .toggleAbsolutePercentSpendingCategoryBudgetLimits(
                    Provider.of<AllWallets>(context, listen: false),
                    widget.budget.budgetPk,
                    budgetAmount,
                    !result,
                  );
                  await database.saveEditedBudget(
                      widget.budget.copyWith(isAbsoluteSpendingLimit: result));
                  setState(() {
                    selectedIsAbsoluteSpendingLimit = result;
                  });
                }
              },
              getLabel: (item) {
                if (item == "true") return "amount".tr().capitalizeFirst;
                if (item == "false") return "percent".tr().capitalizeFirst;
              },
            ),
          ),
        ),
        SliverToBoxAdapter(child: HorizontalBreak()),
        CategoryLimits(
          isIncomeBudget: widget.budget.income,
          isAbsoluteSpendingLimit: selectedIsAbsoluteSpendingLimit,
          categoryFks: widget.budget.categoryFks,
          categoryFksExclude: widget.budget.categoryFksExclude,
          budgetPk: widget.budget.budgetPk,
          period: period,
          budgetLimit: budgetAmount,
          showAddCategoryButton: (widget.budget.categoryFks == null ||
              widget.budget.categoryFks?.isEmpty == true),
        ),
      ],
    );
  }
}
