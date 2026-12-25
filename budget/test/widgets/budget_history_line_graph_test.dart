import 'package:budget/database/tables.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/budgetHistoryLineGraph.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

// No translations: the chart's labels only need a locale.
class _NoTranslations extends AssetLoader {
  const _NoTranslations();
  @override
  Future<Map<String, dynamic>?> load(String path, Locale locale) async => {};
}

// [chart] in the app's localisation and wallets.
Widget _app(Widget chart) => EasyLocalization(
      supportedLocales: const [Locale('en')],
      path: 'assets/translations',
      assetLoader: const _NoTranslations(),
      child: Builder(
        builder: (context) => MaterialApp(
          locale: context.locale,
          localizationsDelegates: context.localizationDelegates,
          supportedLocales: context.supportedLocales,
          home: Provider<AllWallets>.value(
            value: AllWallets(list: [], indexedByPk: {}),
            child: Scaffold(body: chart),
          ),
        ),
      ),
    );

// The history chart draws each period's prévu, and copes with a series
// that has none in any shown period.
void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  final budget = Budget(
    budgetPk: 'courses',
    name: 'Courses',
    amount: 100000,
    startDate: DateTime(2026, 1, 1),
    endDate: DateTime(2026, 1, 1),
    income: false,
    archived: false,
    addedTransactionsOnly: false,
    periodLength: 1,
    reoccurrence: BudgetReoccurence.monthly,
    dateCreated: DateTime(2026, 1, 1),
    pinned: false,
    order: 0,
    walletFk: '0',
    isAbsoluteSpendingLimit: true,
  );
  final category = TransactionCategory(
    categoryPk: 'nourriture',
    name: 'Nourriture',
    colour: '#4CAF50',
    dateCreated: DateTime(2026, 1, 1),
    order: 0,
    income: false,
    methodAdded: null,
  );
  // Newest first, as on the history page.
  final periods = [
    for (int month = 3; month >= 1; month--)
      DateTimeRange(
          start: DateTime(2026, month, 1), end: DateTime(2026, month + 1, 0))
  ];

  Future<void> pumpChart(
    WidgetTester tester, {
    List<double>? plannedPerPeriod,
    Map<String, List<double?>> extraCategoryPlannedPerPeriod = const {},
  }) async {
    appStateSettings = {
      'outlinedIcons': false,
      'materialYou': false,
      'font': 'Avenir',
    };
    await tester.pumpWidget(_app(BudgetHistoryLineGraph(
      budget: budget,
      color: Colors.green,
      dateRanges: periods,
      spots: const [
        [FlSpot(0, 8000), FlSpot(1, 9000), FlSpot(2, 7000)]
      ],
      plannedPerPeriod: plannedPerPeriod,
      extraCategoryPlannedPerPeriod: extraCategoryPlannedPerPeriod,
      extraCategorySpots: {
        'nourriture': const [FlSpot(0, 3000), FlSpot(1, 2000), FlSpot(2, 1000)]
      },
      categoriesMapped: {'nourriture': category},
      loadAllEvenIfZero: true,
      setNoPastRegionsAreZero: (_) {},
      forceMaxY: 9000,
    )));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
  }

  testWidgets('a watched category without allocation in any period',
      (tester) async {
    await pumpChart(tester, extraCategoryPlannedPerPeriod: {
      'nourriture': [null, null, null]
    });

    expect(tester.takeException(), isNull);
    expect(find.byType(LineChart), findsOneWidget);
  });

  testWidgets('a watched category with an allocation in some periods',
      (tester) async {
    await pumpChart(tester, extraCategoryPlannedPerPeriod: {
      'nourriture': [null, 4000, null]
    });

    expect(tester.takeException(), isNull);
  });

  testWidgets('the montant global of each period', (tester) async {
    await pumpChart(tester, plannedPerPeriod: [100000, 90000, 100000]);

    expect(tester.takeException(), isNull);
  });
}
