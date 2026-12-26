import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/ai_access/ai_access.dart';
import '../../ui/ui.dart';
import '../shared/account_guard.dart';
import 'ai_key_create_page.dart';
import 'ai_labels.dart';
import 'ai_log_page.dart';

/// 「连接 AI」：每把密钥能做什么、AI 改过什么、再连一个。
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

  /// 点开的那一把，灯显示的也是它。
  String? _open;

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
        builder: (_) => AccountGuard(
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

  Future<void> _stop(AiKey key) async {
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

  @override
  Widget build(BuildContext context) {
    final keys = _keys;
    final now = DateTime.now();
    final active = [...?keys?.where((key) => key.active)];
    final shown =
        active.where((key) => key.id == _open).firstOrNull ??
        active.firstOrNull;
    return FtTopPage(
      title: '连接 AI',
      listKey: const Key('ai-access'),
      figure: keys == null
          ? FtTopFigure(
              lead: _error == null ? '正在读取' : '暂时读不到',
              text: '让 AI 帮你查账和记账',
            )
          : shown == null
          ? const FtTopFigure(lead: '还没连接', text: '让 AI 帮你查账和记账，它只能做你点亮的事')
          : FtTopFigure(
              lead: shown.name,
              value: '${shown.permissions.length}',
              unit: '项',
              turn: shown.id,
              text:
                  '亮着的它才能做，${shown.lastUsedAt == null ? '还没用过' : '${aiTime(shown.lastUsedAt!, now)} 用过'}',
            ),
      picture: FtLamps(
        lamps: aiLamps(AiPermission.all, shown?.permissions ?? const {}),
      ),
      bottom: FtActionBar(
        button: FtButton(
          active.isEmpty ? '连接一个 AI' : '再连一个',
          key: const Key('ai-key-new'),
          expand: true,
          onPressed: keys == null ? null : _create,
        ),
      ),
      children: [
        if (_error != null)
          FtBanner(
            danger: true,
            message: _error!,
            action: '重试',
            onAction: _load,
          ),
        FtSplit(
          columns: [
            [
              FtBlock(
                '密钥',
                note: '随时可以停用',
                children: [
                  if (keys == null || keys.isEmpty)
                    _say(
                      keys != null
                          ? '还没有密钥'
                          : _error == null
                          ? '正在读取…'
                          : '暂时读不到密钥',
                    )
                  else
                    for (final key in [
                      ...active,
                      ...keys.where((key) => !key.active),
                    ])
                      ..._key(key, now),
                ],
              ),
            ],
            [AiLog(app: widget.app, ai: _ai)],
          ],
        ),
        const FtFoot('密钥填进支持 MCP 的 AI 客户端里用。AI 查到的账会发给你连接的 AI 服务商。'),
      ],
    );
  }

  Widget _say(String text) => FtPad(
    top: FlowSpace.x1,
    child: Text(
      text,
      style: FlowText.bodySmall.copyWith(color: context.ft.ink2),
    ),
  );

  List<Widget> _key(AiKey key, DateTime now) {
    final open = _open == key.id;
    return [
      FtLine(
        key: ValueKey('ai-key-${key.id}'),
        title: key.name,
        note: AiPreset.of(key.permissions, allBooks: key.allBooks).label,
        amount: switch (key.status) {
          'active' => '到${aiDay(key.expiresAt, now)}',
          'expired' => '已过期',
          _ => '已停用',
        },
        tone: key.active ? FtTone.neutral : FtTone.muted,
        expanded: open,
        onTap: () => setState(() => _open = open ? null : key.id),
      ),
      FtMore(
        open: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FtListItem(title: '能做的', subtitle: _permissions(key)),
            FtListItem(title: '账本', value: aiBooksLabel(key, _books)),
            FtListItem(title: '有效期', value: '到${aiDate(key.expiresAt)}'),
            FtListItem(
              title: '上次用',
              value: key.lastUsedAt == null
                  ? '还没用过'
                  : aiTime(key.lastUsedAt!, now),
            ),
            FtListItem(title: '密钥结尾', value: key.hint),
            if (key.active)
              FtDoing(
                children: [
                  FtButton.danger(
                    '停用这把密钥',
                    key: const Key('ai-key-stop'),
                    onPressed: () => _stop(key),
                  ),
                ],
              )
            else
              _say(key.status == 'expired' ? '已过期，不能再使用。' : '已停用，不能再使用。'),
            const SizedBox(height: FlowSpace.x2),
          ],
        ),
      ),
    ];
  }
}
