import 'package:flutter/material.dart';

import '../../ui/ui.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/network/api_failure.dart';
import '../../data/assets/asset_config_repository.dart';
import '../../data/assets/asset_config_store.dart';
import '../../data/sync/sync_engine.dart';
import '../../domain/assets/asset_config.dart';

/// One page owns one identity-bound configuration session and its finite status.
final class AssetConfigurationController extends ChangeNotifier {
  AssetConfigurationController(this.app, this.space) {
    app.addListener(_identity);
  }
  final AppController app;
  final DataSpace space;
  late final store = AssetConfigStore(app.repository);
  late final repository = AssetConfigRepository(
    store,
    refreshPermissions: (lease) async {
      await app.syncEngine.refreshScopes(lease);
    },
  );
  bool busy = false, loading = true, _disposed = false;
  String? message;
  Map<AssetConfigSection, AssetConfigSectionSnapshot> sections = {};
  List<AssetConfigOperation> operations = [];
  bool get current =>
      !_disposed && app.space?.id == space.id && !app.switchingSpace;
  void _identity() {
    if (!current) {
      sections = {};
      operations = [];
    }
    if (!_disposed) notifyListeners();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  SyncLease _lease() {
    final identity = app.identity;
    if (identity == null || !current) {
      throw StateError('Missing configuration identity');
    }
    final captured = SyncLease.capture(identity);
    return SyncLease(
      space: captured.space,
      clientId: captured.clientId,
      epoch: captured.epoch,
      supportsGroupPull: captured.supportsGroupPull,
      request: captured.request,
      isCurrent: () => current && captured.isCurrent(),
    );
  }

  Future<void> load() async {
    try {
      final result = <AssetConfigSection, AssetConfigSectionSnapshot>{};
      for (final section in AssetConfigSection.values) {
        final snapshot = await store.readSection(space, section);
        if (!current) return;
        if (snapshot != null) result[section] = snapshot;
      }
      final pending = await repository.operations(space);
      if (current) {
        sections = result;
        operations = pending;
      }
    } catch (_) {
      if (current) message = '联网登录并同步完成后才能读取这些设置。';
    } finally {
      loading = false;
      _notify();
    }
  }

  Future<void> refresh() async {
    await perform((lease) async {
      // Bounded retries obtain coherent preference/rate snapshots if another
      // client changed the shared user revision between the individual reads.
      for (var attempt = 0; attempt < 3; attempt++) {
        final snapshots = <AssetConfigSectionSnapshot>[];
        for (final section in AssetConfigSection.values) {
          snapshots.add(await repository.refresh(lease, section));
        }
        if (snapshots.map((snapshot) => snapshot.revision).toSet().length ==
            1) {
          return;
        }
      }
      throw const ApiFailure(
        'asset_config_conflict',
        '配置正在变化，请重新刷新。',
        status: 409,
      );
    }, success: '配置已刷新。');
  }

  Future<bool> perform(
    Future<void> Function(SyncLease lease) action, {
    String success = '配置已由服务器确认。',
  }) async {
    if (busy || !current) return false;
    busy = true;
    message = null;
    _notify();
    try {
      final lease = _lease();
      await action(lease);
      lease.check();
      if (current) message = success;
      return current;
    } catch (error) {
      if (current) {
        message = error is ApiFailure && error.status == 409
            ? '服务器上的设置已经变了，你填的内容都还在。刷新核对后，再选择重试或放弃上次的修改。'
            : '这一步没完成，你填的内容都还在。请确认已联网登录后再试。';
      }
      return false;
    } finally {
      if (current) await load();
      busy = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    app.removeListener(_identity);
    super.dispose();
  }
}

class PendingAssetOperations extends StatelessWidget {
  const PendingAssetOperations(this.controller, {super.key});
  final AssetConfigurationController controller;

  Future<void> _abandon(BuildContext context, String id) async {
    final abandon = await showFtConfirm(
      context,
      title: '放弃上次的修改？',
      message: '如果上次其实已经保存成功、只是没收到回复，建议先重试，避免重复创建。',
      confirm: '放弃修改',
    );
    if (abandon && controller.current) {
      await controller.perform(
        (lease) => controller.repository.abandon(lease, id),
        success: '已放弃上次的修改，填过的内容仍在本机。',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final operation in controller.operations.where(
          (operation) => operation.pending,
        ))
          Container(
            key: ValueKey('asset-pending-${operation.id}'),
            margin: ftPagePadding(context, bottom: FlowSpace.x3),
            padding: const EdgeInsets.symmetric(vertical: FlowSpace.x3),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: t.line),
                bottom: BorderSide(color: t.line),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${switch (operation.section) {
                    AssetConfigSection.groups => '账户分组',
                    AssetConfigSection.preferences => '币种设置',
                    AssetConfigSection.rates => '手动汇率',
                  }} · ${operation.state == 'conflict' ? '和服务器上的不一致' : '还没保存到服务器'}',
                  style: FlowText.bodyStrong.copyWith(
                    color: operation.state == 'conflict' ? t.danger : t.ink,
                  ),
                ),
                const SizedBox(height: FlowSpace.x1),
                Text(
                  '上次的修改还在本机。重试会原样再发一次；放弃后可以按最新内容重新填写。',
                  style: FlowText.caption.copyWith(color: t.ink2),
                ),
                const SizedBox(height: FlowSpace.x2),
                Wrap(
                  spacing: FlowSpace.x2,
                  children: [
                    FtButton.quiet(
                      '重试',
                      onPressed: controller.busy
                          ? null
                          : () => controller.perform((lease) async {
                              await controller.repository.retry(
                                lease,
                                operation.id,
                              );
                            }),
                    ),
                    FtButton.text(
                      '放弃修改',
                      onPressed: controller.busy
                          ? null
                          : () => _abandon(context, operation.id),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Dialog overlays outlive their underlying route's rebuild. Bind their
/// private contents to the same identity guard as the page itself.
class AssetConfigConfirmation extends StatelessWidget {
  const AssetConfigConfirmation({
    required this.controller,
    required this.title,
    required this.content,
    this.confirm = '删除',
    super.key,
  });
  final AssetConfigurationController controller;
  final String title, content, confirm;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: controller,
    builder: (context, _) => !controller.current
        ? const AlertDialog(content: Text('已切换到其他账号，请关闭这个窗口。'))
        : AlertDialog(
            title: Text(title),
            content: Text(content),
            actions: [
              FtButton.text(
                '返回',
                onPressed: () => Navigator.pop(context, false),
              ),
              FtButton.danger(
                confirm,
                key: const Key('asset-config-confirm'),
                onPressed: () => Navigator.pop(context, true),
              ),
            ],
          ),
  );
}
