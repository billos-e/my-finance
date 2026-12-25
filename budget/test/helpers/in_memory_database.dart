import 'dart:ffi';

import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/open.dart';

/// Opens the app database on a fresh in-memory SQLite. Close it in tearDown.
FinanceDatabase openInMemoryDatabase() {
  useHostSqlite();
  // Several databases may be open at once across tests; drift warns otherwise.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return FinanceDatabase(NativeDatabase.memory());
}

/// Loads the host's SQLite library; call before any database is opened.
void useHostSqlite() =>
    open.overrideFor(OperatingSystem.linux, _openLinuxSqlite);

// Hosts without the sqlite dev package only ship the versioned runtime library.
DynamicLibrary _openLinuxSqlite() {
  try {
    return DynamicLibrary.open('libsqlite3.so');
  } on ArgumentError {
    return DynamicLibrary.open('libsqlite3.so.0');
  }
}
