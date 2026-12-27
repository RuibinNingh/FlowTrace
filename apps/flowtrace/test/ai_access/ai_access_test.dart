import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/app/flowtrace_app.dart';
import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/config/server_address.dart';
import 'package:flowtrace/data/ai_access/ai_access.dart';
import 'package:flowtrace/data/preferences/app_preferences.dart';
import 'package:flowtrace/features/ai_access/ai_labels.dart';
import 'package:flowtrace/ui/ui.dart';

import '../identity/identity_controller_test.dart'
    show Rig, address, epoch, instanceId;

const _home = 'ba000000-0000-4000-8000-000000000001';
const _trip = 'ba000000-0000-4000-8000-000000000002';
const _secret = 'ftk_synthetic_secret_for_tests_7Qm2';

Map<String, Object?> _book(String id, String name) => {
  'id': id,
  'name': name,
  'role': 'owner',
  'currency': 'CNY',
  'shared': false,
};

Map<String, Object?> _key(Map<String, Object?> body, {String id = 'k1'}) => {
  'id': id,
  'name': body['name'],
  'hint': '7Qm2',
  'permissions': body['permissions'],
  'all_books': body['all_books'],
  'book_ids': body['book_ids'],
  'status': 'active',
  'created_at': '2026-12-24T01:00:00Z',
  'expires_at': '2027-03-24T01:00:00Z',
  'last_used_at': null,
};

Map<String, Object?> _change({
  String id = 'c1',
  String tool = 'create_bills',
  String type = 'bill',
  String action = 'create',
  bool canUndo = true,
  int count = 2,
  int undone = 0,
  List<Map<String, Object?>>? labels,
  String? undoUntil,
}) {
  final shown =
      labels ??
      [
        for (var i = 0; i < count && i < 5; i++)
          {
            'name': '早午餐$i',
            'date': '2026-12-03',
            'type': 'expense',
            'amount': '48.00',
            'currency': 'CNY',
          },
      ];
  return {
    'id': id,
    'key_id': 'k1',
    'key_name': '书房电脑',
    'tool': tool,
    'created_at': '2026-12-24T01:00:00Z',
    'undo_until':
        undoUntil ??
        DateTime.now().add(const Duration(days: 3)).toUtc().toIso8601String(),
    'can_undo': canUndo,
    'item_count': count,
    'undone_count': undone,
    'items': [
      for (final (i, label) in shown.indexed)
        {
          'index': i,
          'type': type,
          'action': action,
          'id': 'e$i',
          'book_id': _home,
          'label': label,
          'undone': i < undone,
        },
    ],
  };
}

http.Response _json(Map<String, Object?> body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json'},
    );

final class _Server {
  final keys = <Map<String, Object?>>[];
  final created = <Map<String, Object?>>[];
  var changes = <Map<String, Object?>>[];
  Map<String, Object?>? undoAnswer;
  bool supported = true, loseAnswer = false;
  List<String> grantable = AiPermission.all;

  Future<http.Response?> answer(Rig rig, http.Request request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    switch ((request.method, path)) {
      case ('GET', '/server-info'):
        return _json({
          'instance_id': instanceId,
          'sync_epoch': epoch,
          'minimum_protocol': 1,
          'capabilities': ['identity', if (supported) 'mcp-v1'],
        });
      case ('GET', '/books'):
        return _json({
          'items': [_book(_home, '日常生活'), _book(_trip, '旅行账本')],
        });
      case ('GET', '/ai-keys'):
        return _json({'items': keys, 'available_permissions': grantable});
      case ('POST', '/ai-keys'):
        final body = (jsonDecode(request.body) as Map).cast<String, Object?>();
        created.add(body);
        if (loseAnswer) throw http.ClientException('lost');
        final all = (body['permissions'] as List).length >= 9;
        if (all && body['all_books'] == true && body['password'] != 'right') {
          return rig.error('reauthentication_failed', 403);
        }
        keys.add(_key(body));
        return _json({'key': _secret, 'item': keys.last}, 201);
      case ('DELETE', '/ai-keys/k1'):
        keys.single['status'] = 'revoked';
        return http.Response('', 204);
      case ('GET', '/ai-changes'):
        return _json({'changes': changes, 'next_offset': null});
      case ('GET', '/ai-changes/c1'):
        return _json(changes.first);
      case ('POST', '/ai-changes/c1/undo'):
        return _json(undoAnswer!);
    }
    return null;
  }
}

void main() {
  late Rig rig;
  late AppController app;
  late _Server server;

  setUp(() => server = _Server());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 60));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 4)),
      );
    }
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(finder);
    await settle(tester);
  }

  Future<void> run(
    WidgetTester tester,
    Future<void> Function() body, {
    void Function()? before,
  }) async {
    before?.call();
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      rig = Rig();
      rig.intercept = (request) => server.answer(rig, request);
      app = AppController(rig.db, identity: rig.identity)
        ..space = DataSpace.provisional(ServerAddress.parse(address))
        ..loading = false;
      await app.repository.registerSpace(app.space!);
      await rig.signIn();
      for (var i = 0; i < 400 && app.space?.verified != true; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    try {
      await tester.pumpWidget(FlowTraceApp(controller: app));
      await settle(tester);
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator).first)
            .pushNamed('/ai-access', arguments: _trip),
      );
      await settle(tester);
      await body();
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await settle(tester);
      app.dispose();
      await tester.runAsync(rig.db.close);
    }
  }

  bool on(WidgetTester tester, String permission) => tester
      .widget<FtSwitchItem>(find.byKey(ValueKey('ai-permission-$permission')))
      .value;

  testWidgets(
    'a read-only key needs no warning and its secret is shown once',
    (tester) => run(tester, () async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied.add((call.arguments as Map)['text'] as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      expect(find.text('还没有密钥'), findsOneWidget);
      await tap(tester, find.byKey(const Key('ai-key-new')));
      await tester.enterText(find.byKey(const Key('ai-key-name')), ' 书房电脑 ');
      await tap(tester, find.byKey(const Key('ai-key-create')));
      expect(server.created.single, {
        'name': '书房电脑',
        'permissions': ['bills.read'],
        'all_books': false,
        'book_ids': [_trip],
        'days': 90,
      });
      expect(find.text('$address/mcp'), findsOneWidget);
      expect(find.text(_secret), findsOneWidget);
      await tap(
        tester,
        find.descendant(
          of: find.byKey(const Key('ai-key-secret')),
          matching: find.text('复制'),
        ),
      );
      expect(copied, [_secret]);
      await tap(tester, find.byKey(const Key('ai-key-saved')));
      expect(find.text(_secret), findsNothing);
      expect(find.byKey(const ValueKey('ai-key-k1')), findsOneWidget);
      final stored = await tester.runAsync(
        () => rig.db.select(rig.db.appSettings).get(),
      );
      expect(stored!.map((row) => row.value).join(), isNot(contains(_secret)));

      await tap(tester, find.byKey(const ValueKey('ai-key-k1')));
      await tap(tester, find.byKey(const Key('ai-key-stop')));
      await tap(tester, find.byKey(const Key('ft-confirm')));
      expect(server.keys.single['status'], 'revoked');
      expect(find.textContaining('已停用'), findsWidgets);
    }),
  );

  testWidgets(
    'risky permissions are listed and can be declined',
    (tester) => run(tester, () async {
      await tap(tester, find.byKey(const Key('ai-key-new')));
      await tap(tester, find.byKey(const ValueKey('ai-preset-daily')));
      expect(on(tester, 'bills.write'), isTrue);
      expect(on(tester, 'delete'), isFalse);
      expect(find.text('改错会影响余额和统计。'), findsOneWidget);
      await tap(tester, find.byKey(const Key('ai-key-create')));
      expect(find.text('这把密钥有这些风险'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.textContaining('可能一次删掉很多账单'),
        ),
        findsNothing,
      );
      await tap(tester, find.text('取消'));
      expect(server.created, isEmpty);
      await tap(tester, find.byKey(const Key('ai-key-create')));
      await tap(tester, find.byKey(const Key('ai-risk-agree')));
      expect(server.created.single['password'], isNull);
      expect(find.text(_secret), findsOneWidget);
    }),
  );

  testWidgets(
    'full access warns in red and needs the login password',
    (tester) => run(tester, () async {
      await tap(tester, find.byKey(const Key('ai-key-new')));
      await tap(tester, find.byKey(const ValueKey('ai-preset-full')));
      expect(
        AiPermission.all.every((permission) => on(tester, permission)),
        isTrue,
      );
      await tap(tester, find.byKey(const Key('ai-key-create')));
      expect(find.text('这把密钥可以操作你的全部账本'), findsOneWidget);
      await tap(tester, find.byKey(const Key('ai-full-create')));
      expect(find.text('请输入登录密码。'), findsOneWidget);
      expect(server.created, isEmpty);
      final field = find.byKey(const Key('ai-full-password'));
      await tester.enterText(field, 'wrong');
      await tap(tester, find.byKey(const Key('ai-full-create')));
      expect(find.text('登录密码不正确。'), findsOneWidget);
      expect(find.text(_secret), findsNothing);
      await tester.enterText(field, 'right');
      await tap(tester, find.byKey(const Key('ai-full-create')));
      expect(server.created.last['all_books'], isTrue);
      expect(server.created.last['permissions'], AiPermission.all);
      expect(find.text(_secret), findsOneWidget);
    }),
  );

  testWidgets(
    'an older server offers no favours and full access still asks for the password',
    (tester) => run(tester, () async {
      await tap(tester, find.byKey(const Key('ai-key-new')));
      expect(
        find.byKey(const ValueKey('ai-permission-${AiPermission.favorsRead}')),
        findsNothing,
      );
      await tap(tester, find.byKey(const ValueKey('ai-preset-full')));
      await tap(tester, find.byKey(const Key('ai-key-create')));
      expect(find.text('这把密钥可以操作你的全部账本'), findsOneWidget);
      expect(find.textContaining('人情'), findsNothing);
      await tester.enterText(
        find.byKey(const Key('ai-full-password')),
        'right',
      );
      await tap(tester, find.byKey(const Key('ai-full-create')));
      expect(
        server.created.single['permissions'],
        isNot(contains(AiPermission.favorsRead)),
      );
    }, before: () => server.grantable = AiPreset.full.permissions.toList()),
  );

  testWidgets(
    'every permission fits a narrow screen with large text',
    (tester) => run(tester, () async {
      tester.view.physicalSize = const Size(360, 780);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tap(tester, find.byKey(const Key('ai-key-new')));
      await tap(tester, find.byKey(const ValueKey('ai-preset-full')));
      await tap(
        tester,
        find.byKey(const ValueKey('ai-permission-${AiPermission.favorsRead}')),
      );
      expect(on(tester, AiPermission.favorsRead), isFalse);
      await tap(tester, find.byKey(const Key('ai-key-create')));
      expect(find.text('这把密钥可以操作你的全部账本'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap(tester, find.text('取消'));
    }),
  );

  testWidgets(
    'every permission in chosen books only is not full access',
    (tester) => run(tester, () async {
      await tap(tester, find.byKey(const Key('ai-key-new')));
      await tap(tester, find.byKey(const ValueKey('ai-preset-full')));
      await tap(tester, find.byKey(const ValueKey('ai-preset-custom')));
      await tap(tester, find.byKey(const Key('ai-key-create')));
      expect(find.text('这把密钥有这些风险'), findsOneWidget);
      await tap(tester, find.byKey(const Key('ai-risk-agree')));
      expect(server.created.single['all_books'], isFalse);
      expect(server.created.single['book_ids'], [_trip]);
    }),
  );

  testWidgets(
    'a lost answer tells the user to look for an unknown key',
    (tester) => run(tester, () async {
      server.loseAnswer = true;
      await tap(tester, find.byKey(const Key('ai-key-new')));
      await tap(tester, find.byKey(const Key('ai-key-create')));
      expect(find.textContaining('没有收到服务器的答复'), findsOneWidget);
    }),
  );

  testWidgets(
    'the log shows what changed and undoes one change',
    (tester) => run(
      tester,
      () async {
        server.undoAnswer = {
          'change_id': 'c1',
          'undone': false,
          'results': [
            {'index': 0, 'status': 'undone', 'error': null, 'lost_images': 0},
            {
              'index': 1,
              'status': 'skipped',
              'error': {'code': 'changed_since', 'message': '这项内容之后又被改过，没有撤销。'},
              'lost_images': 0,
            },
          ],
        };
        expect(find.textContaining('记了 2 笔账单'), findsNWidgets(2));
        expect(find.text('12月3日 · 早午餐0 · −48.00'), findsNWidgets(2));
        expect(find.textContaining('导出 12 笔账单'), findsOneWidget);
        expect(find.text('不能撤销'), findsOneWidget);
        expect(find.text('超过 7 天'), findsOneWidget);
        expect(find.byKey(const ValueKey('ai-undo-c2')), findsNothing);
        server.changes[0] = _change(undone: 1);
        await tap(tester, find.byKey(const ValueKey('ai-undo-c1')));
        expect(find.text('1 项没有撤销。这项内容之后又被改过，没有撤销。'), findsOneWidget);
        expect(find.text('12月3日 · 早午餐0 · −48.00（已撤销）'), findsOneWidget);
      },
      before: () {
        server.changes = [
          _change(),
          _change(
            id: 'c2',
            tool: 'export_bills',
            type: 'export',
            count: 1,
            canUndo: false,
            labels: [
              {'name': '日常生活', 'count': 12},
            ],
          ),
          _change(id: 'c3', canUndo: false, undoUntil: '2026-01-01T00:00:00Z'),
        ];
      },
    ),
  );

  testWidgets(
    'signing out hides the pages',
    (tester) => run(tester, () async {
      await tester.runAsync(rig.identity.signOut);
      await settle(tester);
      expect(find.byKey(const Key('ai-access')), findsNothing);
      expect(find.text('账号已切换'), findsOneWidget);
    }),
  );

  test('permissions that need each other change together', () {
    var set = togglePermission({'bills.read'}, 'assets.write');
    expect(set, {'bills.read', 'assets.read', 'assets.write'});
    set = togglePermission(set, 'delete');
    set = togglePermission(set, 'assets.read');
    expect(set, {'bills.read'});
    expect(
      AiPreset.of(AiPreset.full.permissions, allBooks: false),
      AiPreset.custom,
    );
    // The private favours come on top; with or without them it is full access.
    expect({
      ...AiPreset.full.permissions,
      AiPermission.favorsRead,
    }, AiPermission.all.toSet());
    for (final permissions in [
      AiPreset.full.permissions,
      AiPermission.all.toSet(),
    ]) {
      expect(AiPreset.of(permissions, allBooks: true), AiPreset.full);
    }
    expect(
      AiPreset.of({'bills.read', 'favors.read'}, allBooks: true),
      AiPreset.custom,
    );
    expect(aiPermissionText.keys, AiPermission.all);
  });

  test('hidden amounts stay hidden in the log', () {
    final change = AiChange.fromJson(_change(count: 1));
    final lines = aiChangeLines(
      change,
      const AppPreferences().copyWith(hideAmounts: true),
    );
    expect(lines.single, isNot(contains('48')));
    expect(
      aiTime(DateTime(2026, 12, 23, 9, 5), DateTime(2026, 12, 24)),
      '昨天 09:05',
    );
  });
}
