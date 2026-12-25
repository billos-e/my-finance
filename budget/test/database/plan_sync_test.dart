import 'package:budget/database/budgetPlanStore.dart';
import 'package:budget/database/planEntriesSync.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/syncClient.dart' show SyncLog;
import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:flutter_test/flutter_test.dart';

import '../helpers/in_memory_database.dart';

// The plan of a budget synchronised between two devices, each with its own
// database. Google Drive is left out: [pull] does what _syncData
// (struct/syncClient.dart) does with the plan once the other device's
// database is open.
void main() {
  late FinanceDatabase phone;
  late FinanceDatabase pwa;

  setUp(() {
    phone = openInMemoryDatabase();
    pwa = openInMemoryDatabase();
  });
  tearDown(() async {
    await phone.close();
    await pwa.close();
  });

  // The same budget on both devices, as after an earlier sync.
  Future<Budget> createBudget(FinanceDatabase db) async {
    await db.into(db.budgets).insert(BudgetsCompanion.insert(
          budgetPk: const Value('courses'),
          name: 'Courses',
          amount: 100000,
          startDate: DateTime(2026, 1, 1),
          endDate: DateTime(2026, 1, 1),
          periodLength: 1,
          reoccurrence: const Value(BudgetReoccurence.monthly),
          order: 0,
        ));
    return db.getBudgetInstance('courses');
  }

  DateTimeRange month(int year, int month) => DateTimeRange(
      start: DateTime(year, month, 1), end: DateTime(year, month + 1, 0));

  test('a change made on one device appears on the other after sync', () async {
    final onPhone = await createBudget(phone);
    final onPwa = await createBudget(pwa);

    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await pull(from: phone, into: pwa, lastSynced: DateTime(0));

    expect(await pwa.getGlobalAmount(onPwa, month(2026, 3)), 150000);
    expect(await pwa.getGlobalAmount(onPwa, month(2026, 4)), 100000);
  });

  test('a later modification of the same change propagates', () async {
    final onPhone = await createBudget(phone);
    final onPwa = await createBudget(pwa);
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await pull(from: phone, into: pwa, lastSynced: DateTime(0));

    final lastSynced = await nextSecond();
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 120000, PlanChangeScope.thisPeriodOnly);
    await pull(from: phone, into: pwa, lastSynced: lastSynced);

    expect(await pwa.getGlobalAmount(onPwa, month(2026, 3)), 120000);
  });

  test('a change deleted on one device is deleted on the other', () async {
    final onPhone = await createBudget(phone);
    final onPwa = await createBudget(pwa);
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await pull(from: phone, into: pwa, lastSynced: DateTime(0));

    // Setting March from this period on replaces its one-off change.
    final lastSynced = await nextSecond();
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 130000, PlanChangeScope.fromThisPeriodOn);
    await pull(from: phone, into: pwa, lastSynced: lastSynced);

    expect(await pwa.getGlobalAmount(onPwa, month(2026, 3)), 130000);
    expect(await pwa.getGlobalAmount(onPwa, month(2026, 4)), 130000);
  });

  test('deleting the plan of a budget propagates', () async {
    final onPhone = await createBudget(phone);
    final onPwa = await createBudget(pwa);
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 150000, PlanChangeScope.fromThisPeriodOn);
    await pull(from: phone, into: pwa, lastSynced: DateTime(0));

    final lastSynced = await nextSecond();
    await phone.deletePlanOfBudget('courses');
    await pull(from: phone, into: pwa, lastSynced: lastSynced);

    expect(await pwa.getGlobalAmount(onPwa, month(2026, 3)), 100000);
  });

  test('two concurrent edits of the same change: the latest wins on both',
      () async {
    final onPhone = await createBudget(phone);
    final onPwa = await createBudget(pwa);
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await pull(from: phone, into: pwa, lastSynced: DateTime(0));

    final lastSynced = await nextSecond();
    await pwa.setGlobalAmount(
        onPwa, month(2026, 3), 110000, PlanChangeScope.thisPeriodOnly);
    await nextSecond();
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 120000, PlanChangeScope.thisPeriodOnly);
    // Each device uploads its database before pulling the other's.
    final fromPwa = await syncLogsOf(pwa, lastSynced);
    final fromPhone = await syncLogsOf(phone, lastSynced);
    await phone.processSyncLogs(fromPwa);
    await pwa.processSyncLogs(fromPhone);

    expect(await phone.getGlobalAmount(onPhone, month(2026, 3)), 120000);
    expect(await pwa.getGlobalAmount(onPwa, month(2026, 3)), 120000);
  });

  test('a delete older than the last edit does not remove the change',
      () async {
    final onPhone = await createBudget(phone);
    final onPwa = await createBudget(pwa);
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await pull(from: phone, into: pwa, lastSynced: DateTime(0));

    final lastSynced = await nextSecond();
    await phone.deletePlanOfBudget('courses');
    await nextSecond();
    await pwa.setGlobalAmount(
        onPwa, month(2026, 3), 110000, PlanChangeScope.thisPeriodOnly);
    await pull(from: phone, into: pwa, lastSynced: lastSynced);

    expect(await pwa.getGlobalAmount(onPwa, month(2026, 3)), 110000);
  });

  test('an edit older than a delete does not bring the change back', () async {
    final onPhone = await createBudget(phone);
    final onPwa = await createBudget(pwa);
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await pull(from: phone, into: pwa, lastSynced: DateTime(0));

    final lastSynced = await nextSecond();
    await pwa.setGlobalAmount(
        onPwa, month(2026, 3), 110000, PlanChangeScope.thisPeriodOnly);
    await nextSecond();
    await phone.deletePlanOfBudget('courses');
    final fromPwa = await syncLogsOf(pwa, lastSynced);
    final fromPhone = await syncLogsOf(phone, lastSynced);
    await phone.processSyncLogs(fromPwa);
    await pwa.processSyncLogs(fromPhone);

    expect(await phone.getGlobalAmount(onPhone, month(2026, 3)), 100000);
    expect(await pwa.getGlobalAmount(onPwa, month(2026, 3)), 100000);
  });

  test('a delete relayed by a third device still beats an older edit',
      () async {
    final tablet = openInMemoryDatabase();
    addTearDown(tablet.close);
    final onPhone = await createBudget(phone);
    final onPwa = await createBudget(pwa);
    final onTablet = await createBudget(tablet);
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await pull(from: phone, into: pwa, lastSynced: DateTime(0));
    await pull(from: phone, into: tablet, lastSynced: DateTime(0));

    // The PWA edits offline; the phone deletes later.
    final lastSynced = await nextSecond();
    await pwa.setGlobalAmount(
        onPwa, month(2026, 3), 110000, PlanChangeScope.thisPeriodOnly);
    await nextSecond();
    await phone.deletePlanOfBudget('courses');
    // The tablet syncs with the phone before the PWA's upload lands.
    await pull(from: phone, into: tablet, lastSynced: lastSynced);
    await pull(from: pwa, into: tablet, lastSynced: lastSynced);
    await pull(from: pwa, into: phone, lastSynced: lastSynced);
    await pull(from: phone, into: pwa, lastSynced: lastSynced);

    expect(await phone.getGlobalAmount(onPhone, month(2026, 3)), 100000);
    expect(await pwa.getGlobalAmount(onPwa, month(2026, 3)), 100000);
    expect(await tablet.getGlobalAmount(onTablet, month(2026, 3)), 100000);
  });

  test('two edits in the same second settle on the same value on both',
      () async {
    final onPhone = await createBudget(phone);
    final onPwa = await createBudget(pwa);
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 150000, PlanChangeScope.thisPeriodOnly);
    await pull(from: phone, into: pwa, lastSynced: DateTime(0));

    // Modification times are stored to the second: these two are equal.
    final lastSynced = await nextSecond();
    await phone.setGlobalAmount(
        onPhone, month(2026, 3), 120000, PlanChangeScope.thisPeriodOnly);
    await pwa.setGlobalAmount(
        onPwa, month(2026, 3), 110000, PlanChangeScope.thisPeriodOnly);
    final fromPwa = await syncLogsOf(pwa, lastSynced);
    final fromPhone = await syncLogsOf(phone, lastSynced);
    await phone.processSyncLogs(fromPwa);
    await pwa.processSyncLogs(fromPhone);

    // Ties go to the larger amount.
    expect(await phone.getGlobalAmount(onPhone, month(2026, 3)), 120000);
    expect(await pwa.getGlobalAmount(onPwa, month(2026, 3)), 120000);
  });
}

/// Waits for the next second and returns its start: modification times are
/// stored to the second, so what is written after it counts as later.
Future<DateTime> nextSecond() async {
  final now = DateTime.now();
  final next = DateTime(
      now.year, now.month, now.day, now.hour, now.minute, now.second + 1);
  await Future.delayed(next.difference(now) + const Duration(milliseconds: 5));
  return next;
}

/// Applies to [into] what changed in [from] since [lastSynced], as _syncData
/// does with the plan.
Future<void> pull({
  required FinanceDatabase from,
  required FinanceDatabase into,
  required DateTime lastSynced,
}) async =>
    into.processSyncLogs(await syncLogsOf(from, lastSynced));

/// The plan's sync logs that _syncData reads in [db], the other device's
/// database: new plan entries, then every new delete log.
Future<List<SyncLog>> syncLogsOf(
        FinanceDatabase db, DateTime lastSynced) async =>
    [
      ...await db.getPlanEntrySyncLogs(lastSynced),
      for (final deleteLog in await db.getAllNewDeleteLogs(lastSynced))
        SyncLog(
          deleteLogType: deleteLog.type,
          pk: deleteLog.entryPk,
          transactionDateTime: deleteLog.dateTimeModified,
        ),
    ];
