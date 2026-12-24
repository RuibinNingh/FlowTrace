import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../app/auto_sync.dart';
import '../../core/config/data_space.dart';
import '../../data/ledger/ledger_models.dart';
import '../../ui/ui.dart';

/// 「我的」：资料、数据（导入 / 导出）、账本、记录、通用设置。
class MePage extends StatelessWidget {
  const MePage({
    required this.app,
    required this.space,
    required this.view,
    required this.book,
    required this.onPickBook,
    required this.onManage,
    required this.onDrafts,
    required this.onNotes,
    required this.onBudget,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final LedgerView view;
  final LedgerEntity? book;
  final VoidCallback onPickBook, onManage, onDrafts, onNotes, onBudget;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final identity = app.identity;
    final username = identity?.account?.username ?? '账号';
    final signedIn = identity != null;
    final categories = book == null
        ? 0
        : view.categories.where((c) => c.scopeId == book!.id).length;
    return Column(
      children: [
        const FtTopBar(title: '我的', back: false),
        Expanded(
          child: ListView(
            key: const Key('me-list'),
            padding: EdgeInsets.only(
              bottom: 48 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
              FtReadable(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: signedIn
                          ? () => Navigator.pushNamed(context, '/account')
                          : null,
                      child: Padding(
                        padding: ftPagePadding(context, top: 16, bottom: 8),
                        child: Row(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: t.ink,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                FtGlyph.glyphFor(username).toUpperCase(),
                                style: FlowText.titleLarge.copyWith(
                                  color: t.ground,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    username,
                                    style: FlowText.titleLarge.copyWith(
                                      color: t.ink,
                                    ),
                                  ),
                                  ListenableBuilder(
                                    listenable: app.autoSync,
                                    builder: (context, _) =>
                                        syncBadge(context, app),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (signedIn) ...[
                      const FtSectionHeader('数据'),
                      FtGroup(
                        children: [
                          FtListItem(
                            key: const Key('me-import'),
                            feature: true,
                            leading: const FtGlyph(
                              '钱',
                              size: FtGlyphSize.large,
                            ),
                            title: '从钱迹导入',
                            subtitle: '把以前的账单搬进流迹，大约一分钟',
                            onTap: () =>
                                Navigator.pushNamed(context, '/data-tools'),
                          ),
                          FtListItem(
                            title: '导出账单',
                            value: 'Excel / JSON',
                            onTap: () => Navigator.pushNamed(
                              context,
                              '/data-tools',
                              arguments: 'export',
                            ),
                          ),
                          if (identity.online &&
                              identity.serverIdentity?.supports('mcp-v1') ==
                                  true)
                            FtListItem(
                              key: const Key('me-ai'),
                              title: '连接 AI',
                              subtitle: '让 AI 帮你查账和记账',
                              onTap: () => Navigator.pushNamed(
                                context,
                                '/ai-access',
                                arguments: book?.id,
                              ),
                            ),
                        ],
                      ),
                    ],
                    const FtSectionHeader('账本'),
                    FtGroup(
                      children: [
                        FtListItem(
                          key: const Key('me-current-book'),
                          title: '当前账本',
                          value: book?.name ?? '未选择',
                          onTap: onPickBook,
                        ),
                        FtListItem(
                          title: '账本、分类与标签',
                          value: book == null ? null : '$categories 个分类',
                          onTap: onManage,
                        ),
                        FtListItem(title: '预算', onTap: onBudget),
                      ],
                    ),
                    const FtSectionHeader('记录'),
                    FtGroup(
                      children: [
                        FtListItem(title: '没记完的账单', onTap: onDrafts),
                        FtListItem(title: '随手备注', onTap: onNotes),
                      ],
                    ),
                    const FtSectionHeader('通用'),
                    FtGroup(
                      children: [
                        FtListItem(
                          key: const Key('open-settings'),
                          title: '设置',
                          subtitle: '外观、显示、功能开关和应用保护',
                          onTap: () =>
                              Navigator.pushNamed(context, '/settings'),
                        ),
                        if (signedIn)
                          ListenableBuilder(
                            listenable: app.autoSync,
                            builder: (context, _) => FtListItem(
                              title: '同步与备份',
                              value: app.autoSync.label,
                              onTap: () =>
                                  Navigator.pushNamed(context, '/sync'),
                            ),
                          ),
                        if (signedIn)
                          FtListItem(
                            title: '账号与登录设备',
                            onTap: () =>
                                Navigator.pushNamed(context, '/account'),
                          ),
                        FtListItem(
                          title: '帮助与反馈',
                          subtitle: '本机诊断、界面组件',
                          onTap: () => _help(context),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _help(BuildContext context) => showFtSheet<void>(
    context,
    title: '帮助与反馈',
    builder: (sheet) => Column(
      children: [
        FtPickItem(
          title: '本机诊断',
          subtitle: '查看连接与同步记录，复制给开发者',
          onTap: () {
            Navigator.pop(sheet);
            Navigator.pushNamed(context, '/diagnostics');
          },
        ),
        FtPickItem(
          title: '界面组件',
          subtitle: '流迹使用的全部控件样式',
          onTap: () {
            Navigator.pop(sheet);
            Navigator.pushNamed(context, '/ui-gallery');
          },
        ),
        FtPickItem(
          title: '开源许可',
          onTap: () {
            Navigator.pop(sheet);
            showLicensePage(context: context, applicationName: '流迹');
          },
        ),
      ],
    ),
  );
}

/// 应用里统一的同步状态徽标。点按打开同步页。
Widget syncBadge(BuildContext context, AppController app) {
  final sync = app.autoSync;
  final state = switch (sync.phase) {
    AutoSyncPhase.syncing => FtSyncState.syncing,
    AutoSyncPhase.attention => FtSyncState.attention,
    AutoSyncPhase.offline => FtSyncState.offline,
    AutoSyncPhase.idle =>
      sync.pending > 0 ? FtSyncState.pending : FtSyncState.synced,
  };
  return FtSyncBadge(
    key: const Key('sync-badge'),
    state: state,
    text: app.identity == null ? '仅本机' : sync.label,
    onTap: app.identity == null
        ? null
        : () => Navigator.pushNamed(context, '/sync'),
  );
}
