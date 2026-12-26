// A made-up server for the UI preview. Everything stays in this process: no
// request leaves it, and nothing here is part of a production build.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:flowtrace/core/security/session_vault.dart';

final class PreviewVault implements SessionVault {
  final _values = <String, String>{};
  @override
  Future<String?> read(String key) async => _values[key];
  @override
  Future<void> write(String key, String value) async => _values[key] = value;
  @override
  Future<void> delete(String key) async => _values.remove(key);
}

final class PreviewServer {
  PreviewServer({
    required this.userId,
    required this.epoch,
    required this.bookId,
    required this.web,
    this.books,
  });

  /// 编号、名字、币种、是不是一起记的；为 null 时只有一本“日常生活”。
  final List<(String, String, String, bool)>? books;
  final String userId, epoch, bookId;
  final bool web;
  static const instance = '77777777-7777-4777-8777-000000000999';
  static const _session = '77777777-7777-4777-8777-000000000301';

  late final client = MockClient(_handle);
  late final _members = <Map<String, Object?>>[
    {'user_id': userId, 'username': 'xiaoman', 'role': 'owner'},
    {'user_id': _id(302), 'username': 'aning', 'role': 'editor'},
    {'user_id': _id(303), 'username': 'mama', 'role': 'viewer'},
  ];
  late final _sessions = <Map<String, Object?>>[
    _device(_session, web ? '浏览器' : 'Windows 电脑', 0),
    _device(_id(304), 'Android 手机', 1),
    _device(_id(305), '客厅平板', 9),
    {..._device(_id(306), '旧手机', 80), 'revoked': true},
  ];
  late final _keys = <Map<String, Object?>>[
    {
      'id': 'k1',
      'name': '书房电脑',
      'hint': '7Qm2',
      'permissions': [
        'bills.read',
        'assets.read',
        'bills.write',
        'catalog.write',
      ],
      'all_books': false,
      'book_ids': [bookId],
      'status': 'active',
      'created_at': _ago(20),
      'expires_at': _ago(-70),
      'last_used_at': _ago(0),
    },
    {
      'id': 'k2',
      'name': '手机助手',
      'hint': 'x91d',
      'permissions': ['bills.read'],
      'all_books': true,
      'book_ids': <String>[],
      'status': 'expired',
      'created_at': _ago(120),
      'expires_at': _ago(30),
      'last_used_at': _ago(33),
    },
  ];
  late final _changes = <Map<String, Object?>>[
    _change('c1', 'create', 0, true, [('午饭', '26.00'), ('地铁', '4.00')]),
    _change('c2', 'update', 2, true, [('火锅', '158.00')]),
    _change('c3', 'delete', 12, false, [('打车', '19.80')]),
  ];

  static String _id(int n) =>
      '77777777-7777-4777-8777-${n.toString().padLeft(12, '0')}';
  static String _ago(int days) => DateTime.now()
      .subtract(Duration(days: days, minutes: 12))
      .toUtc()
      .toIso8601String();
  static Map<String, Object?> _device(String id, String name, int days) => {
    'id': id,
    'device_name': name,
    'created_at': _ago(days),
    'expires_at': _ago(days - 30),
    'revoked': false,
  };
  Map<String, Object?> _change(
    String id,
    String action,
    int days,
    bool undo,
    List<(String, String)> bills,
  ) => {
    'id': id,
    'key_id': 'k1',
    'key_name': '书房电脑',
    'tool': '${action}_bills',
    'created_at': _ago(days),
    'undo_until': _ago(days - 7),
    'can_undo': undo,
    'item_count': bills.length,
    'undone_count': 0,
    'items': [
      for (final (i, bill) in bills.indexed)
        {
          'index': i,
          'type': 'bill',
          'action': action,
          'id': 'e$i',
          'book_id': bookId,
          'label': {
            'name': bill.$1,
            'date': _ago(days).substring(0, 10),
            'type': 'expense',
            'amount': bill.$2,
            'currency': 'CNY',
          },
          'undone': false,
        },
    ],
  };

  http.Response _json(Object body, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    status,
    headers: {'content-type': 'application/json'},
  );
  http.Response _no(String code, int status) => _json({
    'error': {'code': code, 'message': '', 'details': <String, Object?>{}},
  }, status);

  Future<http.Response> _handle(http.Request request) async {
    await Future<void>.delayed(const Duration(milliseconds: 60));
    final path = request.url.path.replaceFirst('/api/v1', '');
    Map<String, Object?> body() =>
        (jsonDecode(request.body) as Map).cast<String, Object?>();
    final parts = path.split('/').where((part) => part.isNotEmpty).toList();
    switch ((request.method, parts)) {
      case ('GET', ['server-info']):
        return _json({
          'instance_id': instance,
          'sync_epoch': epoch,
          'minimum_protocol': 1,
          'capabilities': [
            'identity',
            'mcp-v1',
            'category-glyph-v1',
            'import-stages-v1',
          ],
        });
      case ('POST', ['auth', 'login' || 'register' || 'refresh']):
        return _json({
          'access_token': 'synthetic-preview-access',
          if (!web) 'refresh_token': 'synthetic-preview-refresh',
          'csrf_token': 'synthetic-preview-csrf',
          'token_type': 'bearer',
          'expires_in': 900,
          'session_id': _session,
          'user_id': userId,
        });
      case ('GET', ['users', 'me']):
        return _json({'id': userId, 'username': 'xiaoman', 'enabled': true});
      case ('GET', ['sessions']):
        return _json({'items': _sessions});
      case ('GET', ['books']):
        return _json({
          'items': [
            for (final (id, name, currency, shared)
                in books ?? [(bookId, '日常生活', 'CNY', _members.length > 1)])
              {
                'id': id,
                'name': name,
                'role': 'owner',
                'currency': currency,
                'shared': shared,
              },
          ],
        });
      case ('GET', ['books', _, 'members']):
        return _json({'items': _members});
      case ('POST', ['books', _, 'invites']):
        return _json({
          'id': _id(307),
          'token': 'preview-7Q2mX4kP-9dR3tLwB-only-once',
          'expires_at': _ago(-7),
          'role': body()['role'],
        }, 201);
      case ('PATCH', ['books', _, 'members', final id]):
        _members.firstWhere((m) => m['user_id'] == id)['role'] = body()['role'];
        return http.Response('', 204);
      case ('DELETE', ['books', _, 'members', final id]):
        _members.removeWhere((m) => m['user_id'] == id);
        return http.Response('', 204);
      case ('POST', ['books', 'join']):
        return _no('book_invite_invalid', 422);
      case ('GET', ['ai-keys']):
        return _json({
          'items': _keys,
          'available_permissions': [
            'bills.read',
            'assets.read',
            'bills.write',
            'catalog.write',
            'delete',
            'assets.write',
            'books.manage',
            'members.manage',
            'data.transfer',
          ],
        });
      case ('POST', ['ai-keys']):
        final made = body();
        _keys.insert(0, {
          'id': 'k${_keys.length + 1}',
          'name': made['name'],
          'hint': 'n8Zt',
          'permissions': made['permissions'],
          'all_books': made['all_books'],
          'book_ids': made['book_ids'],
          'status': 'active',
          'created_at': _ago(0),
          'expires_at': _ago(-90),
          'last_used_at': null,
        });
        return _json({
          'key': 'ftk_preview_not_a_real_key_n8Zt',
          'item': _keys.first,
        }, 201);
      case ('DELETE', ['ai-keys', final id]):
        _keys.firstWhere((k) => k['id'] == id)['status'] = 'revoked';
        return http.Response('', 204);
      case ('GET', ['ai-changes']):
        return _json({'changes': _changes, 'next_offset': null});
      case ('DELETE', ['sessions', final id]):
        _sessions.firstWhere((s) => s['id'] == id)['revoked'] = true;
        return http.Response('', 204);
      case ('POST', ['auth', 'logout']):
        return http.Response('', 204);
    }
    return _no('not_ready', 503);
  }
}
