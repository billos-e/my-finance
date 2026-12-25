import 'package:budget/widgets/budgetHistoryPlannedLine.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_test/flutter_test.dart';

// The history chart draws each period's prévu at the period's position.
void main() {
  // Newest first, as the history's date ranges.
  const planned = [120000.0, 90000.0, 120000.0, 100000.0];

  test('one spot per period, the oldest on the left', () {
    expect(plannedPeriodSpots(planned, 4), const [
      FlSpot(0, 100000),
      FlSpot(1, 120000),
      FlSpot(2, 90000),
      FlSpot(3, 120000),
    ]);
  });

  test('only the newest periods the chart shows', () {
    expect(plannedPeriodSpots(planned, 2), const [
      FlSpot(0, 90000),
      FlSpot(1, 120000),
    ]);
  });

  test('a gap for a period without prévu', () {
    final spots = plannedPeriodSpots(const [5000.0, null, 4000.0], 3);
    expect(spots.first, const FlSpot(0, 4000));
    expect(spots[1].isNull(), isTrue);
    expect(spots.last, const FlSpot(2, 5000));
  });
}
