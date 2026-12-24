import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/ai_access/ai_access.dart';
import '../../ui/ui.dart';
import 'ai_key_create_page.dart';
import 'ai_labels.dart';
import 'ai_log_page.dart';

/// Hides a page as soon as the account it was opened for is no longer current.
class AiAccountGuard extends StatefulWidget {
  const AiAccountGuard({
    required this.app,
    required this.title,
    required this.builder,
    super.key,
  });
  final AppController app;
  final String title;
  final WidgetBuilder builder;
  @override
  State<AiAccountGuard> createState() => _AiAccountGuardState();
}

class _AiAccountGuardState extends State<AiAccountGuard> {
  late final _space = widget.app.identity?.accountSpace?.id;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.app, widget.app.identity]),
    builder: (context, _) =>
        _space == null || widget.app.identity?.accountSpace?.id != _space
        ? FtPage(
            title: widget.title,
            children: const [FtEmpty(title: '账号已切换', message: '请返回后重新打开。')],
          )
        : widget.builder(context),
  );
}

/// 「连接 AI」：密钥列表、操作记录入口、创建密钥。
class AiAccessPage extends StatefulWidget {
  const AiAccessPage({required this.app, this.bookId, super.key});
  final AppController app;

  /// The book a new key starts with.
  final String? bookId;
  @override
  State<AiAccessPage> createState() => _AiAccessPageState();
}

class _AiAccessPageState extends State<AiAccessPage> {
  late final _ai = AiAccess(widget.app.identity!);
  List<AiKey>? _keys;
  List<String> _grantable = const [];
  String? _error;

  Map<String, String> get _books => {
    for (final book in widget.app.identity?.books ?? const [])
      book.id: book.name,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final result = await _ai.keys();
      // Books may have been added since sign-in; the last known list will do.
      try {
        await widget.app.identity!.loadOverview();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _keys = result.keys;
        _grantable = result.grantable;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = aiFailureText(error));
    }
  }

  Future<void> _create() async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => AiAccountGuard(
          app: widget.app,
          title: '创建密钥',
          builder: (_) => AiKeyCreatePage(
            ai: _ai,
            grantable: _grantable,
            bookId: widget.bookId,
          ),
        ),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _open(AiKey key) async {
    final now = DateTime.now();
    final stop = await showFtSheet<bool>(
      context,
      title: key.name,
      builder: (sheet) => Padding(
        padding: ftPagePadding(sheet),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FtGroup(
              padding: EdgeInsets.zero,
              children: [
                FtListItem(
                  title: '权限',
                  subtitle: _permissions(key),
                  value: AiPreset.of(
                    key.permissions,
                    allBooks: key.allBooks,
                  ).label,
                ),
                FtListItem(title: '账本', value: aiBooksLabel(key, _books)),
                FtListItem(title: '有效期', value: '到 ${aiDate(key.expiresAt)}'),
                FtListItem(
                  title: '上次使用',
                  value: key.lastUsedAt == null
                      ? '还没用过'
                      : aiTime(key.lastUsedAt!, now),
                ),
                FtListItem(title: '密钥结尾', value: key.hint),
              ],
            ),
            const SizedBox(height: FlowSpace.x5),
            if (key.active)
              FtButton.danger(
                '停用这把密钥',
                key: const Key('ai-key-stop'),
                onPressed: () => Navigator.pop(sheet, true),
              )
            else
              Text(
                key.status == 'expired' ? '已过期，不能再使用。' : '已停用，不能再使用。',
                style: FlowText.caption.copyWith(color: sheet.ft.ink2),
              ),
          ],
        ),
      ),
    );
    if (stop != true || !mounted) return;
    if (!await showFtConfirm(
          context,
          title: '停用「${key.name}」？',
          message: 'AI 马上就不能再使用它，也不能恢复。已经记下的内容不受影响。',
          confirm: '停用',
        ) ||
        !mounted) {
      return;
    }
    try {
      await _ai.revoke(key.id);
      if (mounted) showFtToast(context, '已停用，AI 不能再使用这把密钥');
    } catch (error) {
      if (mounted) showFtToast(context, aiFailureText(error));
    }
    if (mounted) await _load();
  }

  static String _permissions(AiKey key) => [
    for (final permission in AiPermission.all)
      if (key.permissions.contains(permission))
        aiPermissionText[permission]!.$1,
  ].join('、');

  String _subtitle(AiKey key) => [
    AiPreset.of(key.permissions, allBooks: key.allBooks).label,
    aiBooksLabel(key, _books),
    switch (key.status) {
      'active' => '到 ${aiDate(key.expiresAt)}',
      'expired' => '已过期',
      _ => '已停用',
    },
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final keys = _keys;
    final now = DateTime.now();
    return FtPage(
      title: '连接 AI',
      listKey: const Key('ai-access'),
      children: [
        FtHeroBlock(
          children: [
            Text(
              '让 AI 帮你查账和记账',
              style: FlowText.leadSmall.copyWith(color: t.ink),
            ),
            const SizedBox(height: FlowSpace.x2),
            Text(
              '创建一把密钥，填进支持 MCP 的 AI 客户端。它只能做你允许的事，随时可以停用。',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
          ],
        ),
        if (_error != null)
          FtBanner(
            danger: true,
            message: _error!,
            action: '重试',
            onAction: _load,
          ),
        const FtSectionHeader('密钥'),
        if (keys == null)
          Padding(
            padding: ftPagePadding(context),
            child: Text(
              _error == null ? '正在读取…' : '暂时读不到密钥',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
          )
        else if (keys.isEmpty)
          Padding(
            padding: ftPagePadding(context),
            child: Text(
              '还没有密钥',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
          )
        else
          FtGroup(
            children: [
              for (final key in [
                ...keys.where((key) => key.active),
                ...keys.where((key) => !key.active),
              ])
                FtListItem(
                  key: ValueKey('ai-key-${key.id}'),
                  title: key.name,
                  subtitle: _subtitle(key),
                  value: !key.active
                      ? null
                      : key.lastUsedAt == null
                      ? '还没用过'
                      : aiTime(key.lastUsedAt!, now),
                  onTap: () => _open(key),
                ),
            ],
          ),
        const FtSectionHeader('记录'),
        FtGroup(
          children: [
            FtListItem(
              key: const Key('ai-log'),
              title: '操作记录',
              subtitle: 'AI 改过什么，7 天内可以撤销',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => AiAccountGuard(
                    app: widget.app,
                    title: '操作记录',
                    builder: (_) => AiLogPage(app: widget.app, ai: _ai),
                  ),
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: ftPagePadding(context, top: FlowSpace.x6),
          child: FtButton(
            '创建密钥',
            key: const Key('ai-key-new'),
            expand: true,
            onPressed: keys == null ? null : _create,
          ),
        ),
      ],
    );
  }
}
