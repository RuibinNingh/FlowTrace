import 'dart:convert';

import '../../core/money/money.dart';
import '../../domain/attribution/attribution.dart';

Map<String, Object?> ledgerObject(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const DomainError('ledger.invalid_object');
  }
  return value;
}

Map<String, Object?> ledgerCopy(Map<String, Object?> value) =>
    ledgerObject(jsonDecode(jsonEncode(value)));

final class LedgerQuery {
  const LedgerQuery({
    this.bookId,
    this.includeArchived = false,
    this.includeDeleted = false,
    this.includeMovements = false,
  });
  final String? bookId;
  final bool includeArchived;
  final bool includeDeleted;

  /// Also work out [LedgerView.movements]; only the asset page needs them.
  final bool includeMovements;
}

/// One bill's exact effect on one of the user's own accounts.
typedef LedgerMovement = ({String billId, String day, BigInt minor});

/// Everything readable that moved one account. [complete] only when the opening
/// and these movements add up to exactly its balance.
typedef LedgerMovements = ({bool complete, List<LedgerMovement> list});

typedef LedgerBrief = ({
  String? book,
  String? billType,
  String? day,
  String? category,
  String? parent,
});

/// Public display data stays separate from a caller-authorized editing payload.
final class LedgerEntity {
  LedgerEntity({
    required this.id,
    required this.type,
    required this.scopeId,
    required this.revision,
    required Map<String, Object?> payload,
    required Map<String, Object?> projection,
    required this.pending,
    required this.conflicted,
    required this.deleted,
    required this.canEdit,
    required this.effectiveArchived,
    this.edited = false,
    this.editMode = 'full',
    this.issue,
    Map<String, Object?>? editablePayload,
  }) : _payload = jsonEncode(payload),
       _projection = jsonEncode(projection),
       _editable = editablePayload == null ? null : jsonEncode(editablePayload);

  final String id;
  final String type;
  final String scopeId;
  final String revision;
  final bool pending;
  final bool conflicted;
  final bool deleted;
  final bool canEdit;
  final bool effectiveArchived;
  final String? issue;
  final String editMode;

  /// 账单正文是这台设备写的，服务器还没回过新的归属。
  final bool edited;
  final String _payload;
  final String _projection;
  final String? _editable;
  Map<String, Object?> get payload => ledgerObject(jsonDecode(_payload));
  Map<String, Object?> get projection => ledgerObject(jsonDecode(_projection));
  Map<String, Object?>? get editablePayload =>
      _editable == null ? null : ledgerObject(jsonDecode(_editable));

  /// 服务器上次给的“谁付的、谁记的”；旧服务器没有。
  late final BillAttribution? attribution = type == 'bill'
      ? BillAttribution.tryParse(projection['attribution'])
      : null;

  late final String name = switch (payload['name']) {
    final String name => name,
    _ => '',
  };

  /// What sorting, filtering and grouping ask for again and again; [payload]
  /// is decoded once for all of it.
  late final LedgerBrief brief = () {
    final p = payload;
    String? text(String key) => p[key] is String ? p[key] as String : null;
    return (
      book: text('book_id'),
      billType: text('bill_type'),
      day: text('business_date'),
      category: text('category_id'),
      parent: text('parent_id'),
    );
  }();
}

final class LedgerBalance {
  const LedgerBalance({
    required this.status,
    this.value,
    this.confirmed,
    this.issue,
  });
  final String status;
  final Money? value;
  final Money? confirmed;
  final String? issue;
  bool get available => value != null;
}

final class LedgerView {
  LedgerView({
    required this.epoch,
    required this.syncStatus,
    required this.pendingCount,
    required this.writable,
    required List<LedgerEntity> entities,
    required List<LedgerEntity> books,
    required List<LedgerEntity> categories,
    required List<LedgerEntity> tags,
    required List<LedgerEntity> accounts,
    required List<LedgerEntity> bills,
    required Map<String, LedgerBalance> balances,
    required Map<String, String> scopeRoles,
    this.movements = const {},
    this.issue,
  }) : _entities = List.unmodifiable(entities),
       books = List.unmodifiable(books),
       categories = List.unmodifiable(categories),
       tags = List.unmodifiable(tags),
       accounts = List.unmodifiable(accounts),
       bills = List.unmodifiable(bills),
       balances = Map.unmodifiable(balances),
       scopeRoles = Map.unmodifiable(scopeRoles);
  final String? epoch;
  final String syncStatus;
  final int pendingCount;
  final bool writable;
  final String? issue;
  final List<LedgerEntity> _entities;
  final List<LedgerEntity> books;
  final List<LedgerEntity> categories;
  final List<LedgerEntity> tags;
  final List<LedgerEntity> accounts;
  final List<LedgerEntity> bills;
  List<LedgerEntity> get budgets => List.unmodifiable(
    _entities.where((entity) => entity.type == 'budget' && !entity.deleted),
  );

  /// Every live bill, whatever book the query asked for.
  late final List<LedgerEntity> allBills = List.unmodifiable(
    _entities.where((entity) => entity.type == 'bill' && !entity.deleted),
  );

  /// Every live category, archived ones included, whatever the query asked for.
  List<LedgerEntity> get allCategories => List.unmodifiable(
    _entities.where((entity) => entity.type == 'category' && !entity.deleted),
  );

  /// Every live tag, archived ones included, whatever the query asked for.
  List<LedgerEntity> get allTags => List.unmodifiable(
    _entities.where((entity) => entity.type == 'tag' && !entity.deleted),
  );
  final Map<String, LedgerBalance> balances;

  /// By account, the user's own ones only; see [LedgerQuery.includeMovements].
  final Map<String, LedgerMovements> movements;
  final Map<String, String> scopeRoles;
  String? roleFor(String scopeId) => scopeRoles[scopeId];
  bool canCreate(String entityType, String scopeId) =>
      writable &&
      (entityType == 'book'
          ? scopeRoles[scopeId] == 'owner'
          : {'owner', 'editor'}.contains(scopeRoles[scopeId]));

  late final Map<(String, String), LedgerEntity> _byKey = () {
    final result = <(String, String), LedgerEntity>{};
    for (final entity in _entities) {
      result.putIfAbsent((entity.type, entity.id), () => entity);
    }
    return result;
  }();

  LedgerEntity? find(String type, String id) => _byKey[(type, id)];
}

final class LedgerWrite {
  LedgerWrite({
    required this.entityType,
    required this.scopeId,
    required Map<String, Object?> payload,
    this.entityId,
    this.baseRevision,
    this.dependsOn,
    this.action,
  }) : _payload = jsonEncode(payload);
  final String entityType;
  final String scopeId;
  final String? entityId;
  final String? baseRevision;
  final String? dependsOn;
  final String? action;
  final String _payload;
  Map<String, Object?> get payload => ledgerObject(jsonDecode(_payload));
}

final class LedgerDraft {
  LedgerDraft({
    required this.id,
    required this.bookId,
    required Map<String, Object?> payload,
    required Map<String, Object?> ui,
    required this.updatedAt,
  }) : _payload = jsonEncode(payload),
       _ui = jsonEncode(ui);
  final String id;
  final String? bookId;
  final DateTime updatedAt;
  final String _payload;
  final String _ui;
  Map<String, Object?> get payload => ledgerObject(jsonDecode(_payload));
  Map<String, Object?> get ui => ledgerObject(jsonDecode(_ui));
}
