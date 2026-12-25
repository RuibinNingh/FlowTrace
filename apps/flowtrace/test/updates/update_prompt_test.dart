import 'dart:async';

import 'package:drift/native.dart';
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/app/flowtrace_app.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/features/updates/update_prompt.dart';
import 'package:flowtrace/platform/updates/client_updates.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixture.dart';

class _Client implements ClientUpdates {
  _Client(this.release);
  UpdateRelease? release;
  int checks = 0, installs = 0, downloads = 0, cancelled = 0;
  bool fail = false;
  Completer<void>? pending;
  void Function()? atInstall;

  @override
  Future<ClientVersion> current() async => ClientVersion.parse('0.1.3+4');
  @override
  Future<UpdateRelease?> check() async {
    checks++;
    if (fail) throw const UpdateFailure('暂时无法检查更新');
    return release;
  }

  @override
  Future<void> download(
    UpdateRelease release,
    void Function(int) progress,
  ) async {
    downloads++;
    progress(release.bytes);
    await pending?.future;
  }

  @override
  Future<void> install(UpdateRelease release) async {
    installs++;
    atInstall?.call();
  }

  @override
  void cancel() {
    cancelled++;
  }
}

void main() {
  late AppController app;
  late _Client client;
  Future<void> start(
    WidgetTester tester, {
    bool android = false,
    bool fail = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = android
        ? const Size(390, 844)
        : const Size(1200, 850);
    addTearDown(tester.view.reset);
    app = AppController(AppDatabase(NativeDatabase.memory()));
    await tester.runAsync(() async {
      await app.initialize();
      client = _Client(
        await offer(android ? UpdateTarget.android : UpdateTarget.windows),
      )..fail = fail;
    });
    await tester.pumpWidget(FlowTraceApp(controller: app, updates: client));
    await tester.pumpAndSettle();
  }

  Future<void> end(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    app.dispose();
    await app.database.close();
  }

  Future<void> settings(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('open-settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('check-updates')),
      400,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('当前版本 0.1.3+4'), findsOneWidget);
  }

  testWidgets('one automatic offer, later, settings and protected restart', (
    tester,
  ) async {
    await start(tester);
    expect(find.text('更新并重启'), findsOneWidget);
    await tester.tap(find.text('稍后再说'));
    await tester.pumpAndSettle();
    expect(client.installs, 0);
    await settings(tester);
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(client.checks, 2);
    client.atInstall = () {
      expect(app.preparingUpdate, isTrue);
      expect(app.database.writeGate.paused, isTrue);
    };
    await tester.tap(find.byKey(const Key('install-update')));
    await tester.pumpAndSettle();
    expect(client.installs, 1);
    expect(app.database.writeGate.paused, isFalse);
    await end(tester);
  });
  testWidgets('unsaved address vetoes install, download can be retried', (
    tester,
  ) async {
    await start(tester);
    await tester.tap(find.text('稍后再说'));
    await tester.pumpAndSettle();
    await settings(tester);
    await tester.tap(find.text('自建服务器'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('server-address')),
      'https://pending.example',
    );
    await tester.ensureVisible(find.byKey(const Key('check-updates')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('更新并重启'));
    await tester.pumpAndSettle();
    expect(client.installs, 0);
    expect(find.textContaining('请先保存改动'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(client.downloads, 1);
    expect(app.database.writeGate.paused, isFalse);
    await end(tester);
  });
  testWidgets('failed handoff releases writers and retries in a fresh stage', (
    tester,
  ) async {
    await start(tester);
    client.atInstall = () => throw const UpdateFailure('未能安装');
    await tester.tap(find.text('更新并重启'));
    await tester.pumpAndSettle();
    expect(client.cancelled, 1);
    expect(app.database.writeGate.paused, isFalse);
    expect(find.text('未能安装'), findsOneWidget);
    client.atInstall = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(client.downloads, 2);
    expect(client.installs, 2);
    expect(app.database.writeGate.paused, isFalse);
    await end(tester);
  });
  testWidgets('Android dismissing mid-download must not launch installer', (
    tester,
  ) async {
    await start(tester, android: true);
    client.pending = Completer<void>();
    await tester.tap(find.text('下载并安装'));
    await tester.pump();
    expect(find.text('正在验证更新'), findsOneWidget);
    await tester.tap(find.text('取消下载'));
    await tester.pumpAndSettle();
    client.pending!.complete();
    await tester.pumpAndSettle();
    expect(client.installs, 0);
    expect(client.cancelled, 1);
    await end(tester);
  });
  testWidgets('a sync also checks for updates, at most once a minute', (
    tester,
  ) async {
    await start(tester, fail: true);
    var now = DateTime(2026);
    client = _Client(null);
    BuildContext? home;
    final prompts = UpdatePrompts(
      client: client,
      app: app,
      prepare: () async => true,
      context: (_) => home,
      clock: () => now,
    );
    Future<void> sync(Duration later) async {
      now = now.add(later);
      app.autoSync.lastSynced = now;
      app.autoSync.observe(pendingCount: 0, active: true);
      // Other progress of the same sync is not another sync.
      app.autoSync.observe(pendingCount: 0, active: true);
      await tester.pumpAndSettle();
    }

    await sync(const Duration(seconds: 1));
    expect(client.checks, 1);
    await sync(const Duration(seconds: 30));
    expect(client.checks, 1);
    client.fail = true;
    await sync(const Duration(seconds: 30));
    expect(client.checks, 2);
    // An unreachable update server is not retried on every sync.
    await sync(const Duration(minutes: 9));
    expect(client.checks, 2);
    client
      ..fail = false
      ..release = await tester.runAsync(offer);
    await sync(const Duration(minutes: 1));
    expect(client.checks, 3);
    // Found while the user is busy: wait, then offer it on the home screen.
    expect(find.text('更新并重启'), findsNothing);
    home = tester.element(find.text('还没有草稿'));
    prompts.schedule();
    await tester.pumpAndSettle();
    expect(find.text('更新并重启'), findsOneWidget);
    await tester.tap(find.text('稍后再说'));
    await tester.pumpAndSettle();
    await sync(const Duration(minutes: 2));
    expect(find.text('更新并重启'), findsNothing);
    prompts.dispose();
    await end(tester);
  });
  testWidgets('silent offline startup, manual errors, then already current', (
    tester,
  ) async {
    await start(tester, fail: true);
    expect(find.text('暂时无法检查更新'), findsNothing);
    expect(find.text('还没有草稿'), findsOneWidget);
    await settings(tester);
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(find.text('暂时无法检查更新'), findsOneWidget);
    client.fail = false;
    client.release = null;
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(find.text('已是最新版本'), findsOneWidget);
    await end(tester);
  });
}
