// Cashew's actions on budgets and categories, kept consistent with the plan
// per période budgétaire: switching between percentages and amounts,
// duplicating a budget, deleting a category. Part of the plan store, so that
// every deletion goes through its _deleteEntries.
part of 'budgetPlanStore.dart';

/// Why switching a budget between percentages and amounts was refused.
/// Nothing is written then.
enum PercentSwitchBlock {
  /// A custom or shared budget whose plan has entries: without periods, they
  /// can't be converted (see [PercentModeLock.locksPercentModeOf]).
  lockedBudget,

  /// In some period, an allocation that is not zero is over a montant global
  /// or a parent allocation of zero: it has no percentage.
  zeroReference,

  /// In some period, a subcategory has an amount while its parent has no
  /// allocation: in percent mode it would have none.
  noParentAllocation,
}

/// A refused switch between percentages and amounts: why, and where to look.
class PercentSwitchRefusal {
  const PercentSwitchRefusal(this.block,
      {this.period, this.categoryName, this.parentName});

  final PercentSwitchBlock block;

  /// The first period that blocks the switch.
  final DateTimeRange? period;

  /// The category whose allocation can't be expressed in the other unit.
  final String? categoryName;

  /// For a subcategory, its parent; null when the montant global blocks.
  final String? parentName;
}

extension BudgetPlanActions on FinanceDatabase {
  /// Switches [budget] between percentages and amounts, changing only the
  /// unit: the prévu of every period, past or future, stays the same, for
  /// the montant global, every allocation and Cashew's limits. Where one
  /// converted value can't hold for every period it covers, because the
  /// montant global or the parent's allocation changes between them, the
  /// switch adds entries at those periods: a ponctuelle for a change in a
  /// single period, a récurrente from the period on otherwise. Amounts are
  /// stored to the cent. Returns null once switched, or why it was refused.
  Future<PercentSwitchRefusal?> switchPercentMode(
      Budget budget, AllWallets allWallets,
      {required bool toAmounts}) {
    return transaction(() async {
      final stored =
          limitBudgetPeriod(await getBudgetInstance(budget.budgetPk));
      final inputs = await _readPlanInputs();
      final entries = inputs.liveEntriesOf(stored.budgetPk);
      if (BudgetPlans(entries).locksPercentModeOf(stored)) {
        return const PercentSwitchRefusal(PercentSwitchBlock.lockedBudget);
      }
      if (stored.isAbsoluteSpendingLimit == toAmounts) return null;
      final _UnitSwitch plan;
      try {
        plan = _UnitSwitch(stored, inputs,
            budgetUsesPlan(stored) ? entries : const [], allWallets,
            toAmounts: toAmounts);
      } on _Refused catch (refused) {
        final parentPk = inputs._parentOf[refused.categoryPk];
        Future<String> nameOf(String pk) async =>
            (await getCategoryInstance(pk)).name;
        return PercentSwitchRefusal(
          refused.block,
          period: refused.period,
          categoryName: await nameOf(refused.categoryPk),
          parentName: parentPk == null || parentPk == refused.categoryPk
              ? null
              : await nameOf(parentPk),
        );
      }
      final now = DateTime.now();
      await updateBatchCategoryLimitsOnly([
        for (final MapEntry(key: limit, value: amount)
            in plan.limitUpdates.entries)
          limit.copyWith(amount: amount, dateTimeModified: Value(now)),
      ]);
      for (final limit in plan.limitDeletes) {
        await deleteCategoryBudgetLimit(limit.categoryLimitPk);
      }
      for (final MapEntry(key: entry, value: amount)
          in plan.entryUpdates.entries) {
        if (amount == entry.amount) continue;
        await (update(planEntries)
              ..where((e) => e.planEntryPk.equals(entry.planEntryPk)))
            .write(PlanEntriesCompanion(
                amount: Value(amount), dateTimeModified: Value(now)));
      }
      for (final added in plan.addedEntries) {
        await into(planEntries).insert(PlanEntriesCompanion.insert(
          budgetFk: stored.budgetPk,
          categoryFk: Value(added.categoryPk),
          kind: added.kind,
          date: added.date,
          amount: Value(added.amount),
          dateTimeModified: Value(now),
        ));
      }
      // Not saveEditedBudget: it keeps the percent mode of a budget with plan.
      await createOrUpdateBudget(
          stored.copyWith(isAbsoluteSpendingLimit: toAmounts));
      return null;
    });
  }

  /// Copies the plan of the budget [from] to the budget [to], as new entries
  /// modified now, so that sync sends them. Entries competing for one period
  /// keep the order of their modification times, so the copy resolves as
  /// the original. Only a recurring budget that is not shared has a plan to
  /// copy.
  Future<void> copyPlanOfBudget(
      {required String from, required String to}) async {
    final source = limitBudgetPeriod(await getBudgetInstance(from));
    if (!budgetUsesPlan(source)) return;
    final entries = await _liveEntries(from);
    // Ponctuelles compete within a period, récurrentes on one date.
    String competition(PlanEntry e) => [
          e.categoryFk,
          e.kind.name,
          e.kind == PlanEntryKind.oneOff
              ? calendarDay(_periodOfDay(source, e.date).start)
              : calendarDay(e.date),
        ].join('|');
    final timesByCompetition = <String, Set<DateTime>>{};
    for (final e in entries) {
      (timesByCompetition[competition(e)] ??= {}).add(e.dateTimeModified);
    }
    // Each time's rank among the distinct times of its competition.
    final ranks = {
      for (final MapEntry(key: competition, value: times)
          in timesByCompetition.entries)
        competition: {
          for (final (rank, time) in (times.toList()..sort()).indexed)
            time: rank,
        },
    };
    // Times are stored to the second.
    final now = DateTime.fromMillisecondsSinceEpoch(
        DateTime.now().millisecondsSinceEpoch ~/ 1000 * 1000);
    await batch((batch) {
      batch.insertAll(planEntries, [
        for (final entry in entries)
          PlanEntriesCompanion.insert(
            budgetFk: to,
            categoryFk: Value(entry.categoryFk),
            kind: entry.kind,
            date: entry.date,
            amount: Value(entry.amount),
            dateTimeModified: Value(now.add(Duration(
                seconds: ranks[competition(entry)]![entry.dateTimeModified]!))),
          ),
      ]);
    });
  }

  /// Deletes the plan entries of [categoryPk] and of its subcategories, in
  /// every budget, when the category is deleted (Cashew deletes its
  /// subcategories with it). A merged category loses its plan, as Cashew
  /// drops its limits: its entries are not moved to the target category.
  Future<void> deletePlanOfCategory(String categoryPk) async {
    final subcategories = await (select(categories)
          ..where((c) => c.mainCategoryPk.equals(categoryPk)))
        .map((c) => c.categoryPk)
        .get();
    final deleted = {categoryPk, ...subcategories};
    await _deleteEntries(await (select(planEntries)
          ..where((e) => e.categoryFk.isIn(deleted)))
        .get());
  }

  // The plan entries of the budget [budgetPk], or of every budget, without
  // those of a deleted category: sync can leave them behind, and they must
  // not lock a budget's settings.
  Future<List<PlanEntry>> _liveEntries([String? budgetPk]) =>
      (select(planEntries)
            ..where((e) =>
                (budgetPk == null
                    ? const Constant(true)
                    : e.budgetFk.equals(budgetPk)) &
                (e.categoryFk.isNull() |
                    existsQuery(select(categories)
                      ..where((c) => c.categoryPk.equalsExp(e.categoryFk))))))
          .get();
}

extension PercentModeLock on BudgetPlans {
  /// Whether the percent mode of [budget] is locked: its plan has entries
  /// but it is a custom or shared budget, whose periods can't convert them.
  bool locksPercentModeOf(Budget budget) =>
      locksSettingsOf(budget) && !budgetUsesPlan(budget);
}

extension on _PlanInputs {
  List<PlanEntry> liveEntriesOf(String budgetPk) => [
        for (final e in _entriesByBudget[budgetPk] ?? const <PlanEntry>[])
          if (e.categoryFk == null || _parentOf.containsKey(e.categoryFk)) e,
      ];
}

class _Refused implements Exception {
  _Refused(this.block, this.categoryPk, this.period);
  final PercentSwitchBlock block;
  final String categoryPk;
  final DateTimeRange period;
}

typedef _AddedEntry = ({
  String categoryPk,
  PlanEntryKind kind,
  DateTime date,
  double? amount,
});

// A run of periods with the same resolution: no entry starts or ends inside.
typedef _Segment = ({
  DateTime? start, // null for the periods before every entry
  DateTimeRange period, // one of its periods
  bool singlePeriod, // a period holding a ponctuelle
});

// The writes that switch a budget's unit while keeping every period's
// prévu, worked out from the plan as it is before the switch. Throws
// [_Refused], for the first period blocking, when a value can't be
// expressed in the other unit.
//
// Entries split time into finitely many segments, each resolving the same
// way. Every allocation is converted segment by segment, with the montant
// global or the parent's allocation of the segment, then laid out again:
// the base limit holds the value before any entry, the category's own
// entries are converted in place, and an entry is added wherever the
// converted value changes with no entry of the category to carry it.
class _UnitSwitch {
  _UnitSwitch(
      this.budget, this.inputs, List<PlanEntry> entries, this.allWallets,
      {required this.toAmounts})
      : _entries = entries {
    _segments = _segmentsOf(entries);
    for (final s in _segments) {
      _allocations.add(inputs.allocations(budget, s.period));
      _globalAmounts.add(BudgetPlans(entries).globalAmount(budget, s.period));
    }
    final categoryPks = {
      for (final l in inputs._limitsByBudget[budget.budgetPk] ?? const [])
        if (inputs._parentOf.containsKey(l.categoryFk)) l.categoryFk,
      ...entries.map((e) => e.categoryFk).whereType<String>(),
    };
    for (final pk in categoryPks) {
      _layOut(pk);
    }
    // The first period that blocks, for the user to know where to look.
    if (_refusals.isNotEmpty) {
      throw _refusals
          .reduce((a, b) => b.period.start.isBefore(a.period.start) ? b : a);
    }
  }

  final Budget budget;
  final _PlanInputs inputs;
  final AllWallets allWallets;
  final bool toAmounts;
  final List<PlanEntry> _entries;

  final Map<CategoryBudgetLimit, double> limitUpdates = {};
  // Limits resolving to no allocation, which only their absence expresses.
  final List<CategoryBudgetLimit> limitDeletes = [];
  final Map<PlanEntry, double?> entryUpdates = {};
  final List<_AddedEntry> addedEntries = [];

  late final List<_Segment> _segments;
  final List<Map<String, PeriodAllocation>> _allocations = [];
  final List<double> _globalAmounts = [];
  final List<_Refused> _refusals = [];

  DateTimeRange _periodAt(DateTime day) => _periodOfDay(budget, day);

  List<_Segment> _segmentsOf(List<PlanEntry> entries) {
    final starts = <DateTime>{};
    final oneOffStarts = <DateTime>{};
    for (final e in entries) {
      final period = _firstPeriodOf(budget, e);
      starts.add(calendarDay(period.start));
      if (e.kind == PlanEntryKind.oneOff) {
        oneOffStarts.add(calendarDay(period.start));
        final end = period.end;
        starts.add(calendarDay(
            _periodAt(DateTime(end.year, end.month, end.day + 1)).start));
      }
    }
    final sorted = starts.toList()..sort();
    // Before every entry, the base plan: from the budget's first period,
    // the one a refusal names, unless an entry comes earlier.
    var before = _periodAt(budget.startDate);
    if (sorted.isNotEmpty &&
        !calendarDay(before.start).isBefore(sorted.first)) {
      final first = sorted.first;
      before = _periodAt(DateTime(first.year, first.month, first.day - 1));
    }
    return [
      (start: null, period: before, singlePeriod: false),
      for (final start in sorted)
        (
          start: start,
          period: _periodAt(start),
          singlePeriod: oneOffStarts.contains(start),
        ),
    ];
  }

  void _layOut(String categoryPk) {
    final oneOffs = <DateTime, List<PlanEntry>>{};
    final recurring = <DateTime, List<PlanEntry>>{};
    for (final e in _entries.where((e) => e.categoryFk == categoryPk)) {
      final start = calendarDay(_firstPeriodOf(budget, e).start);
      (e.kind == PlanEntryKind.oneOff ? oneOffs : recurring)
          .putIfAbsent(start, () => [])
          .add(e);
    }
    final limit = (inputs._limitsByBudget[budget.budgetPk] ?? const [])
        .where((l) => l.categoryFk == categoryPk)
        .firstOrNull;

    // The value carried from one segment to the next by the base limit or
    // the latest récurrente.
    double? carried;
    if (limit != null) {
      carried = _value(categoryPk, 0);
      if (carried == null) {
        limitDeletes.add(limit);
      } else {
        limitUpdates[limit] = _inLimitCurrency(carried, limit);
      }
    }
    // Récurrentes waiting for their first value, from segment [pendingFrom].
    List<PlanEntry>? pending;
    var pendingFrom = 0;
    for (var i = 1; i < _segments.length; i++) {
      final start = _segments[i].start!;
      if (recurring[start] case final starting?) {
        // Overshadowed by ponctuelles until the next récurrente: converted
        // with the period it would apply to, should they be removed.
        if (pending != null) _convertHidden(categoryPk, pending, pendingFrom);
        pending = starting;
        pendingFrom = i;
      }
      if (oneOffs[start] case final own?) {
        final value = _value(categoryPk, i);
        for (final e in own) {
          entryUpdates[e] = value;
        }
        continue;
      }
      final value = _value(categoryPk, i);
      if (pending != null) {
        for (final e in pending) {
          entryUpdates[e] = value;
        }
        pending = null;
        carried = value;
        continue;
      }
      if (value == carried) continue;
      final next = i + 1 < _segments.length ? _segments[i + 1].start : null;
      final transient = _segments[i].singlePeriod &&
          next != null &&
          !recurring.containsKey(next) &&
          !oneOffs.containsKey(next) &&
          _value(categoryPk, i + 1) == carried;
      addedEntries.add((
        categoryPk: categoryPk,
        kind: transient ? PlanEntryKind.oneOff : PlanEntryKind.recurring,
        date: start,
        amount: value,
      ));
      if (!transient) carried = value;
    }
    if (pending != null) _convertHidden(categoryPk, pending, pendingFrom);
  }

  // [_converted], recording a refusal rather than stopping at it, so that
  // the first period blocking among all categories is found.
  double? _value(String categoryPk, int i) {
    try {
      return _converted(categoryPk, i);
    } on _Refused catch (refused) {
      _refusals.add(refused);
      return null;
    }
  }

  // Converts récurrentes of [categoryPk] that resolve in no period, with
  // the reference of segment [i], the first one they would apply to. They
  // decide no prévu today, so they never refuse the switch: where the
  // reference of segment [i] is 0 or none, they convert with the nearest
  // segment where it is not, later first, both ways, so a round trip keeps
  // them. Should the entry hiding them be removed, segment [i] gets what its
  // reference allows (0 or none), as any value would.
  void _convertHidden(String categoryPk, List<PlanEntry> recurring, int i) {
    for (final e in recurring) {
      final planned = e.amount;
      entryUpdates[e] = planned == null
          ? null
          : toAmounts
              ? _hiddenAmount(categoryPk, planned, i)
              : _hiddenPercent(categoryPk, planned, i);
    }
  }

  // [amount] as a percentage of the reference of segment [i], or of the
  // nearest segment where it has one; 0 % if none has.
  double _hiddenPercent(String categoryPk, double amount, int i) {
    for (var d = 0; d < _segments.length; d++) {
      for (final j in {i + d, i - d}) {
        if (j < 0 || j >= _segments.length) continue;
        try {
          return _percentOf(categoryPk, amount, j);
        } on _Refused {
          continue;
        }
      }
    }
    return 0;
  }

  // [percent] as an amount, of the reference of segment [i] or, as for
  // [_hiddenPercent], of the nearest segment where it is not 0 or none, so a
  // round trip keeps it; of segment [i]'s if none is: 0, or none for a
  // subcategory whose parent has no allocation, as resolution gives.
  double? _hiddenAmount(String categoryPk, double percent, int i) {
    double? reference = _referenceOrNull(categoryPk, i);
    for (var d = 0; d < _segments.length; d++) {
      final found = [i + d, i - d]
          .where((j) => j >= 0 && j < _segments.length)
          .map((j) => _referenceOrNull(categoryPk, j))
          .where((r) => r != null && r != 0)
          .firstOrNull;
      if (found != null) {
        reference = found;
        break;
      }
    }
    return reference == null ? null : _toCents(percent * reference / 100);
  }

  // The allocation of [categoryPk] in segment [i], in the other unit.
  double? _converted(String categoryPk, int i) {
    final period = _segments[i].period;
    final raw = resolvePlannedValue(
      entries: _entries.where((e) => e.categoryFk == categoryPk).map(_facts),
      period: _range(period),
      base: (inputs._limitsByBudget[budget.budgetPk] ?? const [])
          .where((l) => l.categoryFk == categoryPk)
          .firstOrNull
          ?.amount,
    ).amount;
    if (raw == null) return null;
    final allocation = _allocations[i][categoryPk];
    // Planned, yet no allocation: in percent mode, a subcategory without
    // parent allocation. In amounts, a null amount keeps it without one.
    if (allocation == null) {
      if (toAmounts) return null;
      throw _refused(PercentSwitchBlock.noParentAllocation, categoryPk, i);
    }
    final amount = _inBudgetCurrency(allocation);
    if (toAmounts) return _toCents(amount);
    return _percentOf(categoryPk, amount, i);
  }

  // [amount], in the budget's currency, as a percentage of the reference of
  // segment [i].
  double _percentOf(String categoryPk, double amount, int i) {
    final reference = _referenceOrNull(categoryPk, i) ??
        (throw _refused(PercentSwitchBlock.noParentAllocation, categoryPk, i));
    if (reference == 0) {
      if (amount == 0) return 0;
      throw _refused(PercentSwitchBlock.zeroReference, categoryPk, i);
    }
    return _cleanPercent(amount * 100 / reference);
  }

  // What an allocation of [categoryPk] in segment [i] is a percentage of:
  // null for a subcategory whose parent has no allocation.
  double? _referenceOrNull(String categoryPk, int i) {
    final parentPk = inputs._parentOf[categoryPk];
    if (parentPk == null || parentPk == categoryPk) return _globalAmounts[i];
    final parent = _allocations[i][parentPk];
    if (parent != null) return _inBudgetCurrency(parent);
    // A shared budget keeps Cashew's percentage of the montant global.
    if (budget.sharedKey != null) return _globalAmounts[i];
    return null;
  }

  _Refused _refused(PercentSwitchBlock block, String categoryPk, int i) =>
      _Refused(block, categoryPk, _segments[i].period);

  double _inBudgetCurrency(PeriodAllocation allocation) =>
      allocation.walletFk == budget.walletFk
          ? allocation.amount
          : allocationToPrimaryCurrency(allWallets, allocation) /
              amountRatioToPrimaryCurrencyGivenPk(allWallets, budget.walletFk);

  // Cashew's limits keep their own currency.
  double _inLimitCurrency(double value, CategoryBudgetLimit limit) =>
      !toAmounts || limit.walletFk == budget.walletFk
          ? value
          : _toCents(value *
              amountRatioToPrimaryCurrencyGivenPk(allWallets, budget.walletFk) /
              amountRatioToPrimaryCurrencyGivenPk(allWallets, limit.walletFk));
}

double _toCents(double amount) => (amount * 100).roundToDouble() / 100;

// Drops floating-point noise (20.000000000000004) while keeping enough
// digits for a round trip to the cent.
double _cleanPercent(double percent) =>
    double.parse(percent.toStringAsPrecision(15));

// The period of [budget] containing [day].
DateTimeRange _periodOfDay(Budget budget, DateTime day) =>
    // Noon: getBudgetDate counts midnight on a first day in the period before.
    _periodOf(budget, DateTime(day.year, day.month, day.day, 12));

// The first period [entry] applies to: a ponctuelle's own; for a récurrente
// dated inside a period, after a change of cycle, the next one.
DateTimeRange _firstPeriodOf(Budget budget, PlanEntry entry) {
  final day = calendarDay(entry.date);
  final period = _periodOfDay(budget, day);
  if (entry.kind == PlanEntryKind.oneOff || calendarDay(period.start) == day) {
    return period;
  }
  final end = period.end;
  return _periodOfDay(budget, DateTime(end.year, end.month, end.day + 1));
}
