import 'package:budget/database/tables.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

void main() {
  late FinanceDatabase db;

  setUp(() => db = openInMemoryDatabase());
  tearDown(() => db.close());

  test('a fresh in-memory database has no budgets', () async {
    expect(await db.getAllBudgets(), isEmpty);
  });

  test('a budget written to the in-memory database can be read back', () async {
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          name: 'Courses',
          amount: 100000,
          startDate: DateTime(2026, 1, 1),
          endDate: DateTime(2026, 1, 31),
          periodLength: 1,
          order: 0,
        ));

    final budgets = await db.getAllBudgets();
    expect(budgets.map((b) => (b.name, b.amount)), [('Courses', 100000.0)]);
  });
}
