// Correcting a past période budgétaire (docs/cashew-budgetisation.md):
// a correction made by opening a period that has ended applies to that
// period only. Free of Flutter and of the database.

import 'package:budget/struct/budgetPeriod.dart';
import 'package:budget/struct/budgetPlan.dart';

/// Whether [period] (its `end` is its last day) has fully ended on [today].
bool periodHasEnded(BudgetPeriodRange period, DateTime today) =>
    calendarDay(period.end).isBefore(calendarDay(today));

/// The scopes the user may choose for a change of [period]'s plan on
/// [today]: only "this period only" once the period has ended, both for the
/// current and future periods.
List<PlanChangeScope> planChangeScopesFor(
        BudgetPeriodRange period, DateTime today) =>
    periodHasEnded(period, today)
        ? const [PlanChangeScope.thisPeriodOnly]
        : PlanChangeScope.values;
