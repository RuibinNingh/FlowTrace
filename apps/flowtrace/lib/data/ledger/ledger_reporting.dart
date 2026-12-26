import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/config/data_space.dart';
import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../domain/reporting/reporting.dart';
import '../local/app_database.dart';
import '../local/local_repository.dart';
import '../sync/tombstone_proof.dart';
import 'ledger_models.dart';
import 'ledger_projection.dart';

export '../../domain/reporting/reporting.dart'
    show ReportExpense, ReportQuery, ReportResult, ReportTotals;

const _receiptTypes = {'refund', 'reimbursement'};

/// One report of several read together. With [category], only what was spent in
/// that category and those below it counts, by the same rules; it has no budget.
typedef ReportRequest = ({ReportQuery query, String? category});

/// Reports the current authorized local intent, without fetching or valuing FX.
final class LedgerReportingService {
  LedgerReportingService(this.repository);
  final LocalRepository repository;
  AppDatabase get _db => repository.database;

  Future<ReportResult> read(
    DataSpace space,
    ReportQuery query, {
    String? budgetId,
  }) => _db.readSnapshot(() async {
    try {
      final reading = LedgerReading._(await _load(space));
      return _LocalReport(reading, query, budgetId).build();
    } on DomainError catch (error) {
      return ReportResult.unavailable(query, [error.code]);
    } on FormatException {
      return ReportResult.unavailable(query, ['report.invalid_data']);
    } on TypeError {
      return ReportResult.unavailable(query, ['report.invalid_data']);
    }
  });

  /// Several reports from one reading of the ledger, in the order asked.
  Future<List<ReportResult>> readAll(
    DataSpace space,
    List<ReportRequest> requests,
  ) async => (await _read(space)).reports(requests);

  Future<LedgerReading> _read(DataSpace space) =>
      _db.readSnapshot(() async => LedgerReading._(await _load(space)));

  /// The ledger as it is now and after every change. Another month or category
  /// is reported from the latest reading without going to the database again.
  Stream<LedgerReading> watchReading(DataSpace space) =>
      _changes().asyncMap((_) => _read(space));

  Stream<ReportResult> watch(
    DataSpace space,
    ReportQuery query, {
    String? budgetId,
  }) => _changes().asyncMap((_) => read(space, query, budgetId: budgetId));

  Stream<void> _changes() => _db
      .customSelect(
        'SELECT 1',
        readsFrom: {
          _db.localEntities,
          _db.serverShadows,
          _db.pendingOperations,
          _db.syncStates,
          _db.appSettings,
        },
      )
      .watch();

  Future<LedgerProjection> _load(DataSpace space) async {
    final entities = await (_db.select(
      _db.localEntities,
    )..where((t) => t.spaceId.equals(space.id))).get();
    final shadows = await (_db.select(
      _db.serverShadows,
    )..where((t) => t.spaceId.equals(space.id))).get();
    final operations =
        await (_db.select(_db.pendingOperations)
              ..where((t) => t.spaceId.equals(space.id))
              ..orderBy([(t) => OrderingTerm.asc(t.sequence)]))
            .get();
    final state = await (_db.select(
      _db.syncStates,
    )..where((t) => t.spaceId.equals(space.id))).getSingleOrNull();
    final settings =
        await (_db.select(_db.appSettings)..where(
              (t) =>
                  t.key.equals('sync.scope-details.${space.id}') |
                  t.key.like('ledger.postings.v1.${space.id}.%') |
                  t.key.like('${tombstoneProofPrefix(space)}%'),
            ))
            .get();
    return LedgerProjection(
      space,
      LedgerRows(
        entities: entities,
        shadows: shadows,
        operations: operations,
        syncState: state,
        settings: {for (final row in settings) row.key: row.value},
      ),
    );
  }
}

/// One consistent reading of the ledger that any number of reports can use.
final class LedgerReading {
  LedgerReading._(this._projection);
  final LedgerProjection _projection;
  late final LedgerView _view = _projection.view(
    const LedgerQuery(includeArchived: true, includeDeleted: true),
  );
  final _periods = <Object, _LocalReport>{};
  final _confirmed = <String, _Confirmed?>{};
  final _whole = <Object, ReportResult>{};

  /// What the server last said about a bill. Every book and every period asks
  /// about all bills, so each is only decoded once.
  _Confirmed? _canonical(StoredEntity row) => _confirmed.putIfAbsent(
    row.entityId,
    () {
      final shadow = _projection.shadow(row.scopeId, 'bill', row.entityId);
      if (shadow == null || shadow.deleted) return null;
      final data = ledgerObject(jsonDecode(shadow.dataJson));
      if (data['projection_kind'] != 'bill_public') return null;
      final payload = normalizeLedgerPayload('bill', data);
      return (
        type: payload['bill_type'],
        money: payload['money'],
        remaining: data['remaining_allocatable_minor'],
        hidden: data['hidden_allocation_count'],
        receipt: _receiptTypes.contains(payload['bill_type']) ? payload : null,
      );
    },
  );

  /// What refunds and reimbursements leave of every bill is the same for each
  /// category of a period, so it is only worked out once.
  _LocalReport _period(ReportQuery query) => _periods.putIfAbsent((
    query.bookId,
    query.reportCurrency,
    query.reportScale,
    query.startDate,
    query.endDateExclusive,
  ), () => _LocalReport(this, query, null));

  /// What the expense of this period is made of, bill by bill; it adds up to
  /// the report of the same period. Null when that report is not available.
  /// Bills that [counts] turns down add nothing, see [report].
  List<ReportExpense>? expenses(
    ReportQuery query, {
    bool Function(LedgerEntity bill)? counts,
  }) {
    final parts = <ReportExpense>[];
    try {
      return _period(query).build(counts: counts, expenses: parts).available
          ? parts
          : null;
    } on DomainError {
      return null;
    } on FormatException {
      return null;
    } on TypeError {
      return null;
    }
  }

  /// The reports in the order asked.
  List<ReportResult> reports(List<ReportRequest> requests) => [
    for (final (:query, :category) in requests)
      report(query, categories: category == null ? null : {category}),
  ];

  /// One report. With [categories], only what was spent in them and below them
  /// counts. Bills that [counts] turns down stay out of every sum, by the same
  /// rules as a bill the user left out of the statistics.
  ReportResult report(
    ReportQuery query, {
    Set<String>? categories,
    bool Function(LedgerEntity bill)? counts,
  }) {
    try {
      final period = _period(query);
      if (categories != null) {
        return period.build(categories: categories, counts: counts);
      }
      // Looking at other books only adds up again what each came to.
      return _whole[(period, counts)] ??= period.build(counts: counts);
    } on DomainError catch (error) {
      return ReportResult.unavailable(query, [error.code]);
    } on FormatException {
      return ReportResult.unavailable(query, ['report.invalid_data']);
    } on TypeError {
      return ReportResult.unavailable(query, ['report.invalid_data']);
    }
  }
}

/// The few things reports need of a confirmed bill; keeping whole bills would
/// hold the ledger in memory twice.
typedef _Confirmed = ({
  Object? type,
  Object? money,
  Object? remaining,
  Object? hidden,
  Map<String, Object?>? receipt,
});

final class _LocalReport {
  _LocalReport(this.reading, this.query, this.budgetId);
  final LedgerReading reading;
  LedgerProjection get projection => reading._projection;
  final ReportQuery query;
  final String? budgetId;
  LedgerView get view => reading._view;
  // Set again when a preparation that failed is asked for once more.
  late Map<String, LedgerEntity> bills;
  late Set<String> sources;

  bool _inPeriod(Map<String, Object?> payload) {
    final day = payload['business_date'];
    if (day is! String) throw const DomainError('report.invalid_data');
    return day.compareTo(query.startDate) >= 0 &&
        day.compareTo(query.endDateExclusive) < 0;
  }

  bool _needsRemaining(Map<String, Object?> payload) {
    final flags = ledgerObject(payload['flags']);
    return payload['bill_type'] == 'expense' &&
        _inPeriod(payload) &&
        !(flags['exclude_from_statistics'] == true &&
            flags['exclude_from_budget'] == true);
  }

  late final _ready = _prepare();

  ReportResult build({
    Set<String>? categories,
    bool Function(LedgerEntity bill)? counts,
    List<ReportExpense>? expenses,
  }) {
    final (bills: all, :parents) = _ready;
    return buildReport(
      categories == null && counts == null
          ? all
          : [
              for (final bill in all)
                if (bills[bill.id]! case final entity)
                  ReportBill(
                    id: bill.id,
                    payload: _only(
                      categories,
                      counts == null || counts(entity),
                      entity.payload,
                      parents,
                    ),
                    remainingAllocatableMinor: bill.remainingAllocatableMinor,
                    hiddenAllocationCount: bill.hiddenAllocationCount,
                  ),
            ],
      query,
      categoryParents: parents,
      // A budget is about everything spent in the book.
      budget: categories == null && counts == null ? _budget() : null,
      expenses: expenses,
    );
  }

  ({List<ReportBill> bills, Map<String, String?> parents}) _prepare() {
    if (!projection.space.verified ||
        projection.rows.syncState == null ||
        projection.rows.syncState!.status != 'active') {
      throw const DomainError('report.sync_unavailable');
    }
    final book = projection.local[query.bookId];
    if (book == null ||
        book.entityType != 'book' ||
        book.deleted ||
        projection.revoked.contains(query.bookId) ||
        !{
          'owner',
          'editor',
          'viewer',
        }.contains(projection.roles[query.bookId])) {
      throw const DomainError('report.scope_unavailable');
    }
    final bookPayload = projection.payloads[query.bookId]!;
    if (bookPayload['currency'] != query.reportCurrency ||
        currencyScales[query.reportCurrency] != query.reportScale) {
      throw const DomainError('money.currency_mismatch');
    }
    for (final row in projection.rows.entities) {
      if (row.scopeId == query.bookId &&
          !row.deleted &&
          {'bill', 'category', 'budget'}.contains(row.entityType) &&
          !projection.local.containsKey(row.entityId)) {
        throw const DomainError('report.invalid_data');
      }
    }
    for (final row in projection.local.values) {
      if ((row.scopeId == query.bookId || row.entityId == query.bookId) &&
          {'book', 'category', 'bill', 'budget'}.contains(row.entityType) &&
          projection
              .operations(row.entityId)
              .any((op) => {'rejected', 'blocked'}.contains(op.state))) {
        throw const DomainError('report.local_conflict');
      }
    }
    bills = {
      for (final entity in view.bills)
        if (entity.scopeId == query.bookId && !entity.deleted)
          entity.id: entity,
    };
    sources = {
      for (final bill in bills.values)
        if (_needsRemaining(bill.payload)) bill.id,
    };
    final deltas = _allocationDeltas();
    final parents = _parents();
    final reports = <ReportBill>[];
    for (final bill in bills.values) {
      String? remaining;
      if (sources.contains(bill.id)) {
        remaining = _remaining(bill, deltas[bill.id] ?? BigInt.zero);
      }
      reports.add(
        ReportBill(
          id: bill.id,
          payload: bill.payload,
          remainingAllocatableMinor: remaining,
          // Canonical remaining plus proven local deltas also supports hidden
          // foreign receipts. It does not prove their detailed split.
          hiddenAllocationCount:
              bill.projection['hidden_allocation_count'] as int? ?? 0,
        ),
      );
    }
    return (bills: reports, parents: parents);
  }

  /// Everything outside [roots], and all of a bill that does not count, is left
  /// out through the ordinary flags, so that refunds still reduce the expense
  /// they belong to.
  static Map<String, Object?> _only(
    Set<String>? roots,
    bool counts,
    Map<String, Object?> payload,
    Map<String, String?> parents,
  ) {
    const out = {'exclude_from_statistics': true, 'exclude_from_budget': true};
    if (counts && roots == null) return payload;
    bool inside(Object? id) {
      if (!counts) return false;
      if (roots == null) return true;
      if (id is! String) return roots.contains(uncategorizedReportCategory);
      final seen = <String>{};
      for (String? at = id; at != null && seen.add(at); at = parents[at]) {
        if (roots.contains(at)) return true;
      }
      return false;
    }

    final fee = payload['fee'];
    return {
      ...payload,
      if (payload['bill_type'] != 'expense' || !inside(payload['category_id']))
        'flags': out,
      if (fee is Map)
        'fee': {
          ...fee.cast<String, Object?>(),
          'flags': inside(fee['category_id'])
              ? fee['flags'] ?? payload['flags'] ?? const <String, Object?>{}
              : out,
        },
    };
  }

  Map<String, String?> _parents() {
    final categories = {
      for (final entity in view.categories)
        if (entity.scopeId == query.bookId && !entity.deleted)
          entity.id: entity,
    };
    final result = <String, String?>{};
    for (final category in categories.values) {
      final parent = category.payload['parent_id'] as String?;
      if (parent != null && !categories.containsKey(parent)) {
        throw const DomainError('report.invalid_data');
      }
      result[category.id] = parent;
    }
    void check(Object? id) {
      if (id != null && (id is! String || !categories.containsKey(id))) {
        throw const DomainError('report.invalid_data');
      }
    }

    for (final bill in bills.values) {
      final payload = bill.payload;
      check(payload['category_id']);
      if (payload['fee'] != null) {
        check(ledgerObject(payload['fee'])['category_id']);
      }
    }
    return result;
  }

  ReportBudget? _budget() {
    final candidates = view.budgets.where((entity) {
      if (entity.scopeId != query.bookId) return false;
      if (budgetId != null) return entity.id == budgetId;
      final data = entity.payload;
      return data['period_start'] == query.startDate &&
          data['period_end_exclusive'] == query.endDateExclusive;
    }).toList();
    if (budgetId != null && candidates.isEmpty) {
      throw const DomainError('report.budget_unavailable');
    }
    if (candidates.length > 1) {
      throw const DomainError('report.budget_ambiguous');
    }
    if (candidates.isEmpty) return null;
    final selected = candidates.single;
    if (selected.conflicted) {
      throw const DomainError('report.local_conflict');
    }
    final payload = selected.payload;
    String amount(Object? raw) {
      final money = Money.fromJson(raw);
      if (money.minor.isNegative ||
          money.currency != query.reportCurrency ||
          money.currencyScale != query.reportScale) {
        throw const DomainError('budget.currency_mismatch');
      }
      return money.minor.toString();
    }

    final categories = <String, String>{};
    for (final raw in payload['categories'] as List) {
      final row = ledgerObject(raw), id = row['category_id'] as String;
      if (categories.containsKey(id) ||
          !view.categories.any(
            (entity) =>
                entity.id == id &&
                entity.scopeId == query.bookId &&
                !entity.deleted &&
                entity.payload['kind'] == 'expense',
          )) {
        throw const DomainError('report.invalid_data');
      }
      categories[id] = amount(row['limit']);
    }
    return ReportBudget(
      startDate: payload['period_start'] as String,
      endDateExclusive: payload['period_end_exclusive'] as String,
      totalLimitMinor: payload['total'] == null
          ? null
          : amount(payload['total']),
      categoryLimits: categories,
    );
  }

  Map<String, BigInt> _allocations(Map<String, Object?>? payload) {
    if (payload == null || !_receiptTypes.contains(payload['bill_type'])) {
      return {};
    }
    final values = <String, BigInt>{};
    for (final raw in payload['allocations'] as List? ?? []) {
      final row = ledgerObject(raw), source = row['source_bill_id'] as String;
      if (!sources.contains(source)) continue;
      if (values.containsKey(source)) {
        throw const DomainError('report.duplicate_allocation');
      }
      values[source] = parseMinor(row['source_amount_minor'], positive: true);
    }
    return values;
  }

  Map<String, BigInt> _allocationDeltas() {
    if (sources.isEmpty) return {};
    final deltas = <String, BigInt>{};
    for (final row in projection.local.values) {
      if (row.entityType != 'bill' ||
          !{
            'owner',
            'editor',
            'viewer',
          }.contains(projection.roles[row.scopeId])) {
        continue;
      }
      final operations = projection.operations(row.entityId);
      final pending = operations.any(
        (op) => mutableIntentStates.contains(op.state),
      );
      final current = row.deleted ? null : projection.payloads[row.entityId];
      final canonical = reading._canonical(row);
      final before = _allocations(canonical?.receipt);
      final after = _allocations(current);
      final shadow = projection.shadow(row.scopeId, 'bill', row.entityId);
      final bases = <Map<String, Object?>>[
        for (final op in operations)
          if (op.baseDataJson != null)
            ledgerObject(jsonDecode(op.baseDataJson!)),
      ];
      final baseAffected = bases.any(
        (base) => _allocations(normalizeLedgerPayload('bill', base)).isNotEmpty,
      );
      final foreignHidden =
          row.scopeId != query.bookId &&
          [
            canonical?.hidden,
            for (final base in bases) base['hidden_allocation_count'],
          ].any((hidden) => (hidden as int? ?? 0) > 0);
      final hiddenPreserved =
          current?['preserve_hidden_financial_links'] == true;
      if (pending && foreignHidden && !hiddenPreserved) {
        throw const DomainError('report.allocations_incomplete');
      }
      if (before.isEmpty && after.isEmpty && !baseAffected) continue;
      if (operations.any((op) => {'rejected', 'blocked'}.contains(op.state)) ||
          pending && projection.roles[row.scopeId] == 'viewer') {
        throw const DomainError('report.local_conflict');
      }
      if (canonical == null && shadow != null && !shadow.deleted) {
        // An ACK freezes the submitted body but lacks derived source remaining.
        // Until canonical changes arrive there is no shared financial cut.
        throw const DomainError('report.allocation_stale');
      }
      if (canonical == null && shadow == null && !_newCreate(operations)) {
        throw const DomainError('report.allocations_incomplete');
      }
      for (final id in {...before.keys, ...after.keys}) {
        deltas[id] =
            (deltas[id] ?? BigInt.zero) +
            (after[id] ?? BigInt.zero) -
            (before[id] ?? BigInt.zero);
      }
    }
    return deltas;
  }

  bool _newCreate(List<StoredOperation> operations) => operations.any((op) {
    if (!{'queued', 'sending', 'retry'}.contains(op.state)) return false;
    final body = ledgerObject(jsonDecode(op.operationJson));
    return body['action'] == 'create' && body['base_revision'] == '0';
  });

  String _remaining(LedgerEntity bill, BigInt delta) {
    final row = projection.local[bill.id]!,
        current = Money.fromJson(bill.payload['money'], positive: true),
        canonical = reading._canonical(row),
        shadow = projection.shadow(row.scopeId, 'bill', row.entityId);
    BigInt allocated;
    if (canonical != null) {
      if (canonical.type != 'expense') {
        allocated = BigInt.zero;
      } else {
        final old = Money.fromJson(canonical.money, positive: true),
            raw = canonical.remaining;
        if (raw == null) {
          throw const DomainError('report.allocations_incomplete');
        }
        final remaining = parseMinor(raw);
        if (remaining.isNegative || remaining > old.minor) {
          throw const DomainError('report.allocation_stale');
        }
        allocated = old.minor - remaining;
        if (allocated != BigInt.zero &&
            (old.currency != current.currency ||
                old.currencyScale != current.currencyScale)) {
          throw const DomainError('money.currency_mismatch');
        }
      }
    } else if (shadow == null &&
        bill.revision == '0' &&
        _newCreate(projection.operations(bill.id))) {
      allocated = BigInt.zero;
    } else {
      throw const DomainError('report.allocations_incomplete');
    }
    allocated += delta;
    if (allocated.isNegative || allocated > current.minor) {
      throw const DomainError('report.allocation_stale');
    }
    return checkedMinor(current.minor - allocated).toString();
  }
}
