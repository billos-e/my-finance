// The prévu of each period on the history chart (budgetHistoryLineGraph.dart),
// in place of Cashew's single reference line for every period.

import 'dart:math';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

/// The prévu line's spots: one per shown period, the oldest at x = 0, as the
/// chart's spending spots, and a gap for a period without prévu.
/// [plannedPerPeriod] is ordered like the chart's date ranges, newest first;
/// the chart shows the [shownPeriods] newest.
List<FlSpot> plannedPeriodSpots(
    List<double?> plannedPerPeriod, int shownPeriods) {
  final count = min(shownPeriods, plannedPerPeriod.length);
  return [
    for (int x = 0; x < count; x++)
      plannedPerPeriod[count - 1 - x] == null
          ? FlSpot.nullSpot
          : FlSpot(x.toDouble(), plannedPerPeriod[count - 1 - x]!)
  ];
}

/// A dashed level centred on each period at its prévu.
LineChartBarData plannedLineBar(List<FlSpot> spots, Color color) =>
    LineChartBarData(
      spots: spots,
      isStepLineChart: true,
      lineChartStepData: LineChartStepData(
          stepDirection: LineChartStepData.stepDirectionMiddle),
      barWidth: 2,
      dashArray: [2, 2],
      color: color,
      dotData: FlDotData(show: false),
    );

/// Whether [bar] is the prévu line, which shows no tooltip or touch marker.
/// The only step line of the chart.
bool isPlannedLineBar(LineChartBarData bar) => bar.isStepLineChart;
