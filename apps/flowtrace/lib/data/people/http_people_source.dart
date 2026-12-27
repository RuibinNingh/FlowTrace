import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../core/network/api_failure.dart';
import '../../domain/attribution/attribution.dart';
import '../../features/identity/identity_controller.dart';
import 'people_models.dart';
import 'people_source.dart';

/// 正式的人员信息来源，都走已登录的请求。
final class HttpPeopleSource implements PeopleSource {
  HttpPeopleSource(this.identity);
  final IdentityController identity;
  String? _space;

  @override
  Set<String>? get features => identity.serverIdentity?.capabilities;

  @override
  void bind(DataSpace space) => _space = space.id;

  Future<Map<String, Object?>> _send(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) => _read(
    () => identity.authorizedRequest(
      method,
      path,
      body: body,
      expectedSpaceId: _space,
    ),
  );

  /// 回答的样子不对时和其他失败一样处理。
  static Future<T> _read<T>(FutureOr<T> Function() work) async {
    try {
      return await work();
    } on ApiFailure {
      rethrow;
    } on Object {
      throw const ApiFailure('invalid_response', '服务器返回了无法识别的响应。');
    }
  }

  static List<Map<String, Object?>> _items(Object? raw) => [
    for (final item in raw! as List) (item as Map).cast<String, Object?>(),
  ];
  static DateTime _time(Object? raw) => DateTime.parse(raw! as String);
  static String _op() => const Uuid().v4();
  static Uint8List? _photo(Object? raw) =>
      raw is String ? base64Decode(raw) : null;

  /// 一页一页取到底。
  Future<List<Map<String, Object?>>> _pages(String path) async {
    final all = <Map<String, Object?>>[];
    String? after;
    do {
      final page = await _send(
        'GET',
        '$path?limit=1000${after == null ? '' : '&after=$after'}',
      );
      final next = await _read(() {
        all.addAll(_items(page['items']));
        return page['next'] as String?;
      });
      if (next != null && next == after) break;
      after = next;
    } while (after != null);
    return all;
  }

  @override
  Future<PeopleSnapshot?> people({String? after}) async {
    final data = await _send(
      'GET',
      '/people${after == null ? '' : '?after=$after'}',
    );
    return _read(
      () => data['changed'] == false ? null : PeopleSnapshot.fromJson(data),
    );
  }

  // ---------------------------------------------------------------- 我的资料

  Future<MyProfile> _me(Map<String, Object?> data) =>
      _read(() => MyProfile.fromJson(data));

  @override
  Future<MyProfile> profile() async => _me(await _send('GET', '/users/me'));

  @override
  Future<MyProfile> rename(String? displayName) async =>
      _me(await _send('PATCH', '/users/me', {'display_name': displayName}));

  @override
  Future<MyProfile> setAvatar(Uint8List image) async => _me(
    await _read(
      () => identity.authorizedRequest(
        'PUT',
        '/users/me/avatar',
        bodyBytes: image,
        contentType: _kind(image),
        responseTimeout: const Duration(seconds: 30),
        expectedSpaceId: _space,
      ),
    ),
  );

  static String _kind(Uint8List image) {
    bool starts(List<int> mark, [int from = 0]) =>
        image.length >= from + mark.length &&
        Iterable<int>.generate(
          mark.length,
        ).every((i) => image[from + i] == mark[i]);
    if (starts(const [0x89, 0x50, 0x4e, 0x47])) return 'image/png';
    if (starts(ascii.encode('WEBP'), 8)) return 'image/webp';
    return 'image/jpeg';
  }

  @override
  Future<MyProfile> removeAvatar() async {
    await _send('DELETE', '/users/me/avatar');
    return profile();
  }

  @override
  Future<Uint8List?> avatar(String userId) async {
    try {
      return await identity.authorizedDownload(
        '/users/$userId/avatar',
        maxBytes: 64 * 1024,
        expectedSpaceId: _space,
      );
    } on ApiFailure catch (failure) {
      if (failure.status == 404) return null;
      rethrow;
    }
  }

  @override
  Future<int> changePassword({
    required String now,
    required String next,
    bool stopAi = false,
  }) async {
    final data = await _send('POST', '/users/me/password', {
      'current_password': now,
      'new_password': next,
      'stop_ai_keys': stopAi,
    });
    return _read(() => data['active_ai_keys']! as int);
  }

  @override
  Future<ClosePreview> closing() async {
    final data = await _send('GET', '/users/me/close');
    return _read(
      () => (
        books: [
          for (final row in _items(data['books']))
            (
              id: row['book_id']! as String,
              name: row['name']! as String,
              erased: row['result'] == 'erase',
              count: row['bill_count']! as int,
            ),
        ],
        days: data['grace_days']! as int,
        accounts: data['account_count']! as int,
        persons: data['person_count']! as int,
        blocked: data['blocked'] as String?,
      ),
    );
  }

  @override
  Future<DateTime> closeAccount({
    required String username,
    required String password,
  }) async {
    final data = await _send('POST', '/users/me/close', {
      'confirm_username': username,
      'password': password,
    });
    return _read(() => DateTime.parse(data['due_at']! as String));
  }

  // ---------------------------------------------------------------- 我的人物

  Future<List<MyPerson>> _persons(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final data = await _send(method, path, body);
    return _read(
      () => [for (final row in _items(data['persons'])) MyPerson.fromJson(row)],
    );
  }

  @override
  Future<List<MyPerson>> persons() => _persons('GET', '/persons');

  @override
  Future<List<MyPerson>> addPerson(String id, String name) => _persons(
    'POST',
    '/persons',
    {'operation_id': _op(), 'id': id, 'name': name},
  );

  @override
  Future<List<MyPerson>> editPerson(
    String id, {
    String? name,
    bool? archived,
    (String?,)? linked,
  }) => _persons('PATCH', '/persons/$id', {
    'operation_id': _op(),
    'name': ?name,
    'archived': ?archived,
    if (linked != null) 'linked_user_id': linked.$1,
  });

  @override
  Future<List<MyPerson>> removePerson(String id) =>
      _persons('DELETE', '/persons/$id', {'operation_id': _op()});

  // ---------------------------------------------------------------- 人情

  @override
  Future<FavorChanges> favors({String? after}) async {
    final kept = <String, Favor>{}, gone = <String>{};
    var cursor = after ?? '0';
    String? next = cursor;
    while (next != null) {
      final page = await _send('GET', '/favors?limit=1000&after=$next');
      final from = next;
      next = await _read<String?>(() {
        for (final row in _items(page['items'])) {
          final id = row['id']! as String;
          cursor = row['revision']! as String;
          if (row['deleted'] == true) {
            kept.remove(id);
            gone.add(id);
          } else {
            kept[id] = Favor.fromJson(row);
          }
        }
        return page['next'] as String?;
      });
      if (next == from) break;
    }
    return (kept: [...kept.values], gone: [...gone], cursor: cursor);
  }

  Future<Favor> _favor(
    String method,
    String path,
    Map<String, Object?> body,
  ) async {
    final data = await _send(method, path, {'operation_id': _op(), ...body});
    return _read(
      () => Favor.fromJson((data['favor']! as Map).cast<String, Object?>()),
    );
  }

  @override
  Future<Favor> addFavor(Favor favor) =>
      _favor('POST', '/favors', favor.toJson());

  @override
  Future<Favor> editFavor(Favor favor) => _favor(
    'PATCH',
    '/favors/${favor.id}',
    favor.toJson()
      ..remove('id')
      ..remove('person_id'),
  );

  @override
  Future<void> removeFavor(String id) =>
      _send('DELETE', '/favors/$id', {'operation_id': _op()});

  @override
  Future<KnowLink> askToKnow(String personId) async {
    final data = await _send('POST', '/persons/$personId/link');
    return _read(() {
      final code = data['token']! as String;
      return (
        code: code,
        link: identity.server!.resolve('/#/know/$code').toString(),
        expiresAt: _time(data['expires_at']),
      );
    });
  }

  @override
  Future<void> withdrawKnow(String personId) =>
      _send('DELETE', '/persons/$personId/link');

  @override
  Future<KnowPreview> previewKnow(String code) async {
    final data = await _send('POST', '/person-links/preview', {'token': code});
    return _read(
      () => (
        name: data['name']! as String,
        photo: _photo(data['avatar']),
        expiresAt: _time(data['expires_at']),
      ),
    );
  }

  @override
  Future<void> acceptKnow(String code) =>
      _send('POST', '/person-links/accept', {'token': code});

  @override
  Future<List<KnownBy>> knownBy() async {
    final data = await _send('GET', '/person-links');
    return _read(
      () => [
        for (final row in _items(data['items']))
          (
            id: row['id']! as String,
            name: row['name']! as String,
            since: _time(row['since']),
          ),
      ],
    );
  }

  @override
  Future<void> stopKnown(String id) => _send('DELETE', '/person-links/$id');

  // ---------------------------------------------------------------- 一本账

  @override
  Future<void> setMine(String bookId, {bool? openEdits, bool? proxy}) => _send(
    'PATCH',
    '/books/$bookId/me',
    {'open_edits': ?openEdits, 'proxy': ?proxy},
  );

  @override
  Future<PeopleInvite> invite(String bookId) async {
    final data = await _send('POST', '/books/$bookId/invites', {
      'role': 'editor',
      'days': 7,
    });
    return _read(() {
      final code = data['token']! as String;
      return (
        id: data['id']! as String,
        code: code,
        link: identity.server!.resolve('/#/join/$code').toString(),
        expiresAt: _time(data['expires_at']),
        waiting: data['waiting'] == true,
      );
    });
  }

  @override
  Future<List<OpenInvite>> invites(String bookId) async {
    final data = await _send('GET', '/books/$bookId/invites');
    return _read(
      () => [
        for (final row in _items(data['items']))
          (
            id: row['id']! as String,
            by: row['created_by']! as String,
            expiresAt: _time(row['expires_at']),
            waiting: row['waiting'] == true,
          ),
      ],
    );
  }

  @override
  Future<void> withdrawInvite(String bookId, String inviteId) =>
      _send('DELETE', '/books/$bookId/invites/$inviteId');

  @override
  Future<void> askToRemove(String bookId, String userId) =>
      _send('POST', '/books/$bookId/requests', {'user_id': userId});

  @override
  Future<void> answer(
    String bookId,
    String requestId, {
    required bool approve,
  }) => _send('POST', '/books/$bookId/requests/$requestId/answer', {
    'approve': approve,
  });

  @override
  Future<void> withdraw(String bookId, String requestId) =>
      _send('DELETE', '/books/$bookId/requests/$requestId');

  @override
  Future<void> letEdit(String bookId, String userId) =>
      _send('PATCH', '/books/$bookId/members/$userId', {'role': 'editor'});

  @override
  Future<InvitePreview> preview(String code) async {
    final data = await _send('POST', '/books/invites/preview', {'token': code});
    return _read(
      () => (
        bookId: data['book_id']! as String,
        bookName: data['book_name']! as String,
        inviter: data['inviter_name']! as String,
        photo: _photo(data['inviter_avatar']),
        expiresAt: _time(data['expires_at']),
        waiting: data['waiting'] == true,
        already: data['already_member'] == true,
      ),
    );
  }

  @override
  Future<String> join(String code) async {
    final data = await _send('POST', '/books/join', {'token': code});
    return _read(() => data['book_id']! as String);
  }

  @override
  Future<LeavePreview> leaving(String bookId) async {
    final data = await _send('GET', '/books/$bookId/leave/preview');
    return _read(
      () => (
        count: data['bill_count']! as int,
        totals: [
          for (final row in _items(data['totals']))
            (
              type: row['bill_type']! as String,
              money: Money.fromJson({
                for (final key in const [
                  'currency',
                  'currency_scale',
                  'amount_minor',
                ])
                  key: row[key],
              }),
            ),
        ],
      ),
    );
  }

  @override
  Future<PeopleDeparture> leave(String bookId, LeaveChoice choice) async {
    final data = await _send('POST', '/books/$bookId/leave', switch (choice) {
      LeaveReturn(:final bookId, create: false) => {
        'then': 'return',
        'target': {'book_id': bookId},
      },
      LeaveReturn(:final bookId, :final name) => {
        'then': 'return',
        'target': {'new_book_id': bookId, 'name': name},
      },
      LeaveWipe(:final password) => {'then': 'wipe', 'password': password},
    });
    return _read(() => PeopleDeparture.fromJson(data));
  }

  @override
  Future<Map<String, BillAttribution>> attributions(String bookId) async {
    final rows = await _pages('/books/$bookId/attributions');
    return _read(
      () => {
        for (final row in rows)
          row['bill_id']! as String: ?BillAttribution.tryParse(
            row['attribution'],
          ),
      },
    );
  }

  @override
  Future<List<DepartedBill>> departed(String bookId, String departureId) async {
    final rows = await _pages('/books/$bookId/departures/$departureId/bills');
    return _read(() => [for (final row in rows) DepartedBill.fromJson(row)]);
  }

  @override
  Future<BookNewsPage> news(String bookId, {int? before}) async {
    final data = await _send(
      'GET',
      '/books/$bookId/activities${before == null ? '' : '?before=$before'}',
    );
    return _read(
      () => (
        items: [
          for (final row in _items(data['items'])) BookNews.fromJson(row),
        ],
        persons: (data['persons']! as Map).cast<String, String>(),
        next: data['next'] as int?,
      ),
    );
  }

  @override
  Future<String> restoreBill(String bookId, String billId) async {
    final data = await _send(
      'POST',
      '/books/$bookId/deleted-bills/$billId/restore',
    );
    return _read(() => data['bill_id']! as String);
  }
}
