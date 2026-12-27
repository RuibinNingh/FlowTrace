import 'package:flutter/material.dart';

import '../../ui/ui.dart';

import '../../app/app_controller.dart';
import '../../core/network/api_failure.dart';
import '../../data/people/people_models.dart';
import '../../data/people/people_source.dart';
import '../people/people_page.dart';
import '../people/people_shell.dart';
import '../settings/server_picker.dart';
import 'close_page.dart';
import 'identity_controller.dart';
import 'identity_models.dart';
import 'profile_boards.dart';

enum _Board { name, photo, password, devices, server }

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

  /// 正在看的那台设备。
  String? _device;
  String? _error;

  /// 刚才登录的账号正在等注销，还能反悔。
  ClosePending? _pending;
  _Board? _board;

  /// 服务器会改昵称和头像时才有。
  MyProfile? get _profile =>
      identity.online &&
          widget.app.people.has(PeopleFeature.profiles) &&
          widget.app.space?.id == identity.accountSpace?.id
      ? widget.app.people.profile
      : null;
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
    _pending = null;
    _form.currentState?.reset();
  }

  Widget _serverForm() => Column(
    key: const Key('auth-server-form'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FtPad(
        top: FlowSpace.x6,
        bottom: FlowSpace.x4,
        child: Row(
          children: [
            Expanded(
              child: Text(
                '选择服务器',
                style: FlowText.title.copyWith(color: context.ft.ink),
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
      _pending = null;
    });
    try {
      await action();
    } on ClosePending catch (pending) {
      if (mounted) setState(() => _pending = pending);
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

  /// 不注销了：撤销申请，用刚才填的登录名和密码接着登录。
  Future<void> _keep(ClosePending pending) => _perform(() async {
    await identity.keepAccount(
      username: _username.text,
      password: _password.text,
      closing: pending.closing,
    );
    _password.clear();
  });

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
    'owner' => '你管这本账',
    'editor' => '你能记账',
    'viewer' => '你只能看',
    _ => '权限待确认',
  };

  String _day(DateTime value) {
    final d = value.toLocal();
    return '${d.year == DateTime.now().year ? '' : '${d.year}年'}${d.month}月${d.day}日';
  }

  Future<void> _revoke(DeviceSession session, bool here) async {
    if (await _confirm(
      here ? '让这台设备退出？' : '让这台设备的登录失效？',
      '失效后它不能再同步；已经存在那台设备上的数据无法远程删除。',
    )) {
      await _perform(() => identity.revokeSession(session.id));
    }
  }

  /// 登录着的设备立在架子上，选中哪台就在下面打开哪台。
  Widget _shelf(IdentityAccount account) => FtShelf(
    children: FtDrop(
      selected: _device,
      onSelected: (id) => setState(() => _device = id as String),
      radius: 9,
      outset: 4,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, session)
              in identity.sessions.where((item) => !item.revoked).indexed) ...[
            if (i > 0) const SizedBox(width: 5),
            FtDropSpot(
              value: session.id,
              child: FtSpine(
                name: session.deviceName,
                weight: session.id == account.sessionId ? .6 : .2,
                selected: session.id == _device,
                onTap: () => setState(
                  () => _device = _device == session.id ? null : session.id,
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _sessionRow(DeviceSession session, bool here, bool disabled) {
    final open = session.id == _device;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FtLine(
          key: ValueKey('session-${session.id}'),
          title: session.deviceName,
          note: here
              ? '这台设备，登录到${_day(session.expiresAt)}'
              : '登录到${_day(session.expiresAt)}',
          amount: '',
          expanded: open,
          onTap: () => setState(() => _device = open ? null : session.id),
        ),
        FtMore(
          open: open,
          child: FtDoing(
            children: [
              FtButton.danger(
                here ? '让这台设备退出' : '让它退出',
                key: ValueKey('revoke-session-${session.id}'),
                onPressed: disabled ? null : () => _revoke(session, here),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _toggle(_Board board) =>
      setState(() => _board = _board == board ? null : board);

  /// 一本账是和谁一起记的。
  String _with(BookBrief book) {
    final people = widget.app.people.book(book.id);
    if (people == null) return book.shared ? '和别人一起记' : '';
    return [
      for (final member in people.inside)
        if (member.userId != identity.account?.userId)
          member.name ?? member.username ?? '',
    ].where((name) => name.isNotEmpty).join('、');
  }

  Widget _whoAmI(MyProfile me) => Row(
    children: [
      Semantics(
        button: true,
        label: '换头像',
        child: InkWell(
          key: const Key('profile-portrait'),
          customBorder: const CircleBorder(),
          onTap: () => _toggle(_Board.photo),
          child: faceOf(widget.app, me.userId, size: 76),
        ),
      ),
      const SizedBox(width: FlowSpace.x4),
      Expanded(
        child: FtTopFigure(
          lead: me.name,
          valueKey: const Key('signed-in-username'),
          text:
              '登录名 ${me.username}，'
              '${identity.server?.isOfficial == false ? '自建' : '官方'}服务器',
          inline: false,
        ),
      ),
    ],
  );

  List<Widget> _profiled(MyProfile me, IdentityAccount account, bool disabled) {
    final active = identity.sessions.where((item) => !item.revoked).toList();
    void done() {
      if (mounted) setState(() => _board = null);
    }

    FtTile tile(_Board board, String label, String value) => FtTile(
      key: ValueKey('account-${board.name}'),
      label: label,
      value: value,
      expanded: _board == board,
      onTap: () => _toggle(board),
    );
    final official = identity.server?.isOfficial != false;
    return [
      FtSplit(
        columns: [
          [
            FtBlock(
              '资料',
              children: [
                FtTiles(
                  children: [
                    tile(_Board.name, '昵称', me.name),
                    tile(
                      _Board.photo,
                      '头像',
                      me.avatarVersion == null ? '没放照片' : '照片',
                    ),
                    tile(_Board.password, '密码', '改密码'),
                    tile(_Board.devices, '登录的设备', '${active.length} 台'),
                    tile(_Board.server, '服务器', official ? '官方' : '自建'),
                    FtTile(
                      key: const Key('account-sync'),
                      label: '同步与备份',
                      value: '看看传好了没',
                      onTap: () => Navigator.pushNamed(context, '/sync'),
                    ),
                  ],
                ),
                FtMore(
                  open: _board != null,
                  child: switch (_board) {
                    _Board.name => NameBoard(
                      app: widget.app,
                      profile: me,
                      onDone: done,
                    ),
                    _Board.photo => PhotoBoard(
                      app: widget.app,
                      profile: me,
                      onDone: done,
                    ),
                    _Board.password => PasswordBoard(
                      app: widget.app,
                      onDone: done,
                    ),
                    _Board.devices => FtBoard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final session in active)
                            _sessionRow(
                              session,
                              session.id == account.sessionId,
                              disabled,
                            ),
                          Text(
                            '退出后不能再同步，但已经存在上面的账没法远程删掉。',
                            style: FlowText.caption.copyWith(
                              color: context.ft.ink2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _Board.server => FtBoard(
                      child: Text(
                        '${official ? '官方服务器' : '自建服务器'}，'
                        '${identity.server}。要换服务器，先退出登录。',
                        style: FlowText.bodySmall.copyWith(
                          color: context.ft.ink2,
                          height: 1.5,
                        ),
                      ),
                    ),
                    null => const SizedBox.shrink(),
                  },
                ),
                FtDoing(children: _leaving(disabled)),
                if (widget.app.people.has(PeopleFeature.close))
                  FtPad(
                    top: FlowSpace.x2,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: FtTextAction(
                        '注销账号',
                        key: const Key('account-close'),
                        onPressed: disabled
                            ? null
                            : () => Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      CloseAccountPage(app: widget.app),
                                ),
                              ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          [
            FtBlock(
              '能看到的账本',
              children: [
                if (identity.books.isEmpty) const FtFoot('还没有账本'),
                for (final book in identity.books)
                  FtLine(
                    key: ValueKey('account-book-${book.id}'),
                    title: book.name,
                    note: switch (_with(book)) {
                      '' => '只有我',
                      final names => names,
                    },
                    amount: book.currency == 'CNY' ? '' : book.currency,
                    onTap: () => openPeople(context, widget.app, book.id),
                  ),
              ],
            ),
          ],
        ],
      ),
    ];
  }

  List<Widget> _leaving(bool disabled) => [
    FtButton.quiet(
      identity.online ? '刷新' : '重新联网验证',
      onPressed: disabled
          ? null
          : () => _perform(
              identity.online
                  ? identity.loadOverview
                  : () => identity.configure(identity.server!),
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
  ];

  List<Widget> _signedIn(IdentityAccount account, bool disabled) {
    final active = identity.sessions.where((item) => !item.revoked).toList();
    final gone = identity.sessions.length - active.length;
    return [
      FtSplit(
        columns: [
          [
            if (identity.online)
              FtBlock(
                '登录的设备',
                note: gone == 0 ? null : '另有 $gone 台已经退出',
                children: [
                  for (final session in active)
                    _sessionRow(
                      session,
                      session.id == account.sessionId,
                      disabled,
                    ),
                ],
              ),
            if (identity.online)
              FtBlock(
                '能看到的账本',
                children: [
                  if (identity.books.isEmpty) const FtFoot('还没有账本'),
                  for (final book in identity.books)
                    FtLine(
                      title: book.name,
                      note: [
                        _role(book.role),
                        if (book.shared) '和别人一起记',
                      ].join('，'),
                      amount: book.currency == 'CNY' ? '' : book.currency,
                    ),
                ],
              ),
          ],
          [
            FtBlock(
              '账号',
              children: [
                FtListItem(
                  title: '服务器',
                  value: identity.server?.isOfficial == false
                      ? '自建，${identity.server}'
                      : '官方',
                ),
                FtListItem(
                  title: '同步与备份',
                  onTap: () => Navigator.pushNamed(context, '/sync'),
                ),
                const SizedBox(height: FlowSpace.x2),
                FtDoing(children: _leaving(disabled)),
              ],
            ),
          ],
        ],
      ),
    ];
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([identity, widget.app.people]),
    builder: (context, _) {
      final account = identity.account, me = _profile;
      final disabled = _submitting || identity.busy;
      final devices = identity.sessions.where((item) => !item.revoked).length;
      final form = !identity.online;
      return FtTopPage(
        key: ValueKey(account?.sessionId ?? 'signed-out'),
        title: account == null ? '流迹' : '账号',
        maxWidth: account == null ? 540 : FlowLayout.page,
        figure: account == null
            ? FtTopFigure(
                lead: _choosingServer
                    ? '用哪个服务器'
                    : _register
                    ? '开始记账'
                    : '欢迎回来',
                text: _choosingServer
                    ? '每个服务器的账号和账分开存'
                    : '登录后，记的账会自动出现在你的其他设备上',
                inline: false,
              )
            : me != null
            ? _whoAmI(me)
            : FtTopFigure(
                lead: account.username,
                valueKey: const Key('signed-in-username'),
                value: identity.online && devices > 0 ? '$devices' : '',
                unit: identity.online && devices > 0 ? '台设备' : null,
                text: identity.online ? '都登录着这个账号' : '离线，联网后需要重新验证',
              ),
        picture: account == null
            ? const FtSweep()
            : me == null && identity.online && devices > 0
            ? _shelf(account)
            : null,
        options: !form || _choosingServer
            ? null
            : FtOptions<bool>(
                options: const [
                  FtOption(false, '登录'),
                  FtOption(true, '用邀请码注册'),
                ],
                selected: _register,
                onSelected: disabled
                    ? null
                    : (value) => setState(() {
                        _register = value;
                        _error = null;
                        _pending = null;
                      }),
              ),
        children: [
          // One child: the form keeps its place while rows above it come and go.
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (identity.busy) const LinearProgressIndicator(),
              if (_pending case final pending?)
                Padding(
                  padding: const EdgeInsets.only(top: FlowSpace.x2),
                  child: FtBanner(
                    key: const Key('close-pending'),
                    message:
                        '这个账号申请了注销，${_day(pending.dueAt)}以后就清掉。'
                        '现在还能反悔，账都在。',
                    action: '不注销了',
                    onAction: disabled ? null : () => _keep(pending),
                  ),
                )
              else if (_error != null || identity.message != null)
                Padding(
                  padding: const EdgeInsets.only(top: FlowSpace.x2),
                  child: FtBanner(
                    key: const Key('identity-message'),
                    danger: _error != null,
                    message: _error ?? identity.message!,
                  ),
                ),
              if (identity.credentialCleanupFailed)
                FtPad(
                  bottom: FlowSpace.x2,
                  child: FtButton.quiet(
                    '重试清除保存的登录信息',
                    onPressed: disabled
                        ? null
                        : () => _perform(identity.retryCredentialCleanup),
                  ),
                ),
              if (account != null)
                ...me != null
                    ? _profiled(me, account, disabled)
                    : _signedIn(account, disabled),
              if (form)
                if (_choosingServer)
                  _serverForm()
                else
                  Semantics(
                    key: const Key('login-controls'),
                    container: true,
                    explicitChildNodes: true,
                    child: _loginForm(disabled),
                  ),
              FtPad(
                top: FlowSpace.x8,
                child: Text(
                  '密码不会保存在这台设备上。换账号或服务器时，各自的数据分开保存。',
                  textAlign: TextAlign.center,
                  style: FlowText.captionSmall.copyWith(color: context.ft.ink2),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );

  Widget _loginForm(bool disabled) => FtPad(
    // Progress and status rows can change this child's position. Keep the
    // form's keyed ancestor stable instead of grafting its global-key subtree.
    key: const Key('auth-form-card'),
    top: FlowSpace.x4,
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
