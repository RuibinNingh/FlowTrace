import '../../features/identity/identity_controller.dart';

/// Permissions this client can explain, in display order. The server says
/// which of them it can grant; rules are in contracts/ai-keys-v1.md.
abstract final class AiPermission {
  static const billsRead = 'bills.read',
      assetsRead = 'assets.read',
      billsWrite = 'bills.write',
      catalogWrite = 'catalog.write',
      delete = 'delete',
      assetsWrite = 'assets.write',
      booksManage = 'books.manage',
      membersManage = 'members.manage',
      dataTransfer = 'data.transfer',
      favorsRead = 'favors.read';
  static const all = [
    billsRead,
    assetsRead,
    billsWrite,
    catalogWrite,
    delete,
    assetsWrite,
    booksManage,
    membersManage,
    dataTransfer,
    favorsRead,
  ];

  /// `delete` only covers what one of these may already change.
  static const editing = {billsWrite, catalogWrite, assetsWrite};
}

DateTime _time(Object? value) => DateTime.parse(value as String).toLocal();
Map<String, Object?> _map(Object? value) =>
    (value as Map).cast<String, Object?>();

final class AiKey {
  AiKey.fromJson(Map<String, Object?> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      hint = json['hint'] as String,
      permissions = {...(json['permissions'] as List).cast<String>()},
      allBooks = json['all_books'] as bool,
      bookIds = (json['book_ids'] as List).cast<String>(),
      status = json['status'] as String,
      expiresAt = _time(json['expires_at']),
      lastUsedAt = json['last_used_at'] == null
          ? null
          : _time(json['last_used_at']);
  final String id, name, hint, status;
  final Set<String> permissions;
  final bool allBooks;
  final List<String> bookIds;
  final DateTime expiresAt;
  final DateTime? lastUsedAt;
  bool get active => status == 'active';
}

final class AiChangeItem {
  AiChangeItem.fromJson(Map<String, Object?> json)
    : index = json['index'] as int,
      type = json['type'] as String,
      action = json['action'] as String,
      bookId = json['book_id'] as String?,
      label = _map(json['label']),
      undone = json['undone'] as bool;
  final int index;
  final String type, action;
  final String? bookId;

  /// name, date, type, count, amount and currency; most may be missing.
  final Map<String, Object?> label;
  final bool undone;
}

final class AiChange {
  AiChange.fromJson(Map<String, Object?> json)
    : id = json['id'] as String,
      keyName = json['key_name'] as String,
      tool = json['tool'] as String,
      createdAt = _time(json['created_at']),
      undoUntil = _time(json['undo_until']),
      canUndo = json['can_undo'] as bool,
      itemCount = json['item_count'] as int,
      undoneCount = json['undone_count'] as int,
      items = [
        for (final item in json['items'] as List)
          AiChangeItem.fromJson(_map(item)),
      ];
  final String id, keyName, tool;
  final DateTime createdAt, undoUntil;
  final bool canUndo;
  final int itemCount, undoneCount;
  final List<AiChangeItem> items;
}

/// One item of an undo; [message] says why it was left as it is.
typedef AiUndoItem = ({
  int index,
  bool undone,
  String? message,
  int lostImages,
});

/// Keys and the log of what they changed. Everything is online only: a key is
/// never written to this device.
final class AiAccess {
  AiAccess(this.identity) : _space = identity.accountSpace?.id;
  final IdentityController identity;
  final String? _space;

  Uri get address => identity.server!.resolve('/mcp');

  Future<Map<String, Object?>> _send(
    String method,
    String path, {
    Map<String, Object?>? body,
    Duration? timeout,
  }) => identity.authorizedRequest(
    method,
    path,
    body: body,
    responseTimeout: timeout,
    expectedSpaceId: _space,
  );

  Future<({List<AiKey> keys, List<String> grantable})> keys() async {
    final data = await _send('GET', '/ai-keys');
    final offered = {...(data['available_permissions'] as List).cast<String>()};
    return (
      keys: [
        for (final item in data['items'] as List) AiKey.fromJson(_map(item)),
      ],
      grantable: AiPermission.all.where(offered.contains).toList(),
    );
  }

  /// The secret is only in this one answer.
  Future<({String secret, AiKey key})> create({
    required String name,
    required Set<String> permissions,
    required bool allBooks,
    required Iterable<String> bookIds,
    required int days,
    String? password,
  }) async {
    final data = await _send(
      'POST',
      '/ai-keys',
      body: {
        'name': name,
        'permissions': AiPermission.all.where(permissions.contains).toList(),
        'all_books': allBooks,
        'book_ids': allBooks ? const <String>[] : bookIds.toList(),
        'days': days,
        'password': ?password,
      },
    );
    return (
      secret: data['key'] as String,
      key: AiKey.fromJson(_map(data['item'])),
    );
  }

  Future<void> revoke(String id) => _send('DELETE', '/ai-keys/$id');

  Future<({List<AiChange> changes, int? next})> changes({
    int offset = 0,
  }) async {
    final data = await _send('GET', '/ai-changes?offset=$offset&limit=20');
    return (
      changes: [
        for (final item in data['changes'] as List)
          AiChange.fromJson(_map(item)),
      ],
      next: data['next_offset'] as int?,
    );
  }

  Future<AiChange> change(String id) async =>
      AiChange.fromJson(await _send('GET', '/ai-changes/$id'));

  /// Safe to repeat: what is already undone stays undone.
  Future<({bool undone, List<AiUndoItem> items})> undo(String id) async {
    final data = await _send(
      'POST',
      '/ai-changes/$id/undo',
      timeout: const Duration(seconds: 40),
    );
    return (
      undone: data['undone'] as bool,
      items: [
        for (final item in (data['results'] as List).map(_map))
          (
            index: item['index'] as int,
            undone: item['status'] == 'undone',
            message: item['error'] == null
                ? null
                : _map(item['error'])['message'] as String?,
            lostImages: item['lost_images'] as int? ?? 0,
          ),
      ],
    );
  }
}
