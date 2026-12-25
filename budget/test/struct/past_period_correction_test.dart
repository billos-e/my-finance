import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/pastPeriodCorrection.dart';
import 'package:flutter_test/flutter_test.dart';

// A correction made by opening a period that has ended applies to it alone;
// the current and future periods keep both scopes.
void main() {
  final march = (start: DateTime(2026, 3, 1), end: DateTime(2026, 3, 31));

  test('a period that has ended only offers "this period only"', () {
    expect(planChangeScopesFor(march, DateTime(2026, 4, 1)),
        [PlanChangeScope.thisPeriodOnly]);
    expect(planChangeScopesFor(march, DateTime(2026, 12, 25, 9)),
        [PlanChangeScope.thisPeriodOnly]);
  });

  test('the current period offers both scopes, up to its last day', () {
    expect(planChangeScopesFor(march, DateTime(2026, 3, 1)),
        PlanChangeScope.values);
    expect(planChangeScopesFor(march, DateTime(2026, 3, 31, 23, 59)),
        PlanChangeScope.values);
  });

  test('a future period offers both scopes', () {
    expect(planChangeScopesFor(march, DateTime(2026, 1, 15)),
        PlanChangeScope.values);
  });

  test('a non-calendar period ends on its last day', () {
    final fortnight = (start: DateTime(2026, 1, 19), end: DateTime(2026, 2, 1));
    expect(periodHasEnded(fortnight, DateTime(2026, 2, 1, 20)), isFalse);
    expect(periodHasEnded(fortnight, DateTime(2026, 2, 2)), isTrue);
  });
}
