import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations.dart';
// drift_dev keeps its schema comparison private; this is the one
// SchemaVerifier.migrateAndValidate uses.
// ignore: implementation_imports
import 'package:drift_dev/src/services/schema/find_differences.dart';
// ignore: implementation_imports
import 'package:drift_dev/src/services/schema/verifier_common.dart';

/// Opens [db], which runs its migration, then checks its schema against the
/// generated schema [version], like [SchemaVerifier.migrateAndValidate].
///
/// Columns declared with `Constant(DateTime.now())` store the time the table
/// was created as their default, so the two schemas differ whenever their
/// creation crosses a second. Any default between [since] and now is made
/// equal on both sides before comparing; everything else is compared as is.
Future<void> migrateAndValidateIgnoringNowDefaults(
  SchemaVerifier verifier,
  GeneratedDatabase db,
  int version, {
  required DateTime since,
}) async {
  if (db.schemaVersion != version) {
    throw ArgumentError('The database is at schema ${db.schemaVersion}, '
        'not $version');
  }
  final reference = await verifier.schemaAt(version);
  final referenceRows = reference.rawDatabase
      .select('SELECT name, sql FROM sqlite_master')
      .map((row) => (row['name'] as String, row['sql'] as String?))
      .toList();
  reference.rawDatabase.dispose();
  final actualRows = [
    for (final row
        in await db.customSelect('SELECT name, sql FROM sqlite_master').get())
      (row.read<String>('name'), row.readNullable<String>('sql')),
  ];

  final first = since.millisecondsSinceEpoch ~/ 1000;
  final last = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final virtualTables = [
    for (final table in db.allTables)
      if (table is VirtualTableInfo) table.entityName,
  ];
  List<Input> inputs(List<(String, String?)> rows) => [
        for (final (name, sql) in rows)
          if (sql != null && !isInternalElement(name, virtualTables))
            Input(
              name,
              sql.replaceAllMapped(RegExp(r'DEFAULT (\d+)'), (match) {
                final value = int.parse(match[1]!);
                return value >= first && value <= last
                    ? 'DEFAULT $first'
                    : match[0]!;
              }),
            ),
      ];

  final result =
      FindSchemaDifferences(inputs(referenceRows), inputs(actualRows), false)
          .compare();
  if (!result.noChanges) throw SchemaMismatch(result.describe());
}
