import 'package:budget/database/tables.dart';
import 'package:budget/struct/budgetPlan.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/drift.dart';

/// Plan entries of a budget: changes to its montant global (null category)
/// or to a category allocation, on top of the base plan (`Budgets.amount` and
/// `CategoryBudgetLimits`). Read and write them only through
/// database/budgetPlanStore.dart, and budgetPlanImport.dart for the
/// initialisation of a Cashew import; sync goes through
/// database/planEntriesSync.dart. Amounts are in the budget's currency, or
/// percentages for a category of a budget in percent mode.
@DataClassName('PlanEntry')
class PlanEntries extends Table {
  TextColumn get planEntryPk => text().clientDefault(() => uuid.v4())();
  TextColumn get budgetFk => text().references(Budgets, #budgetPk)();
  TextColumn get categoryFk =>
      text().references(Categories, #categoryPk).nullable()();
  IntColumn get kind => intEnum<PlanEntryKind>()();
  // Midnight on the first day of the period the change was made in. Map it
  // to a period with isInPeriod (struct/budgetPlan.dart), never with
  // getBudgetDate, which counts that midnight in the previous period.
  DateTimeColumn get date => dateTime()();
  RealColumn get amount => real().nullable()();
  DateTimeColumn get dateTimeModified =>
      dateTime().clientDefault(() => DateTime.now())();

  @override
  Set<Column> get primaryKey => {planEntryPk};
}
