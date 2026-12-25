import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/pages/addBudgetPage.dart';
import 'package:budget/pages/addCategoryPage.dart';
import 'package:budget/pages/addTransactionPage.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/categoryEntry.dart';
import 'package:budget/widgets/categoryIcon.dart';
import 'package:budget/widgets/countNumber.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/selectAmount.dart';
import 'package:budget/widgets/tappable.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:budget/colors.dart';
import 'package:provider/provider.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/widgets/allocationActions.dart';
import 'package:budget/widgets/planChangeScopePopup.dart';

import 'package:budget/pages/addButton.dart';
import 'sliverStickyLabelDivider.dart';
import 'tappableTextEntry.dart';

class CategoryLimits extends StatefulWidget {
  const CategoryLimits({
    required this.isIncomeBudget,
    required this.budgetPk,
    required this.budgetLimit,
    required this.categoryFks,
    required this.categoryFksExclude,
    required this.showAddCategoryButton,
    required this.isAbsoluteSpendingLimit,
    required this.period,
    super.key,
  });
  final bool isIncomeBudget;
  final String budgetPk;
  final List<String>? categoryFks;
  final List<String>? categoryFksExclude;
  final double budgetLimit;
  final bool showAddCategoryButton;
  final bool isAbsoluteSpendingLimit;
  // The period whose allocations are shown and edited.
  final DateTimeRange period;

  @override
  State<CategoryLimits> createState() => _CategoryLimitsState();
}

class _CategoryLimitsState extends State<CategoryLimits> {
  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: EdgeInsetsDirectional.symmetric(
          horizontal: getHorizontalPaddingConstrained(context)),
      sliver: StreamBuilder<List<TransactionCategory>>(
        stream: database.watchAllCategories(),
        builder: (context, snapshot) {
          if (snapshot.hasData && snapshot.data != null) {
            return SliverStickyLabelDivider(
              info: widget.isIncomeBudget
                  ? "category-saving-goals".tr()
                  : "category-spending-goals".tr(),
              extraInfoWidget: StreamBuilder<double?>(
                stream:
                    database.watchTotalOfCategoryLimitsInBudgetWithCategories(
                  allWallets: Provider.of<AllWallets>(context),
                  budgetPk: widget.budgetPk,
                  period: widget.period,
                  categoryPks: widget.categoryFks,
                  categoryPksExclude: widget.categoryFksExclude,
                  isAbsoluteSpendingLimit: widget.isAbsoluteSpendingLimit,
                ),
                builder: (context, snapshot) {
                  bool isOver = widget.isAbsoluteSpendingLimit
                      ? (snapshot.data ?? 0) > widget.budgetLimit
                      : (snapshot.data ?? 0) > 100;
                  return CountNumber(
                    count: snapshot.data ?? 0,
                    duration: Duration(milliseconds: 700),
                    initialCount: 0,
                    textBuilder: (number) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          TextFont(
                            fontSize: 15,
                            textColor: isOver
                                ? getColor(context, "expenseAmount")
                                : getColor(context, "black").withOpacity(
                                    appStateSettings["increaseTextContrast"] ==
                                            true
                                        ? 0.7
                                        : 0.5),
                            text: widget.isAbsoluteSpendingLimit
                                ? (convertToMoney(
                                        Provider.of<AllWallets>(context),
                                        number,
                                        finalNumber: number) +
                                    " / " +
                                    convertToMoney(
                                        Provider.of<AllWallets>(context),
                                        widget.budgetLimit))
                                : (convertToPercent(number,
                                        numberDecimals: 2,
                                        shouldRemoveTrailingZeroes: true,
                                        finalNumber: number) +
                                    " / " +
                                    "100%"),
                          ),
                          Opacity(
                            opacity: appStateSettings["increaseTextContrast"] ==
                                        false &&
                                    isOver
                                ? 0.6
                                : 1,
                            child: TextFont(
                              fontSize: 15,
                              textColor: isOver
                                  ? getColor(context, "expenseAmount")
                                  : getColor(context, "textLight"),
                              text: (widget.isAbsoluteSpendingLimit
                                      ? (convertToMoney(
                                          Provider.of<AllWallets>(context),
                                          (widget.budgetLimit - number).abs(),
                                          finalNumber:
                                              (widget.budgetLimit - number)
                                                  .abs()))
                                      : (convertToPercent((100 - number).abs(),
                                          numberDecimals: 2,
                                          shouldRemoveTrailingZeroes: true,
                                          finalNumber: (100 - number).abs()))) +
                                  " " +
                                  (isOver
                                      ? "over".tr().toLowerCase()
                                      : "remaining".tr().toLowerCase()),
                            ),
                          ),
                        ],
                      );
                    },
                  );
                },
              ),
              sliver: ColumnSliver(
                children: [
                  SizedBox(height: 5),
                  for (TransactionCategory category in snapshot.data!)
                    database.isInCategoryCheck(category.categoryPk,
                            widget.categoryFks, widget.categoryFksExclude)
                        ? StreamBuilder<PeriodAllocation?>(
                            stream: database
                                .getCategoryLimit(widget.budgetPk,
                                    category.categoryPk, widget.period)
                                .$1,
                            builder: (context, snapshot) {
                              return CategoryLimitEntry(
                                category: category,
                                key: ValueKey(category.categoryPk),
                                budgetLimit: widget.budgetLimit,
                                allocation: snapshot.data,
                                budgetPk: widget.budgetPk,
                                period: widget.period,
                                categoryFks: widget.categoryFks,
                                categoryFksExclude: widget.categoryFksExclude,
                                isAbsoluteSpendingLimit:
                                    widget.isAbsoluteSpendingLimit,
                              );
                            },
                          )
                        : Container(
                            key: ValueKey(
                                category.categoryPk.toString() + "Container"),
                          ),
                  widget.showAddCategoryButton == false
                      ? SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsetsDirectional.symmetric(
                            horizontal: 15,
                            vertical: 10,
                          ),
                          child: AddButton(
                            onTap: () {},
                            margin: EdgeInsetsDirectional.zero,
                            openPage: AddCategoryPage(
                              routesToPopAfterDelete:
                                  RoutesToPopAfterDelete.None,
                            ),
                            width: null,
                          ),
                        ),
                  SizedBox(height: 5),
                ],
              ),
            );
          }
          return SliverToBoxAdapter(child: SizedBox.shrink());
        },
      ),
    );
  }
}

class CategoryLimitEntry extends StatelessWidget {
  const CategoryLimitEntry({
    required this.category,
    required this.budgetLimit,
    required this.allocation,
    required this.budgetPk,
    required this.period,
    required this.categoryFks,
    required this.categoryFksExclude,
    required this.isAbsoluteSpendingLimit,
    this.isSubCategory = false,
    super.key,
  });

  final TransactionCategory category;
  // What a percentage refers to: the montant global, or for a subcategory
  // its parent's allocation, in the primary currency.
  final double budgetLimit;
  final PeriodAllocation? allocation;
  final String budgetPk;
  final DateTimeRange period;
  final List<String>? categoryFks;
  final List<String>? categoryFksExclude;
  final bool isAbsoluteSpendingLimit;
  final bool isSubCategory;

  @override
  Widget build(BuildContext context) {
    // The allocation is resolved with percentages already converted.
    double categoryLimitAmount = allocation == null
        ? 0
        : allocation!.amount *
            amountRatioToPrimaryCurrencyGivenPk(
                Provider.of<AllWallets>(context, listen: true),
                allocation!.walletFk);
    return StreamBuilder<List<TransactionCategory>>(
      stream: database.watchAllSubCategoriesOfMainCategory(category.categoryPk),
      builder: (context, snapshot) {
        List<TransactionCategory> subCategories = snapshot.data ?? [];
        bool hasSubCategories = subCategories.length > 0;

        Widget mainCategory = Tappable(
          color: Colors.transparent,
          onTap: () async {
            enterCategoryLimitPopup(
              context,
              category,
              budgetPk,
              period,
              (_) {},
              isAbsoluteSpendingLimit,
            );
          },
          onLongPress: () {
            pushRoute(
              context,
              AddCategoryPage(
                category: category,
                routesToPopAfterDelete: RoutesToPopAfterDelete.One,
              ),
            );
          },
          child: Padding(
            padding: EdgeInsetsDirectional.symmetric(
              horizontal: isSubCategory || hasSubCategories ? 16 : 25,
              vertical: 3,
            ),
            child: Row(
              children: [
                CategoryIconPercent(
                  percentageOffset: 0,
                  category: category,
                  percent: budgetLimit == 0
                      ? 0
                      : (categoryLimitAmount / budgetLimit) * 100,
                  progressBackgroundColor:
                      getColor(context, "lightDarkAccentHeavy"),
                  size: 28,
                  insetPadding: 18,
                ),
                SizedBox(
                  width: 13,
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFont(
                        text: category.name,
                        fontSize: 17,
                      ),
                      SizedBox(
                        height: 1,
                      ),
                      TextFont(
                        text: isAbsoluteSpendingLimit
                            ? convertToPercent(
                                  budgetLimit == 0
                                      ? 0
                                      : categoryLimitAmount / budgetLimit * 100,
                                  numberDecimals: 2,
                                  shouldRemoveTrailingZeroes: true,
                                ) +
                                " " +
                                (isSubCategory == true
                                    ? "of-category".tr().toLowerCase()
                                    : "of-budget".tr().toLowerCase())
                            : (convertToMoney(Provider.of<AllWallets>(context),
                                    categoryLimitAmount) +
                                " " +
                                (isSubCategory == true
                                    ? "of-category".tr().toLowerCase()
                                    : "of-budget".tr().toLowerCase())),
                        fontSize: 14,
                        textColor: getColor(context, "textLight"),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: 10),
                TappableTextEntry(
                  title: isAbsoluteSpendingLimit
                      ? convertToMoney(Provider.of<AllWallets>(context),
                          allocation?.amount ?? 0,
                          currencyKey:
                              Provider.of<AllWallets>(context, listen: true)
                                  .indexedByPk[allocation?.walletFk ??
                                      appStateSettings["selectedWalletPk"]]
                                  ?.currency)
                      : convertToPercent(
                          allocation?.percent ?? 0,
                          numberDecimals: 2,
                          shouldRemoveTrailingZeroes: true,
                        ),
                  placeholder: isAbsoluteSpendingLimit
                      ? convertToMoney(Provider.of<AllWallets>(context), 0,
                          currencyKey:
                              Provider.of<AllWallets>(context, listen: true)
                                  .indexedByPk[allocation?.walletFk ??
                                      appStateSettings["selectedWalletPk"]]
                                  ?.currency)
                      : convertToPercent(0),
                  showPlaceHolderWhenTextEquals: isAbsoluteSpendingLimit
                      ? convertToMoney(Provider.of<AllWallets>(context), 0,
                          currencyKey:
                              Provider.of<AllWallets>(context, listen: true)
                                  .indexedByPk[allocation?.walletFk ??
                                      appStateSettings["selectedWalletPk"]]
                                  ?.currency)
                      : convertToPercent(0),
                  onTap: () {
                    enterCategoryLimitPopup(
                      context,
                      category,
                      budgetPk,
                      period,
                      (_) {},
                      isAbsoluteSpendingLimit,
                    );
                  },
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                  internalPadding: EdgeInsetsDirectional.symmetric(
                      vertical: 2, horizontal: 4),
                  padding: EdgeInsetsDirectional.symmetric(
                      vertical: 10, horizontal: 3),
                ),
              ],
            ),
          ),
        );
        if (hasSubCategories) {
          // Without allocation, a subcategory percentage is of the montant
          // global (see resolveAllocations).
          double subCategoryBudgetLimit =
              allocation == null ? budgetLimit : categoryLimitAmount;
          return SubCategoriesContainer(
            mainCategory: mainCategory,
            separatorBanner: Column(
              children: [
                HorizontalBreak(padding: EdgeInsetsDirectional.zero),
                StickyLabelDivider(
                  color: Theme.of(context)
                      .colorScheme
                      .secondaryContainer
                      .withOpacity(0.3),
                  info: "total".tr(),
                  extraInfoWidget: StreamBuilder<double?>(
                    stream: database
                        .watchTotalOfCategoryLimitsInBudgetWithSubCategories(
                      allWallets:
                          Provider.of<AllWallets>(context, listen: true),
                      mainCategoryPk: category.categoryPk,
                      budgetPk: budgetPk,
                      period: period,
                      categoryPks: categoryFks,
                      categoryPksExclude: categoryFksExclude,
                      isAbsoluteSpendingLimit: isAbsoluteSpendingLimit,
                    ),
                    builder: (context, snapshot) {
                      bool isOver = isAbsoluteSpendingLimit
                          ? (snapshot.data ?? 0) > subCategoryBudgetLimit
                          : (snapshot.data ?? 0) > 100;
                      return CountNumber(
                        count: snapshot.data ?? 0,
                        duration: Duration(milliseconds: 700),
                        initialCount: (0),
                        textBuilder: (number) {
                          return TextFont(
                            fontSize: 15,
                            textColor: isOver
                                ? getColor(context, "expenseAmount")
                                : getColor(context, "textLight"),
                            text: isAbsoluteSpendingLimit
                                ? (convertToMoney(
                                        Provider.of<AllWallets>(context),
                                        number,
                                        finalNumber: snapshot.data ?? 0) +
                                    " / " +
                                    convertToMoney(
                                        Provider.of<AllWallets>(context),
                                        subCategoryBudgetLimit))
                                : (convertToPercent(number,
                                        numberDecimals: 2,
                                        shouldRemoveTrailingZeroes: true,
                                        finalNumber: snapshot.data ?? 0) +
                                    " / " +
                                    "100%"),
                          );
                        },
                      );
                    },
                  ),
                ),
                HorizontalBreak(padding: EdgeInsetsDirectional.only(bottom: 5)),
              ],
            ),
            subCategoryEntries: Column(
              children: [
                for (TransactionCategory category in subCategories)
                  StreamBuilder<PeriodAllocation?>(
                    stream: database
                        .getCategoryLimit(budgetPk, category.categoryPk, period)
                        .$1,
                    builder: (context, snapshot) {
                      return CategoryLimitEntry(
                        category: category,
                        key: ValueKey(category.categoryPk),
                        budgetLimit: subCategoryBudgetLimit,
                        allocation: snapshot.data,
                        budgetPk: budgetPk,
                        period: period,
                        isSubCategory: true,
                        isAbsoluteSpendingLimit: isAbsoluteSpendingLimit,
                        categoryFks: categoryFks,
                        categoryFksExclude: categoryFksExclude,
                      );
                    },
                  ),
              ],
            ),
            extraButtonEnd: Padding(
              padding: EdgeInsetsDirectional.only(top: 5, bottom: 7),
              child: AddButton(
                onTap: () {},
                margin: EdgeInsetsDirectional.symmetric(horizontal: 7),
                openPage: AddCategoryPage(
                  routesToPopAfterDelete: RoutesToPopAfterDelete.None,
                  mainCategoryPkWhenSubCategory: category.categoryPk,
                ),
                width: null,
              ),
            ),
          );
        } else {
          return mainCategory;
        }
      },
    );
  }
}

class SubCategoriesContainer extends StatelessWidget {
  const SubCategoriesContainer({
    super.key,
    required this.mainCategory,
    this.separatorBanner,
    required this.subCategoryEntries,
    this.extraButtonEnd,
    this.onTap,
  });

  final Widget mainCategory;
  final Widget? separatorBanner;
  final Widget subCategoryEntries;
  final Widget? extraButtonEnd;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    Widget content = Column(
      children: [
        Container(
          decoration: BoxDecoration(
            color: Theme.of(context)
                .colorScheme
                .secondaryContainer
                .withOpacity(getPlatform() == PlatformOS.isIOS ? 0.15 : 0.5),
            borderRadius: BorderRadiusDirectional.vertical(
              top: Radius.circular(
                getPlatform() == PlatformOS.isIOS ? 0 : 14,
              ),
            ),
          ),
          padding: EdgeInsetsDirectional.symmetric(
              vertical: getPlatform() == PlatformOS.isIOS ? 2 : 7),
          child: mainCategory,
        ),
        separatorBanner ?? SizedBox.shrink(),
        subCategoryEntries,
        SizedBox(height: 5),
        extraButtonEnd ?? SizedBox.shrink(),
      ],
    );
    if (getPlatform() == PlatformOS.isIOS)
      return Column(
        children: [
          HorizontalBreak(padding: EdgeInsetsDirectional.zero),
          Container(
            child: content,
            color: Theme.of(context)
                .colorScheme
                .secondaryContainer
                .withOpacity(0.3),
          ),
          HorizontalBreak(padding: EdgeInsetsDirectional.zero),
          SizedBox(height: 6),
        ],
      );
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(horizontal: 10, vertical: 3),
      child: ClipRRect(
        borderRadius: BorderRadiusDirectional.circular(15),
        child: Tappable(
          onTap: onTap,
          color: Colors.transparent,
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: (appStateSettings["materialYou"]
                    ? Theme.of(context).colorScheme.secondary.withOpacity(0.5)
                    : getColor(context, "lightDarkAccentHeavy")),
                width: 2,
              ),
              borderRadius: BorderRadiusDirectional.circular(15),
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

// Edits the allocation of [category] for [period]. In a budget using the
// plan, a new amount, zero included, applies to [period] only or from it on,
// as the user chooses; the buttons remove or stop the allocation.
void enterCategoryLimitPopup(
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
      : isAbsoluteSpendingLimit
          ? allocation.amount *
              amountRatioToPrimaryCurrencyGivenPk(
                  allWallets, allocation.walletFk) /
              amountRatioToPrimaryCurrencyGivenPk(allWallets, selectedWalletPk)
          : allocation.percent ?? 0;
  String initialWalletPk = selectedWalletPk;
  double amount = initialAmount ?? 0;
  bool confirmed = false;
  AllocationAction? action;
  Widget actions = AllocationActions(
    allocation: allocation,
    usesPlan: usesPlan,
    onAction: (selected) {
      action = selected;
      popRoute(context);
    },
  );
  await openBottomSheet(
    context,
    PopupFramework(
      title: "enter-limit".tr(),
      subtitle: category.name,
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
