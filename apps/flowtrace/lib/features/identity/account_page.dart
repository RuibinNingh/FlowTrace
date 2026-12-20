import 'package:flutter/material.dart';

import '../../ui/ui.dart';

import '../../app/app_controller.dart';
import '../../core/network/api_failure.dart';
import '../settings/server_picker.dart';
import 'identity_controller.dart';

class AccountPage extends StatefulWidget {
  const AccountPage({required this.app, super.key});
  final AppController app;
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _form = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _invite = TextEditingController();
  bool _register = false;
  bool _submitting = false;
  bool _choosingServer = false;
  String? _error;
  IdentityController get identity => widget.app.identity!;

  String? _server;

  @override
  void initState() {
    super.initState();
    _server = identity.server?.toString();
    identity.addListener(_clearOnServerChange);
  }

  void _clearOnServerChange() {
    final next = identity.server?.toString();
    if (_server == next) return;
    _server = next;
    _choosingServer = false;
    _username.clear();
    _password.clear();
    _invite.clear();
    _error = null;
    _form.currentState?.reset();
  }

  Widget _serverForm() => Column(
    key: const Key('auth-server-form'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: ftPagePadding(
          context,
          top: FlowSpace.x6,
          bottom: FlowSpace.x4,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '选择服务器',
                style: FlowText.lead.copyWith(color: context.ft.ink),
              ),
            ),
            FtTextAction(
              '返回登录',
              onPressed: identity.busy
                  ? null
                  : () => setState(() => _choosingServer = false),
            ),
          ],
        ),
      ),
      ServerPicker(controller: widget.app),
    ],
  );

  @override
  void dispose() {
    identity.removeListener(_clearOnServerChange);
    _username.dispose();
    _password.dispose();
    _invite.dispose();
    super.dispose();
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await action();
    } on ApiFailure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (_) {
      if (mounted) setState(() => _error = '操作未完成，请稍后重试。');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    await _perform(() async {
      await identity.signIn(
        username: _username.text,
        password: _password.text,
        inviteToken: _register ? _invite.text : null,
      );
      _password.clear();
      _invite.clear();
    });
  }

  Future<bool> _confirm(String title, String body) async {
    final navigator = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<bool>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierColor:
          DialogTheme.of(context).barrierColor ??
          Theme.of(context).dialogTheme.barrierColor ??
          context.ft.scrim,
      traversalEdgeBehavior: TraversalEdgeBehavior.closedLoop,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          FtButton.text('取消', onPressed: () => Navigator.pop(context, false)),
          FtButton('确认', onPressed: () => Navigator.pop(context, true)),
        ],
      ),
    );
    final result = await navigator.push(route);
    // A popped result precedes the reverse animation and modal semantics
    // barrier removal. Replace identity-dependent controls only after both
    // the barrier and its focus scope have left the overlay.
    await route.completed;
    return mounted && result == true;
  }

  String _role(String role) => switch (role) {
    'owner' => '所有者',
    'editor' => '可编辑',
    'viewer' => '只读',
    _ => '权限待确认',
  };

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: identity,
    builder: (context, _) {
      final t = context.ft;
      final account = identity.account;
      final disabled = _submitting || identity.busy;
      return Scaffold(
        appBar: FtTopBar(title: account == null ? '登录' : '账号与登录设备'),
        body: ListView(
          key: ValueKey(account?.sessionId ?? 'signed-out'),
          padding: const EdgeInsets.only(bottom: FlowSpace.x12),
          children: [
            FtReadable(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (identity.busy) const LinearProgressIndicator(),
                  if (_error != null || identity.message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: FlowSpace.x2),
                      child: FtBanner(
                        key: const Key('identity-message'),
                        danger: _error != null,
                        message: _error ?? identity.message!,
                      ),
                    ),
                  if (identity.credentialCleanupFailed)
                    Padding(
                      padding: ftPagePadding(context, bottom: FlowSpace.x2),
                      child: FtButton.quiet(
                        '重试清除保存的登录信息',
                        onPressed: disabled
                            ? null
                            : () => _perform(identity.retryCredentialCleanup),
                      ),
                    ),
                  if (account != null) ...[
                    Padding(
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
                              FtGlyph.glyphFor(account.username).toUpperCase(),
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
                                  account.username,
                                  key: const Key('signed-in-username'),
                                  style: FlowText.titleLarge.copyWith(
                                    color: t.ink,
                                  ),
                                ),
                                Text(
                                  identity.online
                                      ? '已登录 · ${identity.server}'
                                      : '离线，联网后需要重新验证',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: FlowText.captionSmall.copyWith(
                                    color: t.ink2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: ftPagePadding(context, top: 8),
                      child: Wrap(
                        spacing: FlowSpace.x2,
                        runSpacing: FlowSpace.x2,
                        children: [
                          FtButton.quiet(
                            identity.online ? '刷新账号资料' : '重新联网验证',
                            onPressed: disabled
                                ? null
                                : () => _perform(
                                    identity.online
                                        ? identity.loadOverview
                                        : () => identity.configure(
                                            identity.server!,
                                          ),
                                  ),
                          ),
                          FtButton.danger(
                            '退出登录',
                            key: const Key('sign-out'),
                            onPressed: disabled
                                ? null
                                : () async {
                                    if (await _confirm(
                                      '退出这台设备？',
                                      '没记完的内容仍保留在这台设备上。联网时会同时让这台设备的登录失效。',
                                    )) {
                                      await _perform(identity.signOut);
                                    }
                                  },
                          ),
                        ],
                      ),
                    ),
                    const FtSectionHeader('同步'),
                    FtGroup(
                      children: [
                        FtListItem(
                          title: '同步与备份',
                          subtitle: '自动同步、需要核对的记录和恢复备份',
                          onTap: () => Navigator.pushNamed(context, '/sync'),
                        ),
                      ],
                    ),
                  ],
                  if (!identity.online)
                    if (_choosingServer)
                      _serverForm()
                    else
                      Semantics(
                        key: const Key('login-controls'),
                        container: true,
                        explicitChildNodes: true,
                        child: _loginForm(disabled),
                      ),
                  if (identity.online) ...[
                    const FtSectionHeader('可访问的账本'),
                    if (identity.books.isEmpty)
                      Padding(
                        padding: ftPagePadding(context),
                        child: Text(
                          '还没有可访问的账本。',
                          style: FlowText.caption.copyWith(color: t.ink2),
                        ),
                      ),
                    FtGroup(
                      children: [
                        for (final book in identity.books)
                          FtListItem(
                            leading: FtGlyph.of(
                              book.name,
                              size: FtGlyphSize.small,
                            ),
                            title: book.name,
                            subtitle:
                                '${book.shared ? '共享账本' : '私人账本'} · ${_role(book.role)} · ${book.currency}',
                          ),
                      ],
                    ),
                    const FtSectionHeader('登录设备'),
                    FtGroup(
                      children: [
                        for (final session in identity.sessions)
                          FtListItem(
                            title: session.deviceName,
                            subtitle:
                                (session.id == account?.sessionId
                                    ? '这台设备 · '
                                    : '') +
                                (session.revoked
                                    ? '已失效'
                                    : '有效至 ${session.expiresAt.toLocal().toIso8601String().substring(0, 16).replaceFirst('T', ' ')}'),
                            trailing: session.revoked
                                ? null
                                : FtButton.text(
                                    '撤销',
                                    key: ValueKey(
                                      'revoke-session-${session.id}',
                                    ),
                                    onPressed: disabled
                                        ? null
                                        : () async {
                                            if (await _confirm(
                                              session.id == account?.sessionId
                                                  ? '让这台设备退出？'
                                                  : '让这台设备的登录失效？',
                                              '失效后它不能再同步；已经存在那台设备上的数据无法远程删除。',
                                            )) {
                                              await _perform(
                                                () => identity.revokeSession(
                                                  session.id,
                                                ),
                                              );
                                            }
                                          },
                                  ),
                          ),
                      ],
                    ),
                  ],
                  Padding(
                    padding: ftPagePadding(context, top: FlowSpace.x8),
                    child: Text(
                      '密码不会保存在这台设备上。换账号或服务器时，各自的数据分开保存。',
                      textAlign: TextAlign.center,
                      style: FlowText.captionSmall.copyWith(color: t.ink2),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );

  Widget _loginForm(bool disabled) => Padding(
    // Progress and status rows can change this child's position. Keep the
    // form's keyed ancestor stable instead of grafting its global-key subtree.
    key: const Key('auth-form-card'),
    padding: ftPagePadding(context, top: FlowSpace.x6),
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _register ? '用邀请码注册' : '登录你的账号',
            style: FlowText.lead.copyWith(color: context.ft.ink),
          ),
          const SizedBox(height: FlowSpace.x2),
          Text(
            '登录后，记的账会自动同步到你的其他设备。',
            style: FlowText.caption.copyWith(color: context.ft.ink2),
          ),
          const SizedBox(height: FlowSpace.x5),
          Align(
            alignment: Alignment.centerLeft,
            child: FtSegmented<bool>(
              segments: const [(false, '登录'), (true, '邀请码注册')],
              selected: _register,
              onChanged: disabled
                  ? null
                  : (value) => setState(() {
                      _register = value;
                      _error = null;
                    }),
            ),
          ),
          const SizedBox(height: FlowSpace.x2),
          Row(
            children: [
              Expanded(
                child: Text(
                  identity.server?.isOfficial == false
                      ? '自建服务器 · ${identity.server}'
                      : '官方服务器',
                  style: FlowText.caption.copyWith(color: context.ft.ink2),
                ),
              ),
              FtTextAction(
                '切换服务器',
                key: const Key('auth-server'),
                onPressed: disabled
                    ? null
                    : () => setState(() => _choosingServer = true),
              ),
            ],
          ),
          const SizedBox(height: FlowSpace.x3),
          TextFormField(
            key: const Key('auth-username'),
            controller: _username,
            enabled: !disabled,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: '用户名',
              helperText: '3–64位英文、数字、下划线、点或短横线',
            ),
            validator: (value) =>
                value == null ||
                    !RegExp(
                      r'^[A-Za-z0-9][A-Za-z0-9_.-]{2,63}$',
                    ).hasMatch(value.trim())
                ? '请输入符合格式的用户名'
                : null,
          ),
          const SizedBox(height: FlowSpace.x4),
          TextFormField(
            key: const Key('auth-password'),
            controller: _password,
            enabled: !disabled,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: '密码',
              helperText: '12–256个字符',
            ),
            validator: (value) =>
                value == null || value.length < 12 || value.length > 256
                ? '密码长度应为12–256个字符'
                : null,
            onFieldSubmitted: (_) => disabled ? null : _submit(),
          ),
          if (_register) ...[
            const SizedBox(height: FlowSpace.x4),
            TextFormField(
              key: const Key('auth-invite'),
              controller: _invite,
              enabled: !disabled,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(labelText: '一次性邀请码'),
              validator: (value) =>
                  value == null ||
                      value.trim().length < 20 ||
                      value.trim().length > 128
                  ? '请输入有效邀请码'
                  : null,
            ),
          ],
          const SizedBox(height: FlowSpace.x6),
          FtButton(
            disabled
                ? '正在处理…'
                : _register
                ? '兑换邀请码并注册'
                : '登录',
            key: const Key('submit-auth'),
            expand: true,
            onPressed: disabled ? null : _submit,
          ),
        ],
      ),
    ),
  );
}
