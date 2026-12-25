// Sync of the plan entries between devices, with Cashew's mechanism
// (struct/syncClient.dart): _syncData collects the entries modified on the
// other device, processSyncLogs (database/tables.dart) applies them. Plan
// entry deletions are logged by the plan store (database/budgetPlanStore.dart).

import 'package:budget/database/tables.dart';
import 'package:budget/struct/syncClient.dart' show SyncLog;
import 'package:drift/drift.dart';

extension PlanEntriesSync on FinanceDatabase {
  Future<List<PlanEntry>> getAllNewPlanEntries(DateTime lastSynced) => (select(
          planEntries)
        ..where((tbl) => tbl.dateTimeModified.isBiggerOrEqualValue(lastSynced)))
      .get();

  /// The sync logs of the plan entries modified since [lastSynced], read on
  /// the database of the other device.
  Future<List<SyncLog>> getPlanEntrySyncLogs(DateTime lastSynced) async => [
        for (final entry in await getAllNewPlanEntries(lastSynced))
          SyncLog(
            updateLogType: UpdateLogType.PlanEntry,
            pk: entry.planEntryPk,
            itemToUpdate: entry,
            transactionDateTime: entry.dateTimeModified,
          ),
      ];

  /// Adds [syncLog] to [batch] if it is about a plan entry: called by
  /// processSyncLogs for each log it does not handle itself. The latest
  /// modification wins, on every device.
  void applyPlanEntrySyncLog(Batch batch, SyncLog syncLog) {
    if (syncLog.deleteLogType == DeleteLogType.PlanEntry) {
      final deleted = syncLog.transactionDateTime ?? DateTime.now();
      // As for Cashew's tables: a delete older than the entry's last
      // modification does not remove it.
      batch.deleteWhere(
        planEntries,
        (tbl) =>
            tbl.planEntryPk.equals(syncLog.pk) &
            tbl.dateTimeModified.isSmallerThanValue(deleted),
      );
      // Keep the delete here too, so that an older edit pulled later from
      // any device does not bring the entry back (see below). Pulling the
      // same delete again adds nothing.
      batch.insert(
        deleteLogs,
        DeleteLogsCompanion.insert(
          deleteLogPk: Value(
              'plan-entry-${syncLog.pk}-${deleted.millisecondsSinceEpoch}'),
          type: DeleteLogType.PlanEntry,
          entryPk: syncLog.pk,
          dateTimeModified: Value(deleted),
        ),
        mode: InsertMode.insertOrIgnore,
      );
    } else if (syncLog.updateLogType == UpdateLogType.PlanEntry) {
      // Cashew's tables use insertOrReplace, which lets an older entry from
      // the other device overwrite a newer local one: the upsert here only
      // replaces an entry that comes before it.
      final entry = syncLog.itemToUpdate as PlanEntry;
      batch.insert(
        planEntries,
        entry,
        onConflict: DoUpdate<$PlanEntriesTable, PlanEntry>((_) => entry,
            where: (old) => _isBefore(old, entry)),
      );
      // Nor does an entry deleted later than its last modification, here or
      // on a device this one synced with, come back.
      batch.deleteWhere(
        planEntries,
        (tbl) =>
            tbl.planEntryPk.equals(entry.planEntryPk) &
            existsQuery(select(deleteLogs)
              ..where((log) =>
                  log.type.equals(DeleteLogType.PlanEntry.index) &
                  log.entryPk.equals(entry.planEntryPk) &
                  log.dateTimeModified.isBiggerThan(tbl.dateTimeModified))),
      );
    }
  }
}

/// Whether the stored entry [old] comes before [entry]: modified earlier,
/// or, as times are stored to the second, modified in the same second with
/// a smaller amount (no amount first), then kind, then date. Both devices
/// thus keep the same entry. Conflicting entries share their key.
Expression<bool> _isBefore($PlanEntriesTable old, PlanEntry entry) {
  final amount = entry.amount;
  final Expression<bool> amountBefore = amount == null
      ? const Constant(false)
      : old.amount.isNull() | old.amount.isSmallerThanValue(amount);
  final Expression<bool> sameAmount =
      amount == null ? old.amount.isNull() : old.amount.equals(amount);
  final kind = entry.kind.index;
  return old.dateTimeModified.isSmallerThanValue(entry.dateTimeModified) |
      (old.dateTimeModified.equals(entry.dateTimeModified) &
          (amountBefore |
              (sameAmount &
                  (old.kind.isSmallerThanValue(kind) |
                      (old.kind.equals(kind) &
                          old.date.isSmallerThanValue(entry.date))))));
}
