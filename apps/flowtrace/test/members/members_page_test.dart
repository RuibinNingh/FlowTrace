import 'dart:async';

import 'package:drift/native.dart';
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/config/server_address.dart';
import 'package:flowtrace/core/network/api_client.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/local/local_repository.dart';
import 'package:flowtrace/data/members/book_members.dart';
import 'package:flowtrace/features/identity/identity_controller.dart';
import 'package:flowtrace/features/members/members_page.dart';
import 'package:flowtrace/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/preview_server.dart';

const _me = '20000000-0000-4000-8000-000000000001';
const _aning = '77777777-7777-4777-8777-000000000302';
const _mama = '77777777-7777-4777-8777-000000000303';
const _book = '50000000-0000-4000-8000-000000000001';

/// Signs in to the made-up server of the preview, then runs [body].
Future<void> _run(
  WidgetTester tester,
  Future<void> Function(AppController app) body, {
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final db = AppDatabase(NativeDatabase.memory());
  late AppController app;
  await tester.runAsync(() async {
    final address = ServerAddress.parse('https://flowtrace.example.test');
    final identity = IdentityController(
      repository: LocalRepository(db),
      api: ApiClient(
        PreviewServer(
          userId: _me,
          epoch: '40000000-0000-4000-8000-000000000001',
          bookId: _book,
          web: false,
        ).client,
      ),
      vault: PreviewVault(),
      isWeb: false,
      csrfReader: () => 'synthetic-csrf',
    );
    app = AppController(db, identity: identity)
      ..space = DataSpace.provisional(address)
      ..loading = false;
    await app.repository.registerSpace(app.space!);
    await identity.configure(address);
    await identity.signIn(username: 'xiaoman', password: 'synthetic-password');
    for (var i = 0; i < 400 && app.space?.verified != true; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
  });
  try {
    await body(app);
    expect(tester.takeException(), isNull);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await _settle(tester);
    app.dispose();
    await tester.runAsync(db.close);
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 80));
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(finder);
  await _settle(tester);
}

Future<void> _mount(WidgetTester tester, AppController app) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: MembersPage(app: app, bookId: _book),
    ),
  );
  await _settle(tester);
}

void main() {
  testWidgets(
    'people come owner first, and the owner can change and remove them',
    (tester) => _run(tester, (app) async {
      final api = BookMembers(app.identity!);
      Future<List<BookMember>> people() async =>
          (await tester.runAsync(() => api.list(_book)))!;
      expect(
        [for (final p in await people()) p.role],
        ['owner', 'editor', 'viewer'],
      );
      await _mount(tester, app);
      expect(find.text('xiaoman（我）'), findsOneWidget);
      expect(find.text('2 人能记账'), findsOneWidget);

      await _tap(tester, find.byKey(const ValueKey('member-$_mama')));
      await _tap(
        tester,
        find.descendant(
          of: find.byKey(const ValueKey('member-role-$_mama')),
          matching: find.text('记账'),
        ),
      );
      expect((await people()).last.role, 'editor');
      expect(find.text('mama现在能记账'), findsOneWidget);

      await _tap(tester, find.byKey(const ValueKey('member-$_aning')));
      await _tap(tester, find.byKey(const ValueKey('member-remove-$_aning')));
      expect((await people()).length, 3, reason: '先问一句，还没有移出');
      await _tap(tester, find.widgetWithText(FtButton, '移出').last);
      expect([for (final p in await people()) p.username], ['xiaoman', 'mama']);
      expect(find.byKey(const ValueKey('member-$_aning')), findsNothing);
    }),
  );

  testWidgets(
    'an invitation is shown once and a wrong code says what to do',
    (tester) => _run(tester, width: 1280, (app) async {
      await _mount(tester, app);
      await _tap(tester, find.byKey(const Key('member-invite')));
      expect(find.byKey(const Key('member-invite-code')), findsNothing);
      await _tap(tester, find.byKey(const Key('member-invite')));
      expect(find.byKey(const Key('member-invite-code')), findsOneWidget);

      final code = find.byKey(const Key('member-join-code'));
      await tester.enterText(code, '太短');
      await _tap(tester, find.byKey(const Key('member-join')));
      expect(find.text('邀请码不完整，请整段粘贴。'), findsOneWidget);
      await tester.enterText(code, 'synthetic-code-that-is-long-enough');
      await _tap(tester, find.byKey(const Key('member-join')));
      expect(find.text('邀请码不对，或者已经用过、过期了。'), findsOneWidget);
      expect(
        tester.widget<TextField>(code).controller!.text,
        'synthetic-code-that-is-long-enough',
        reason: '没加入成功，填的还在',
      );
      // Leaving drops the code; nothing about members stays on the device.
      await tester.pumpWidget(const SizedBox.shrink());
      await _mount(tester, app);
      expect(find.byKey(const Key('member-invite-code')), findsNothing);
    }),
  );
}
