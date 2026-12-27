import 'package:flutter/material.dart';

import '../../core/network/api_failure.dart';
import '../../data/ai_access/ai_access.dart';
import '../../ui/ui.dart';
import 'ai_labels.dart';

typedef _Created = ({String secret, AiKey key});

/// 创建密钥；完成后换成只显示一次的结果。明文只在这个页面的内存里。
class AiKeyCreatePage extends StatefulWidget {
  const AiKeyCreatePage({
    required this.ai,
    required this.grantable,
    this.bookId,
    super.key,
  });
  final AiAccess ai;
  final List<String> grantable;
  final String? bookId;
  @override
  State<AiKeyCreatePage> createState() => _AiKeyCreatePageState();
}

class _AiKeyCreatePageState extends State<AiKeyCreatePage> {
  final _name = TextEditingController();
  late final _bookList = widget.ai.identity.books;
  AiPreset _preset = AiPreset.readOnly;
  Set<String> _permissions = AiPreset.readOnly.permissions;
  bool _all = false;
  int _days = 90;
  bool _busy = false;
  String? _error;
  _Created? _created;
  late final Set<String> _books = {
    if (_bookList.any((book) => book.id == widget.bookId))
      widget.bookId!
    else if (_bookList.isNotEmpty)
      _bookList.first.id,
  };

  bool get _full => AiPreset.of(_permissions, allBooks: _all) == AiPreset.full;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _choose(AiPreset preset) => setState(() {
    if (preset == AiPreset.full) {
      _all = true;
    } else if (_preset == AiPreset.full) {
      _all = false;
    }
    _preset = preset;
    if (preset != AiPreset.custom) {
      _permissions = {
        ...preset.permissions,
        // An older server does not know this one.
        if (preset == AiPreset.full &&
            widget.grantable.contains(AiPermission.favorsRead))
          AiPermission.favorsRead,
      };
    }
  });

  void _toggle(String permission) => setState(() {
    _permissions = togglePermission(_permissions, permission);
    _preset = AiPreset.of(_permissions, allBooks: _all);
  });

  void _pickBook(String id, bool on) => setState(() {
    on ? _books.add(id) : _books.remove(id);
  });

  void _pickAll(bool on) => setState(() {
    _all = on;
    _preset = AiPreset.of(_permissions, allBooks: _all);
  });

  bool _waiting(String permission) =>
      permission == AiPermission.delete &&
      _permissions.intersection(AiPermission.editing).isEmpty;

  Future<_Created> _send([String? password]) => widget.ai.create(
    name: _name.text.trim().isEmpty ? 'AI 助手' : _name.text.trim(),
    permissions: _permissions,
    allBooks: _all,
    bookIds: _books,
    days: _days,
    password: password,
  );

  Future<void> _submit() async {
    if (_busy) return;
    if (!_all && _books.isEmpty) {
      setState(() => _error = '请选择至少一个账本。');
      return;
    }
    setState(() => _error = null);
    if (_full) {
      final created = await showDialog<_Created>(
        context: context,
        builder: (_) =>
            _FullAccessDialog(create: _send, permissions: _permissions),
      );
      if (mounted && created != null) setState(() => _created = created);
      return;
    }
    final risks = [
      for (final permission in AiPermission.all)
        if (_permissions.contains(permission) &&
            aiPermissionText[permission]!.$3 != null)
          permission,
    ];
    if (risks.isNotEmpty) {
      final agreed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('这把密钥有这些风险'),
          content: _Risks(risks),
          actions: [
            FtButton.text('取消', onPressed: () => Navigator.pop(context)),
            FtButton(
              '我知道了，创建',
              key: const Key('ai-risk-agree'),
              onPressed: () => Navigator.pop(context, true),
            ),
          ],
        ),
      );
      if (agreed != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final created = await _send();
      if (mounted) setState(() => _created = created);
    } catch (error) {
      if (mounted) setState(() => _error = _createFailure(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final created = _created;
    if (created != null) return _result(context, created);
    final presets = [
      for (final preset in AiPreset.values)
        if (widget.grantable.toSet().containsAll(preset.permissions)) preset,
    ];
    return FtTopPage(
      title: '连接 AI',
      listKey: const Key('ai-key-form'),
      figure: FtTopFigure(
        lead: _preset.label,
        value: '${_permissions.length}',
        unit: '项',
        text: switch (_preset) {
          AiPreset.readOnly => '只能看账单，什么都改不了',
          AiPreset.daily => '能看、能记、能改，不能删',
          AiPreset.full => '什么都能做，包括删除和导出整本账',
          AiPreset.custom => '按你点亮的来',
        },
      ),
      picture: FtLamps(
        key: const Key('ai-lamps'),
        lamps: aiLamps(
          widget.grantable,
          _permissions,
          fixed: {
            AiPermission.billsRead,
            if (_waiting(AiPermission.delete)) AiPermission.delete,
          },
        ),
        onToggle: (permission) => _toggle(permission as String),
      ),
      options: FtOptions<AiPreset>(
        options: [
          for (final preset in presets)
            FtOption(
              preset,
              preset.label,
              key: ValueKey('ai-preset-${preset.name}'),
            ),
        ],
        selected: _preset,
        onSelected: _choose,
      ),
      bottom: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error != null) FtBanner(danger: true, message: _error!),
          FtActionBar(
            button: FtButton(
              '创建密钥',
              key: const Key('ai-key-create'),
              busy: _busy,
              expand: true,
              onPressed: _submit,
            ),
          ),
        ],
      ),
      children: [
        FtSplit(
          columns: [
            [
              FtBlock(
                '它能做什么',
                children: [
                  for (final permission in widget.grantable)
                    _permission(permission),
                ],
              ),
            ],
            [
              FtBlock(
                '这把密钥',
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: FlowSpace.x2),
                    child: TextField(
                      key: const Key('ai-key-name'),
                      controller: _name,
                      maxLength: 60,
                      decoration: const InputDecoration(
                        labelText: '名字',
                        hintText: '例如：书房电脑',
                        counterText: '',
                      ),
                    ),
                  ),
                  FtOptionItem<int>(
                    title: '能用多久',
                    value: _days,
                    options: const [
                      FtOption(30, '30 天'),
                      FtOption(90, '90 天'),
                      FtOption(365, '1 年'),
                    ],
                    onChanged: (days) => setState(() => _days = days),
                  ),
                ],
              ),
              FtBlock(
                '能用哪些账本',
                children: [
                  for (final book in _bookList)
                    FtSwitchItem(
                      key: ValueKey('ai-book-${book.id}'),
                      title: book.name,
                      subtitle: book.role == 'viewer' ? '你在这个账本里只能查看' : null,
                      value: _all || _books.contains(book.id),
                      onChanged: _all ? null : (on) => _pickBook(book.id, on),
                    ),
                  FtSwitchItem(
                    key: const Key('ai-book-all'),
                    title: '全部账本',
                    subtitle: '包括以后新建的',
                    value: _all,
                    onChanged: _pickAll,
                  ),
                ],
              ),
            ],
          ],
        ),
        const FtFoot('AI 查到的账会发给你连接的 AI 服务商。'),
      ],
    );
  }

  Widget _permission(String permission) {
    final (name, description, risk) = aiPermissionText[permission]!;
    final on = _permissions.contains(permission);
    final waiting = _waiting(permission);
    return FtSwitchItem(
      key: ValueKey('ai-permission-$permission'),
      title: name,
      subtitle: waiting ? '先允许一项修改，才能允许删除' : description,
      warning: on ? risk : null,
      value: on,
      onChanged: permission == AiPermission.billsRead || waiting
          ? null
          : (_) => _toggle(permission),
    );
  }

  Widget _result(BuildContext context, _Created created) => FtTopPage(
    title: '连接 AI',
    listKey: const Key('ai-key-made'),
    maxWidth: FlowLayout.readable,
    figure: const FtTopFigure(lead: '密钥好了', text: '只显示这一次，离开后就看不到了'),
    picture: FtLamps(lamps: aiLamps(AiPermission.all, created.key.permissions)),
    bottom: FtActionBar(
      button: FtButton(
        '我存好了',
        key: const Key('ai-key-saved'),
        expand: true,
        onPressed: () => Navigator.pop(context),
      ),
    ),
    children: [
      FtBlock(
        '填进你的 AI 客户端',
        note: created.key.name,
        children: [
          FtSecret(label: '地址', value: '${widget.ai.address}'),
          FtSecret(
            key: const Key('ai-key-secret'),
            label: '密钥',
            value: created.secret,
          ),
        ],
      ),
      const FtFoot('客户端要填请求头时，名称写 Authorization，内容写 Bearer、一个空格，再加密钥。'),
    ],
  );
}

/// A lost answer may still have created a key nobody has seen.
String _createFailure(Object error) => error is ApiFailure && error.offline
    ? '没有收到服务器的答复。请回到密钥列表看看，如果多出一把没见过的，先停用它再重新创建。'
    : aiFailureText(error);

class _Risks extends StatelessWidget {
  const _Risks(this.permissions);
  final List<String> permissions;
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final permission in permissions)
        if (aiPermissionText[permission] case (final name, _, final risk?))
          Padding(
            padding: const EdgeInsets.only(bottom: FlowSpace.x3),
            child: Text.rich(
              TextSpan(
                text: '$name\n',
                style: FlowText.bodyStrong.copyWith(color: context.ft.ink),
                children: [
                  TextSpan(
                    text: risk,
                    style: FlowText.caption.copyWith(color: context.ft.ink2),
                  ),
                ],
              ),
            ),
          ),
    ],
  );
}

class _FullAccessDialog extends StatefulWidget {
  const _FullAccessDialog({required this.create, required this.permissions});
  final Set<String> permissions;
  final Future<_Created> Function(String password) create;
  @override
  State<_FullAccessDialog> createState() => _FullAccessDialogState();
}

class _FullAccessDialogState extends State<_FullAccessDialog> {
  final _password = TextEditingController();
  bool _busy = false, _details = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_password.text.isEmpty) {
      setState(() => _error = '请输入登录密码。');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final created = await widget.create(_password.text);
      if (mounted) Navigator.pop(context, created);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _createFailure(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final text = FlowText.body.copyWith(color: t.ink);
    // Leaving while the answer is on its way would lose the only copy.
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        scrollable: true,
        icon: Icon(Icons.warning_amber_rounded, color: t.danger),
        title: Text(
          '这把密钥可以操作你的全部账本',
          style: FlowText.title.copyWith(color: t.danger),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'AI 可以查看、修改和删除账单，管理账户、账本和成员，还能导出整本账。创建后，它做这些事不会再逐次问你。',
              style: text,
            ),
            const SizedBox(height: FlowSpace.x3),
            Text('账单备注、导入的文件里如果有误导性的文字，AI 可能会照着做。', style: text),
            const SizedBox(height: FlowSpace.x3),
            Text('只在你信任的设备和 AI 客户端里使用。', style: text),
            Align(
              alignment: Alignment.centerLeft,
              child: FtTextAction(
                _details ? '收起风险' : '查看全部风险',
                onPressed: () => setState(() => _details = !_details),
              ),
            ),
            if (_details)
              _Risks([
                for (final permission in AiPermission.all)
                  if (widget.permissions.contains(permission) &&
                      aiPermissionText[permission]!.$3 != null)
                    permission,
              ]),
            const SizedBox(height: FlowSpace.x2),
            TextField(
              key: const Key('ai-full-password'),
              controller: _password,
              enabled: !_busy,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: '登录密码',
                errorText: _error,
                errorMaxLines: 4,
              ),
              onSubmitted: (_) => _submit(),
            ),
          ],
        ),
        actions: [
          FtButton.text(
            '取消',
            onPressed: _busy ? null : () => Navigator.pop(context),
          ),
          FtButton.danger(
            '创建这把密钥',
            key: const Key('ai-full-create'),
            busy: _busy,
            onPressed: _submit,
          ),
        ],
      ),
    );
  }
}
