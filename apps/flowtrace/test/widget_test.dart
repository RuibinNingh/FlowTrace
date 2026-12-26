import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/app/flowtrace_app.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/core/config/server_address.dart';

void main() {
  test(
    'new installs use Home and existing self-hosted accounts stay separate',
    () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      const self = 'https://ledger.example.test/base';
      final first = AppController(database);
      await first.initialize();
      expect(first.space!.server.toString(), ServerAddress.officialUrl);
      await first.saveDraft('官方草稿');
      // A legacy installation only has active_server.
      await first.repository.writeSetting('active_server', '$self/');
      first.dispose();
      final second = AppController(database);
      await second.initialize();
      expect(second.space!.server.toString(), self);
      expect(second.drafts, isEmpty);
      await second.saveDraft('自建草稿');
      await second.setServerAddress(ServerAddress.officialUrl);
      expect(second.drafts.single.body, '官方草稿');
      second.dispose();
      final third = AppController(database);
      addTearDown(third.dispose);
      await third.initialize();
      expect(third.space!.server.isOfficial, isTrue);
      expect(third.lastCustomServer, self);
      await third.setServerAddress(third.lastCustomServer!);
      expect(third.drafts.single.body, '自建草稿');
      expect(await third.repository.readSetting('active_server'), self);
    },
  );

  testWidgets('shell offers real local drafts and a separate settings route', (
    tester,
  ) async {
    final database = AppDatabase(NativeDatabase.memory());
    final controller = AppController(database);
    await tester.runAsync(controller.initialize);
    await tester.pumpWidget(FlowTraceApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('还没有草稿'), findsOneWidget);
    await tester.tap(find.byKey(const Key('open-settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('自建服务器'),
      500,
      scrollable: find.byType(Scrollable).first,
      maxScrolls: 30,
    );
    expect(find.byKey(const Key('server-address')), findsNothing);
    expect(find.text('官方服务器'), findsOneWidget);
    expect(controller.space!.server.isOfficial, isTrue);
    await tester.ensureVisible(find.text('自建服务器'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自建服务器'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('server-address')), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('server-address')),
      'https://user:password@example.com',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('save-server')));
    await tester.tap(find.byKey(const Key('save-server')));
    await tester.pumpAndSettle();
    expect(find.textContaining('不包含账号'), findsOneWidget);
    expect(
      controller.space!.server.toString(),
      'https://home.ruibin-ningh.top:18473',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
    await database.close();
  });
}
