import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/widgets/button.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// What the user can do to an allocation besides entering an amount.
enum AllocationAction { remove, stop }

/// Buttons of the allocation editor: remove the ponctuelle of the period
/// (the récurrente comes back), or stop the allocation from the period on.
/// A budget without plan only removes its single limit. Empty when the
/// category has no allocation.
class AllocationActions extends StatelessWidget {
  const AllocationActions({
    required this.allocation,
    required this.usesPlan,
    required this.onAction,
    super.key,
  });

  final PeriodAllocation? allocation;
  final bool usesPlan;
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
        (strings.stopFromThisPeriodOn, AllocationAction.stop),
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
