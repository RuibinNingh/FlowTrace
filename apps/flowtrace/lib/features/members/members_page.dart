import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/network/api_failure.dart';
import '../../data/members/book_members.dart';
import '../../ui/ui.dart';
import '../shared/account_guard.dart';

const _roleText = {'owner': '管这本账', 'editor': '能记账', 'viewer': '只能看'};
const _roleOptions = [FtOption('editor', '记账'), FtOption('viewer', '只看')];

String memberFailureText(Object error) => switch (error) {
  ApiFailure(code: 'book_owner_required') => '只有管这本账的人能这样做。',
  ApiFailure(code: 'book_owner_protected') => '管这本账的人不能移出，也不能改成别的。',
  ApiFailure(code: 'book_invite_invalid') => '邀请码不对，或者已经用过、过期了。',
  ApiFailure(code: 'book_already_owned') => '这本就是你自己的账，不用加入。',
  ApiFailure(code: 'scope_forbidden') => '这本账你已经看不到了。',
  ApiFailure(code: 'not_found') => '对方已经不在这本账里了。',
  ApiFailure(code: 'validation_error') => '邀请码不对，请整段复制过来。',
  ApiFailure(:final message) => message,
  _ => '没有完成，请检查网络后再试。',
};

/// 「一起记的人」：谁在这本账里、能做什么，邀请和加入。
///
/// 只能联网用：谁能做什么由服务器说了算，设备上不留成员名单。
class MembersPage extends StatelessWidget {
  const MembersPage({required this.app, required this.bookId, super.key});
  final AppController app;
  final String bookId;
  @override
  Widget build(BuildContext context) => AccountGuard(
    app: app,
    title: '一起记的人',
    builder: (_) => _Members(app: app, bookId: bookId),
  );
}

class _Members extends StatefulWidget {
  const _Members({required this.app, required this.bookId});
  final AppController app;
  final String bookId;
  @override
  State<_Members> createState() => _MembersState();
}

class _MembersState extends State<_Members> {
  late final _api = BookMembers(widget.app.identity!);
  final _code = TextEditingController();
  late String _book = widget.bookId;
  List<BookMember>? _people;
  String? _who, _error, _joinError;
  bool _busy = false, _asking = false;
  String _role = 'editor';
  BookInvitation? _invitation;

  /// Answers for a book that is no longer shown are dropped.
  int _turn = 0;

  String get _me => widget.app.identity?.account?.userId ?? '';
  String get _bookName =>
      widget.app.identity?.books
          .where((book) => book.id == _book)
          .firstOrNull
          ?.name ??
      '这本账';
  bool get _owner =>
      _people?.any((p) => p.userId == _me && p.role == 'owner') == true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final turn = ++_turn, book = _book;
    try {
      final people = await _api.list(book);
      if (!mounted || turn != _turn) return;
      setState(() {
        _people = people;
        _error = null;
        if (!people.any((p) => p.userId == _who)) _who = null;
      });
    } catch (error) {
      if (!mounted || turn != _turn) return;
      setState(() {
        _error =
            error is ApiFailure &&
                (error.code == 'scope_forbidden' || error.code == 'not_found')
            ? '这本账还没同步到服务器，或者你已经看不到它了。'
            : memberFailureText(error);
      });
    }
  }

  void _open(String book) {
    if (book == _book || _busy) return;
    setState(() {
      _book = book;
      _people = null;
      _who = _error = null;
      _asking = false;
      _invitation = null;
    });
    _load();
  }

  Future<bool> _do(Future<void> Function() action, String done) async {
    if (_busy) return false;
    setState(() => _busy = true);
    var worked = false;
    try {
      await action();
      worked = true;
      if (mounted) showFtToast(context, done);
    } catch (error) {
      if (mounted) showFtToast(context, memberFailureText(error));
    }
    if (mounted) {
      await _load();
      if (mounted) setState(() => _busy = false);
    }
    return worked;
  }

  Future<void> _invite() async {
    if (_busy) return;
    final book = _book;
    setState(() => _busy = true);
    try {
      final made = await _api.invite(book, role: _role);
      if (mounted && _book == book) setState(() => _invitation = made);
    } catch (error) {
      if (mounted) showFtToast(context, memberFailureText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove(BookMember person) async {
    if (!await showFtConfirm(
          context,
          title: '把「${person.username}」移出这本账？',
          message: '对方以后看不到也不能再记。已经记下的账都留着。',
          confirm: '移出',
        ) ||
        !mounted) {
      return;
    }
    await _do(
      () => _api.remove(_book, person.userId),
      '已把${person.username}移出',
    );
  }

  Future<void> _join() async {
    final code = _code.text.trim();
    if (_busy) return;
    if (code.length < 20 || code.length > 128) {
      setState(() => _joinError = '邀请码不完整，请整段粘贴。');
      return;
    }
    setState(() {
      _busy = true;
      _joinError = null;
    });
    String? joined;
    try {
      joined = await _api.join(code);
      // Only now is the code of no more use.
      _code.clear();
    } catch (error) {
      if (mounted) setState(() => _joinError = memberFailureText(error));
    }
    if (joined != null) {
      try {
        await widget.app.identity?.loadOverview();
      } catch (_) {}
      unawaited(widget.app.autoSync.syncNow());
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (joined == null) return;
    showFtToast(context, '加入了，账单正在同步过来');
    if (joined == _book) {
      await _load();
    } else {
      _open(joined);
    }
  }

  // ---------------------------------------------------------------- 页面

  Widget _picture(List<BookMember> people) => FtShelf(
    onAdd: _owner && !_busy ? () => setState(() => _asking = true) : null,
    addLabel: '邀请一个人',
    children: FtDrop(
      selected: _who,
      onSelected: (id) => setState(() => _who = id as String),
      radius: 9,
      outset: 4,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final (i, person) in people.indexed) ...[
            if (i > 0) const SizedBox(width: 5),
            FtDropSpot(
              value: person.userId,
              child: FtSpine(
                name: person.userId == _me ? '我' : person.username,
                weight: person.role == 'viewer' ? .1 : .45,
                faded: person.role == 'viewer',
                selected: person.userId == _who,
                onTap: () => setState(
                  () => _who = _who == person.userId ? null : person.userId,
                ),
              ),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _person(BookMember person) {
    final t = context.ft, open = person.userId == _who;
    final manage = _owner && person.role != 'owner';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FtLine(
          key: ValueKey('member-${person.userId}'),
          title: person.userId == _me
              ? '${person.username}（我）'
              : person.username,
          amount: '',
          note: _roleText[person.role] ?? '',
          expanded: manage ? open : null,
          onTap: () => setState(() => _who = open ? null : person.userId),
        ),
        FtMore(
          open: open,
          child: !manage
              ? Padding(
                  padding: const EdgeInsets.only(bottom: FlowSpace.x3),
                  child: Text(
                    person.role == 'owner' ? '能改账本设置，也能邀请和移出别人' : '要改动请找管这本账的人',
                    style: FlowText.caption.copyWith(color: t.ink2),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FtOptionItem<String>(
                      key: ValueKey('member-role-${person.userId}'),
                      title: '可以',
                      value: person.role,
                      options: _roleOptions,
                      onChanged: _busy
                          ? null
                          : (role) => _do(
                              () => _api.changeRole(_book, person.userId, role),
                              '${person.username}现在${_roleText[role]}',
                            ),
                    ),
                    FtDoing(
                      children: [
                        FtButton.danger(
                          '移出这本账',
                          key: ValueKey('member-remove-${person.userId}'),
                          onPressed: _busy ? null : () => _remove(person),
                        ),
                      ],
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _inviteBlock() {
    final made = _invitation;
    return FtBlock(
      '邀请一个人',
      note: '7 天内有效',
      children: [
        FtOptionItem<String>(
          key: const Key('member-invite-role'),
          title: '对方可以',
          value: _role,
          options: _roleOptions,
          onChanged: _busy
              ? null
              : (role) => setState(() {
                  _role = role;
                  _invitation = null;
                }),
        ),
        if (made != null)
          FtSecret(
            label: '邀请码，只能用一次，关掉就看不到了',
            value: made.code,
            copied: '邀请码已复制',
            valueKey: const Key('member-invite-code'),
          ),
        const FtFoot('对方登录后，在「一起记的人」里填上邀请码，就能看到这本账。你的账户余额不会给对方看。'),
      ],
    );
  }

  Widget _joinBlock() => FtBlock(
    '加入别人的账本',
    children: [
      const SizedBox(height: FlowSpace.x3),
      TextField(
        key: const Key('member-join-code'),
        controller: _code,
        enabled: !_busy,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(labelText: '邀请码', errorText: _joinError),
        onSubmitted: (_) => _join(),
      ),
      FtDoing(
        children: [
          FtButton.quiet(
            '加入',
            key: const Key('member-join'),
            onPressed: _busy ? null : _join,
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final identity = widget.app.identity!;
    final people = _people;
    final who = people?.where((p) => p.userId == _who).firstOrNull;
    final online = identity.online;
    final String lead, value, text;
    if (who != null) {
      lead = who.userId == _me ? '我' : who.username;
      value = '';
      text = _roleText[who.role] ?? '';
    } else {
      lead = _bookName;
      value = people == null ? '' : '${people.length}';
      text = people == null
          ? _error ?? (online ? '正在看有谁' : '联网后能看')
          : people.length < 2
          ? '现在只有你在记'
          : '${people.where((p) => p.role != 'viewer').length} 人能记账';
    }
    return FtTopPage(
      title: '一起记的人',
      listKey: const Key('members'),
      id: _book,
      figure: FtTopFigure(
        lead: lead,
        value: value,
        unit: value.isEmpty ? null : '人',
        text: text,
        turn: '$_book$_who${people == null}',
      ),
      picture: people == null ? null : _picture(people),
      options: identity.books.length < 2
          ? null
          : FtOptions<String>(
              options: [
                for (final book in identity.books)
                  FtOption(
                    book.id,
                    book.name,
                    key: ValueKey('members-book-${book.id}'),
                  ),
              ],
              selected: _book,
              onSelected: _open,
            ),
      bottom: people == null || !_owner
          ? null
          : FtActionBar(
              button: FtButton(
                !_asking
                    ? '邀请一个人'
                    : _invitation == null
                    ? '生成邀请码'
                    : '换一个邀请码',
                key: const Key('member-invite'),
                expand: true,
                busy: _busy,
                onPressed: _asking
                    ? _invite
                    : () => setState(() => _asking = true),
              ),
            ),
      onRefresh: _load,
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
              if (people != null)
                FtBlock('谁在记', children: people.map(_person).toList()),
            ],
            [if (_asking && _owner) _inviteBlock(), _joinBlock()],
          ],
        ),
      ],
    );
  }
}
