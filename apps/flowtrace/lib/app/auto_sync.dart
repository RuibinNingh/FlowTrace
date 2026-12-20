import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../data/sync/sync_engine.dart';

enum AutoSyncPhase { idle, syncing, offline, attention }

/// 自动同步：用户不需要手动点“同步”。
///
/// 触发时机：
/// - 本机有新的待同步记录（记一笔、删除、导入后）→ 去抖 [debounce] 后推送；
/// - 登录 / 恢复联网、应用回到前台 → 立即同步；
/// - 联网期间每 [interval] 拉一次其他设备的改动；
/// - 应用退到后台前，如有待同步记录则立刻推送一次。
///
/// 失败按 5 秒、15 秒、45 秒……最多 5 分钟退避重试；本机记录始终保留。
/// 不改变同步协议、冲突处理或权限规则，只负责“什么时候调用一次同步”。
final class AutoSyncController extends ChangeNotifier
    with WidgetsBindingObserver {
  AutoSyncController({
    required this.canRun,
    required this.run,
    this.interval = const Duration(seconds: 60),
    this.debounce = const Duration(milliseconds: 1500),
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  /// 当前是否允许同步（已登录、在线、未在切换账号或准备更新、未锁定）。
  final bool Function() canRun;

  /// 执行一次同步。
  final Future<SyncReport> Function() run;
  final Duration interval, debounce;
  final DateTime Function() _clock;

  AutoSyncPhase _phase = AutoSyncPhase.idle;
  AutoSyncPhase get phase => _phase;

  /// 本机还没被服务器确认的记录数（来自账本视图）。
  int pending = 0;

  /// 最近一次同步后仍有冲突的记录数。
  int conflicts = 0;

  /// 账本同步状态不是 active（需要恢复）。
  bool needsRecovery = false;
  DateTime? lastSynced;
  int _failures = 0;
  Timer? _timer, _periodic, _afterUndo;

  /// A single-bill deletion is queued locally during the undo window.
  void wakeAfterUndo(Duration delay) {
    if (!_started || _disposed) return;
    _afterUndo?.cancel();
    _afterUndo = Timer(delay, () => _schedule(Duration.zero));
  }

  Duration _timerDelay = Duration.zero;
  bool _started = false, _running = false, _again = false, _disposed = false;
  bool _wasRunnable = false;

  bool get started => _started;

  /// 由应用入口调用一次。测试里不调用，避免后台计时器。
  void start() {
    if (_started || _disposed) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  /// 外部状态（登录、联网、切换账号）变化时调用。
  void refresh() {
    if (!_started || _disposed) return;
    final runnable = canRun();
    if (runnable && !_wasRunnable) {
      _failures = 0;
      _schedule(Duration.zero);
    }
    _wasRunnable = runnable;
    if (runnable) {
      _periodic ??= Timer.periodic(interval, (_) => _schedule(Duration.zero));
    } else {
      _periodic?.cancel();
      _periodic = null;
    }
    _setPhase(_derivePhase());
  }

  /// 首页把账本视图的待同步数量和状态告诉控制器。
  void observe({required int pendingCount, required bool active}) {
    final grew = pendingCount > pending;
    pending = pendingCount;
    needsRecovery = !active;
    if (grew && _started) _schedule(debounce);
    _setPhase(_derivePhase());
  }

  /// 手动触发（下拉刷新、点同步状态）。返回本次同步的报告；不可同步时返回 null。
  Future<SyncReport?> syncNow() async {
    _timer?.cancel();
    return _execute();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _schedule(Duration.zero);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      if (pending > 0) _schedule(Duration.zero);
    }
  }

  void _schedule(Duration delay) {
    if (!_started || _disposed) return;
    if (_running) {
      _again = true;
      return;
    }
    final current = _timer;
    if (current != null && current.isActive) {
      // A queued run reads the latest outbox when it fires, so it already
      // covers this change. Only an immediate request may move it earlier.
      if (delay > Duration.zero || _timerDelay == Duration.zero) return;
      current.cancel();
    }
    _timerDelay = delay;
    _timer = Timer(delay, () => unawaited(_execute()));
  }

  Future<SyncReport?> _execute() async {
    if (_disposed || _running) {
      _again = true;
      return null;
    }
    if (!canRun()) {
      _setPhase(_derivePhase());
      return null;
    }
    _running = true;
    _again = false;
    _setPhase(AutoSyncPhase.syncing);
    try {
      final report = await run();
      if (_disposed) return report;
      _failures = 0;
      conflicts = report.conflicts;
      lastSynced = _clock();
      // Large outboxes are pushed in bounded pages; keep going while progress
      // is being made.
      if (report.pending > 0 && report.applied > 0) _again = true;
      return report;
    } catch (_) {
      if (_disposed) return null;
      _failures++;
      final seconds = math.min(300, 5 * math.pow(3, _failures - 1).toInt());
      _timer?.cancel();
      _timerDelay = Duration(seconds: seconds);
      _timer = Timer(_timerDelay, () => unawaited(_execute()));
      return null;
    } finally {
      _running = false;
      if (!_disposed) {
        _setPhase(_derivePhase());
        if (_again) {
          _again = false;
          _schedule(debounce);
        }
      }
    }
  }

  AutoSyncPhase _derivePhase() {
    if (_running) return AutoSyncPhase.syncing;
    if (needsRecovery || conflicts > 0 || _failures >= 3) {
      return AutoSyncPhase.attention;
    }
    if (!canRun()) return AutoSyncPhase.offline;
    return AutoSyncPhase.idle;
  }

  void _setPhase(AutoSyncPhase next) {
    if (_disposed) return;
    _phase = next;
    notifyListeners();
  }

  /// 给同步状态徽标用的文字。
  String get label => switch (_phase) {
    AutoSyncPhase.syncing => '正在同步',
    AutoSyncPhase.attention =>
      needsRecovery
          ? '同步需要处理'
          : conflicts > 0
          ? '$conflicts 笔需要核对'
          : '同步暂未完成',
    AutoSyncPhase.offline => pending > 0 ? '离线 · $pending 笔待同步' : '离线',
    AutoSyncPhase.idle => pending > 0 ? '$pending 笔待同步' : '已同步',
  };

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _periodic?.cancel();
    _afterUndo?.cancel();
    if (_started) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
