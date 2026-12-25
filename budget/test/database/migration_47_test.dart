import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../generated_migrations/schema.dart';
import '../helpers/in_memory_database.dart';
import '../helpers/schema_verification.dart';

// Schema helpers come from drift_schemas/drift_schema_v{46,47}.json:
//   dart run drift_dev schema generate <dir with those two files> test/generated_migrations/
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    useHostSqlite();
    verifier = SchemaVerifier(GeneratedHelper());
  });

  test('upgrading from schema 46 to 47 keeps the data and adds the plan',
      () async {
    final since = DateTime.now();
    final schema = await verifier.schemaAt(46);
    final startDate = DateTime(2026, 1, 1).millisecondsSinceEpoch ~/ 1000;
    final raw = schema.rawDatabase;
    raw.execute(
      'INSERT INTO budgets (budget_pk, name, amount, start_date, end_date, '
      'period_length, reoccurrence, date_created, "order") '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        'courses',
        'Courses',
        100000.0,
        startDate,
        startDate,
        1,
        3,
        startDate,
        0
      ],
    );
    raw.execute(
      'INSERT INTO categories (category_pk, name, date_created, "order") '
      'VALUES (?, ?, ?, ?)',
      ['food', 'Nourriture', startDate, 0],
    );
    raw.execute(
      'INSERT INTO transactions (transaction_pk, name, amount, note, '
      'category_fk, date_created) VALUES (?, ?, ?, ?, ?, ?)',
      ['t1', 'Marché', -12000.0, '', 'food', startDate],
    );
    raw.execute(
      'INSERT INTO category_budget_limits (category_limit_pk, category_fk, '
      'budget_fk, amount) VALUES (?, ?, ?, ?)',
      ['limit', 'food', 'courses', 30000.0],
    );

    final db = FinanceDatabase(schema.newConnection());
    // The migration code reads the global database.
    database = db;
    addTearDown(db.close);
    await migrateAndValidateIgnoringNowDefaults(verifier, db, 47,
        since: since);

    final budget = await db.getBudgetInstance('courses');
    expect((budget.name, budget.amount, budget.reoccurrence),
        ('Courses', 100000.0, BudgetReoccurence.monthly));
    expect((await db.getCategoryInstance('food')).name, 'Nourriture');
    final transaction = await db.getTransactionFromPk('t1');
    expect((transaction.name, transaction.amount), ('Marché', -12000.0));
    final limits = await db.getAllCategorySpendingLimitsInBudget('courses');
    expect(limits.map((l) => (l.categoryFk, l.amount)), [('food', 30000.0)]);

    final march =
        DateTimeRange(start: DateTime(2026, 3, 1), end: DateTime(2026, 3, 31));
    expect(await db.getGlobalAmount(budget, march), 100000);
    await db.setGlobalAmount(
        budget, march, 150000, PlanChangeScope.thisPeriodOnly);
    expect(await db.getGlobalAmount(budget, march), 150000);
  });
}
