// On the budget edit page opened for a période budgétaire that has ended:
// says what the correction changes (docs/cashew-budgetisation.md).

import 'package:budget/colors.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/pastPeriodCorrection.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Tells the user that only the amounts of [period] are corrected while the
/// other fields change the whole budget. Empty unless [period] has ended.
class PastPeriodEditNote extends StatelessWidget {
  const PastPeriodEditNote({required this.period, super.key});

  final DateTimeRange? period;

  @override
  Widget build(BuildContext context) {
    final period = this.period;
    if (period == null ||
        !periodHasEnded((start: period.start, end: period.end), DateTime.now()))
      return const SizedBox.shrink();
    final strings = _strings[context.locale.languageCode] ?? _strings["en"]!;
    final dates = getWordedDateShortMore(period.start) +
        " – " +
        getWordedDateShortMore(period.end);
    return Padding(
      padding: EdgeInsetsDirectional.symmetric(
          horizontal: 20 + getHorizontalPaddingConstrained(context),
          vertical: 8),
      child: Row(
        children: [
          Icon(
            appStateSettings["outlinedIcons"]
                ? Icons.history_outlined
                : Icons.history_rounded,
            color: getColor(context, "textLight"),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextFont(
              text: strings.amounts(dates) + " " + strings.otherFields,
              fontSize: 14,
              maxLines: 5,
              textColor: getColor(context, "textLight"),
            ),
          ),
        ],
      ),
    );
  }
}

// Kept here rather than in Cashew's generated translation files.
typedef _NoteStrings = ({
  String Function(String dates) amounts,
  String otherFields,
});
final Map<String, _NoteStrings> _strings = {
  "en": (
    amounts: (dates) => "Past period $dates: amounts are corrected for this "
        "period only.",
    otherFields: "Name, filters and cycle change the whole budget.",
  ),
  "fr": (
    amounts: (dates) => "Période passée $dates : les montants sont corrigés "
        "pour cette période uniquement.",
    otherFields: "Le nom, les filtres et le cycle changent tout le budget.",
  ),
};
