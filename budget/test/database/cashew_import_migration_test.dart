import 'dart:io';

import 'package:budget/database/budgetPlanImport.dart';
import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:drift_dev/api/migrations.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../generated_migrations/schema.dart';
import '../helpers/in_memory_database.dart';
import '../helpers/schema_verification.dart';

// Restoring a backup copies its database file whole; the next launch migrates
// it. A Cashew backup (schema 46 or lower) leaves the initialisation of the
// plan pending; a My Finance backup (schema 47) never does.
void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;
  late Directory dir;

  setUpAll(() {
    useHostSqlite();
    verifier = SchemaVerifier(GeneratedHelper());
  });
  setUp(() => dir = Directory.systemTemp.createTempSync('cashew_import'));
  tearDown(() => dir.deleteSync(recursive: true));

  final april =
      DateTimeRange(start: DateTime(2026, 4, 1), end: DateTime(2026, 4, 30));
  int seconds(DateTime d) => d.millisecondsSinceEpoch ~/ 1000;

  // A backup at [version] with a monthly budget of 100 000, a 30 000 limit on
  // food and 12 000 spent on food in April 2026.
  Future<File> backupAt(int version) async {
    final schema = await verifier.schemaAt(version);
    final raw = schema.rawDatabase;
    final start = seconds(DateTime(2026, 1, 1));
    raw.execute(
      'INSERT INTO budgets (budget_pk, name, amount, start_date, end_date, '
      'period_length, reoccurrence, date_created, "order", '
      'is_absolute_spending_limit) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      ['courses', 'Courses', 100000.0, start, start, 1, 3, start, 0, 1],
    );
    raw.execute(
      'INSERT INTO wallets (wallet_pk, name, date_created, "order") '
      'VALUES (?, ?, ?, ?)',
      ['0', 'Compte', start, 0],
    );
    raw.execute(
      'INSERT INTO categories (category_pk, name, date_created, "order") '
      'VALUES (?, ?, ?, ?)',
      ['food', 'Nourriture', start, 0],
    );
    raw.execute(
      'INSERT INTO transactions (transaction_pk, name, amount, note, '
      'category_fk, wallet_fk, date_created, paid) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
      [
        't1',
        'Marché',
        -12000.0,
        '',
        'food',
        '0',
        seconds(DateTime(2026, 4, 10, 12)),
        1
      ],
    );
    raw.execute(
      'INSERT INTO category_budget_limits (category_limit_pk, category_fk, '
      'budget_fk, amount, wallet_fk) VALUES (?, ?, ?, ?, ?)',
      ['limit', 'food', 'courses', 30000.0, '0'],
    );
    final file = File('${dir.path}/backup_v$version.sqlite');
    raw.execute('VACUUM INTO ?', [file.path]);
    raw.dispose();
    return file;
  }

  // Launches the app on [file]: opens it, which runs the migration.
  Future<FinanceDatabase> launch(File file) async {
    final db = FinanceDatabase(NativeDatabase(file));
    // The migration code reads the global database.
    database = db;
    await db.customSelect('SELECT 1').get();
    return db;
  }

  test(
      'a Cashew backup leaves the initialisation pending across restarts, '
      'until it runs once', () async {
    // Before the backup: its tables store their creation time as defaults.
    final since = DateTime.now();
    final file = await backupAt(46);

    var db = await launch(file);
    await migrateAndValidateIgnoringNowDefaults(verifier, db, 47, since: since);
    expect(await db.isCashewImportPending(), isTrue);
    await db.close();

    db = await launch(file);
    expect(await db.isCashewImportPending(), isTrue);
    expect(
        await db.initializePlanFromCashewImport(
            startDate: DateTime(2026, 5, 1)),
        isTrue);
    await db.close();

    db = await launch(file);
    addTearDown(db.close);
    expect(await db.isCashewImportPending(), isFalse);
    expect(
        await db.initializePlanFromCashewImport(
            startDate: DateTime(2026, 5, 1)),
        isFalse);
    final budget = await db.getBudgetInstance('courses');
    expect(await db.getGlobalAmount(budget, april), 12000);
    expect((await db.getAllocation(budget, 'food', april))!.amount, 12000);
    // The data of the backup is as it was.
    expect((await db.getCategoryInstance('food')).name, 'Nourriture');
    final transaction = await db.getTransactionFromPk('t1');
    expect((transaction.name, transaction.categoryFk, transaction.walletFk),
        ('Marché', 'food', '0'));
  });

  test('a My Finance backup is restored without initialisation', () async {
    final file = await backupAt(47);

    final db = await launch(file);
    addTearDown(db.close);

    expect(await db.isCashewImportPending(), isFalse);
    expect(
        await db.initializePlanFromCashewImport(
            startDate: DateTime(2026, 5, 1)),
        isFalse);
    final budget = await db.getBudgetInstance('courses');
    expect(await db.getGlobalAmount(budget, april), 100000);
    expect((await db.getAllocation(budget, 'food', april))!.amount, 30000);
  });

  test('the pending import travels with a backup made before it runs',
      () async {
    final db = await launch(await backupAt(46));
    final copy = File('${dir.path}/backup_made_while_pending.sqlite');
    await db.customStatement('VACUUM INTO ?', [copy.path]);
    await db.initializePlanFromCashewImport(startDate: DateTime(2026, 5, 1));
    await db.close();

    final restored = await launch(copy);
    addTearDown(restored.close);
    expect(await restored.isCashewImportPending(), isTrue);
  });
}
