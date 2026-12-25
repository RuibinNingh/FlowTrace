import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../platform/updates/client_updates.dart';
import '../../ui/ui.dart';

/// Check in the background, also after each successful sync. Show an offer only on an idle home screen. Manual
/// checks can always reopen the same version from Settings.
final class UpdatePrompts with WidgetsBindingObserver {
  UpdatePrompts({
    required this.client,
    required this.app,
    required this.context,
    required this.prepare,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    WidgetsBinding.instance.addObserver(this);
    app.addListener(schedule);
    _synced = app.autoSync.lastSynced;
    app.autoSync.addListener(_afterSync);
    app.protection.addListener(schedule);
    _timer = Timer.periodic(const Duration(hours: 4), (_) => schedule());
    schedule();
  }

  final ClientUpdates client;
  final AppController app;
  final BuildContext? Function(bool manual) context;
  final Future<bool> Function() prepare;
  final DateTime Function() _clock;
  late final Timer _timer;
  DateTime? _lastCheck, _synced;
  bool _failed = false;
  int? _dismissed;
  bool _scheduled = false, _disposed = false, _open = false;
  bool _foreground = true;
  Future<UpdateRelease?>? _checking;
  UpdateRelease? _available;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) schedule();
  }

  void schedule() {
    if (_disposed || _scheduled || !_foreground || _open) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!_canShow(false)) return;
      if (_available != null) {
        unawaited(_show(_available!));
      } else if (_lastCheck == null ||
          _clock().difference(_lastCheck!) >= const Duration(hours: 1)) {
        unawaited(check());
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// A sync proves the device is online, so a new version is noticed within
  /// about a minute. A found version waits until the home screen is idle.
  void _afterSync() {
    final synced = app.autoSync.lastSynced;
    if (synced == _synced) return;
    _synced = synced;
    if (_disposed || !_foreground || _open || _available != null) return;
    final gap = Duration(minutes: _failed ? 10 : 1);
    if (_lastCheck == null || _clock().difference(_lastCheck!) >= gap) {
      unawaited(check());
    }
  }

  bool _canShow(bool manual) =>
      !_disposed &&
      _foreground &&
      !_open &&
      !app.loading &&
      app.startupError == null &&
      !app.switchingSpace &&
      !app.preparingUpdate &&
      !app.stageImports.busy &&
      !app.dataTools.busy &&
      (!app.protection.supported ||
          (app.protection.ready &&
              !app.protection.locked &&
              !app.protection.busy)) &&
      context(manual) != null;

  Future<void> check({bool manual = false}) async {
    if (_disposed || _open) return;
    _lastCheck = _clock();
    final request = _checking ??= client.check();
    try {
      final result = await request;
      _failed = false;
      if (_disposed) return;
      _available = result;
      if (result == null) {
        if (manual && _canShow(true)) showFtToast(context(true)!, '已是最新版本');
        return;
      }
      if (_canShow(manual)) await _show(result, manual: manual);
    } catch (error) {
      _failed = true;
      if (manual && _canShow(true)) {
        showFtToast(
          context(true)!,
          error is UpdateFailure ? error.message : '暂时无法检查更新，请检查网络后重试。',
        );
      }
    } finally {
      if (identical(request, _checking)) _checking = null;
    }
  }

  Future<void> _show(UpdateRelease release, {bool manual = false}) async {
    _available = null;
    if (!_canShow(manual) || (!manual && _dismissed == release.version.build)) {
      return;
    }
    _open = true;
    _dismissed = release.version.build;
    try {
      await showFtSheet<void>(
        context(manual)!,
        title: '流迹有新版本',
        builder: (_) => _UpdateSheet(
          app: app,
          client: client,
          release: release,
          prepare: prepare,
        ),
      );
    } finally {
      client.cancel();
      _open = false;
    }
  }

  void dispose() {
    _disposed = true;
    _timer.cancel();
    app.removeListener(schedule);
    app.autoSync.removeListener(_afterSync);
    app.protection.removeListener(schedule);
    WidgetsBinding.instance.removeObserver(this);
    client.cancel();
  }
}

class _UpdateSheet extends StatefulWidget {
  const _UpdateSheet({
    required this.app,
    required this.client,
    required this.release,
    required this.prepare,
  });
  final AppController app;
  final ClientUpdates client;
  final UpdateRelease release;
  final Future<bool> Function() prepare;

  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  String? _error;
  int _bytes = 0;
  bool _busy = false, _downloaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.app.registerUpdateParticipant(
      this,
      route: ModalRoute.of(context),
      prepare: () async => true,
    );
  }

  @override
  void dispose() {
    widget.app.unregisterUpdateParticipant(this);
    super.dispose();
  }

  Future<void> _install() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final app = widget.app;
    bool prepared = false;
    try {
      if (!_downloaded) {
        await widget.client.download(widget.release, (count) {
          if (mounted &&
              (count == widget.release.bytes || count - _bytes >= 131072)) {
            setState(() => _bytes = count);
          }
        });
        if (!mounted) return;
        setState(() => _downloaded = true);
      }
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      prepared = await widget.prepare();
      if (!prepared) {
        throw const UpdateFailure('文件已下载。请先保存改动，等同步或导入完成后重试。');
      }
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      await widget.client.install(widget.release);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.pop(context);
      }
    } catch (error) {
      _error = error is UpdateFailure
          ? error.message
          : _downloaded
          ? '没能安装更新，当前版本仍可用。请稍后再试。'
          : '下载中断，请检查网络后重试。';
      // Never reuse a failed Windows helper's handoff files. Android will
      // recheck its private APK and reuse it after a cancelled system prompt.
      if (prepared) {
        widget.client.cancel();
        _downloaded = false;
      }
      if (!_downloaded) _bytes = 0;
    } finally {
      if (prepared) app.resumeAfterUpdate();
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final release = widget.release;
    final windows = release.target == UpdateTarget.windows;
    final ratio = _bytes / release.bytes;
    return PopScope(
      canPop: !_busy || !_downloaded,
      child: Padding(
        padding: ftPagePadding(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${release.version}  ·  ${(release.bytes / 1048576).toStringAsFixed(1)} MB',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
            const SizedBox(height: FlowSpace.x4),
            Text(release.notes, style: FlowText.body.copyWith(color: t.ink)),
            const SizedBox(height: FlowSpace.x3),
            Text(
              windows ? '下载完成后，流迹会保存草稿并自动重启。' : '下载后请在系统里确认安装。首次更新时，请允许流迹安装应用。',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
            if (_busy) ...[
              const SizedBox(height: FlowSpace.x4),
              FtMeter(
                value: ratio,
                left: ratio < 1 ? '正在下载' : '正在验证更新',
                right: '${(ratio * 100).floor()}%',
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: FlowSpace.x3),
              Text(_error!, style: FlowText.caption.copyWith(color: t.danger)),
            ],
            const SizedBox(height: FlowSpace.x6),
            FtButton(
              _error != null
                  ? '重试'
                  : windows
                  ? '更新并重启'
                  : '下载并安装',
              key: const Key('install-update'),
              busy: _busy,
              expand: true,
              onPressed: _install,
            ),
            const SizedBox(height: FlowSpace.x1),
            FtButton.text(
              _busy ? '取消下载' : '稍后再说',
              onPressed: () => Navigator.maybePop(context),
            ),
          ],
        ),
      ),
    );
  }
}
