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
  /// processSyncLogs for each log it does not handle itself.
  void applyPlanEntrySyncLog(Batch batch, SyncLog syncLog) {
    if (syncLog.deleteLogType == DeleteLogType.PlanEntry) {
      // As for Cashew's tables: a delete older than the entry's last
      // modification does not remove it.
      batch.deleteWhere(
        planEntries,
        (tbl) =>
            tbl.planEntryPk.equals(syncLog.pk) &
            tbl.dateTimeModified.isSmallerThanValue(
                syncLog.transactionDateTime ?? DateTime.now()),
      );
    } else if (syncLog.updateLogType == UpdateLogType.PlanEntry) {
      // The latest modification wins. Cashew's tables use insertOrReplace,
      // which lets an older entry from the other device overwrite a newer
      // local one: the upsert here only replaces an older entry.
      final entry = syncLog.itemToUpdate as PlanEntry;
      batch.insert(
        planEntries,
        entry,
        onConflict: DoUpdate<$PlanEntriesTable, PlanEntry>((_) => entry,
            where: (old) => old.dateTimeModified
                .isSmallerThanValue(entry.dateTimeModified)),
      );
      // Nor does an entry deleted here later than its last modification
      // come back.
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
