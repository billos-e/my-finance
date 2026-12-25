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
import 'package:budget/widgets/planLockMessages.dart';
import 'package:budget/widgets/textWidgets.dart';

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

    String limitTypeTitle = widget.budget.income == true
        ? "saving-limit-type".tr()
        : "spending-limit-type".tr();
    IconData limitTypeIcon = appStateSettings["outlinedIcons"]
        ? Icons.confirmation_num_outlined
        : Icons.confirmation_num_rounded;
    String limitTypeLabel(String item) => item == "true"
        ? "amount".tr().capitalizeFirst
        : "percent".tr().capitalizeFirst;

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
            // Switching converts the plan entries, except for a custom or
            // shared budget, locked while its plan has entries.
            child: Provider.of<BudgetPlans>(context)
                    .locksPercentModeOf(widget.budget)
                ? SettingsContainer(
                    title: limitTypeTitle,
                    icon: limitTypeIcon,
                    description:
                        planLockMessage(context, PlanLockedSetting.percentMode),
                    afterWidget: TextFont(
                      text: limitTypeLabel(
                          selectedIsAbsoluteSpendingLimit.toString()),
                      fontSize: 15,
                    ),
                  )
                : SettingsContainerDropdown(
                    title: limitTypeTitle,
                    icon: limitTypeIcon,
                    initial: selectedIsAbsoluteSpendingLimit.toString(),
                    items: ["true", "false"],
                    onChanged: (value) async {
                      bool result = value == "true";
                      if (result != selectedIsAbsoluteSpendingLimit &&
                          await database.switchPercentMode(widget.budget,
                              Provider.of<AllWallets>(context, listen: false),
                              toAmounts: result)) {
                        setState(() {
                          selectedIsAbsoluteSpendingLimit = result;
                        });
                      }
                    },
                    getLabel: limitTypeLabel,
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
