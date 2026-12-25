// GENERATED CODE, DO NOT EDIT BY HAND.
// ignore_for_file: type=lint
//@dart=2.12
import 'package:drift/drift.dart';
import 'package:drift/internal/migrations.dart';
import 'schema_v46.dart' as v46;
import 'schema_v47.dart' as v47;

class GeneratedHelper implements SchemaInstantiationHelper {
  @override
  GeneratedDatabase databaseForVersion(QueryExecutor db, int version) {
    switch (version) {
      case 46:
        return v46.DatabaseAtV46(db);
      case 47:
        return v47.DatabaseAtV47(db);
      default:
        throw MissingSchemaException(version, const {46, 47});
    }
  }
}
