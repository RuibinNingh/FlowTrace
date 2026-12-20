import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/app/auto_sync.dart';
import 'package:flowtrace/data/sync/sync_engine.dart';

const _ok = SyncReport(applied: 1, conflicts: 0, pending: 0);

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump(const Duration(milliseconds: 1));
}

void main() {
  testWidgets('becoming runnable syncs immediately and then periodically', (
    tester,
  ) async {
    var online = false;
    var runs = 0;
    final sync = AutoSyncController(
      canRun: () => online,
      run: () async {
        runs++;
        return _ok;
      },
      interval: const Duration(seconds: 60),
    )..start();
    await tester.pump(const Duration(seconds: 5));
    expect(runs, 0);
    expect(sync.phase, AutoSyncPhase.offline);
    online = true;
    sync.refresh();
    await _settle(tester);
    expect(runs, 1);
    expect(sync.phase, AutoSyncPhase.idle);
    expect(sync.label, '已同步');
    await tester.pump(const Duration(seconds: 61));
    await tester.pump();
    expect(runs, 2);
    online = false;
    sync.refresh();
    await tester.pump(const Duration(seconds: 120));
    expect(runs, 2, reason: 'offline stops the periodic pull');
    sync.dispose();
  });

  testWidgets('new local records are pushed after a short debounce', (
    tester,
  ) async {
    var runs = 0;
    final sync = AutoSyncController(
      canRun: () => true,
      run: () async {
        runs++;
        return _ok;
      },
      debounce: const Duration(milliseconds: 1500),
    )..start();
    await _settle(tester);
    expect(runs, 1);
    sync.observe(pendingCount: 1, active: true);
    expect(sync.label, '1 笔待同步');
    sync.observe(pendingCount: 2, active: true);
    await tester.pump(const Duration(milliseconds: 1000));
    expect(runs, 1, reason: 'still inside the debounce window');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
    expect(runs, 2, reason: 'two quick edits coalesce into one push');
    sync.observe(pendingCount: 2, active: true);
    await tester.pump(const Duration(seconds: 3));
    expect(runs, 2, reason: 'unchanged pending count does not resync');
    sync.dispose();
  });

  testWidgets('failures back off and recover without losing pending work', (
    tester,
  ) async {
    var runs = 0;
    var fail = true;
    final sync = AutoSyncController(
      canRun: () => true,
      run: () async {
        runs++;
        if (fail) throw StateError('network');
        return _ok;
      },
      interval: const Duration(hours: 1),
    )..start();
    sync.observe(pendingCount: 3, active: true);
    await _settle(tester);
    expect(runs, 1);
    await tester.pump(const Duration(seconds: 4));
    expect(runs, 1);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(runs, 2, reason: 'first retry after 5 seconds');
    await tester.pump(const Duration(seconds: 16));
    await tester.pump();
    expect(runs, 3, reason: 'second retry after 15 seconds');
    expect(sync.phase, AutoSyncPhase.attention);
    expect(sync.label, '同步暂未完成');
    fail = false;
    await tester.pump(const Duration(seconds: 46));
    await tester.pump();
    expect(runs, 4);
    expect(sync.phase, AutoSyncPhase.idle);
    expect(sync.label, '3 笔待同步');
    sync.dispose();
  });

  testWidgets('returning to the foreground syncs and recovery is surfaced', (
    tester,
  ) async {
    var runs = 0;
    final sync = AutoSyncController(
      canRun: () => true,
      run: () async {
        runs++;
        return const SyncReport(applied: 0, conflicts: 2, pending: 0);
      },
      interval: const Duration(hours: 1),
    )..start();
    await _settle(tester);
    expect(runs, 1);
    expect(sync.label, '2 笔需要核对');
    sync.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await _settle(tester);
    expect(runs, 2);
    sync.observe(pendingCount: 0, active: false);
    expect(sync.label, '同步需要处理');
    sync.dispose();
  });

  testWidgets('controller is inert until started', (tester) async {
    var runs = 0;
    final sync = AutoSyncController(
      canRun: () => true,
      run: () async {
        runs++;
        return _ok;
      },
    );
    sync.refresh();
    sync.observe(pendingCount: 5, active: true);
    await tester.pump(const Duration(minutes: 5));
    expect(runs, 0);
    expect(await sync.syncNow(), isNotNull, reason: 'manual sync still works');
    expect(runs, 1);
    sync.dispose();
  });
}
