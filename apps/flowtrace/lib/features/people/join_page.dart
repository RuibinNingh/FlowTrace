import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/people/invite_link.dart';
import '../../data/people/people_models.dart';
import '../../data/people/people_source.dart';
import '../../ui/ui.dart';
import 'people_shell.dart';

/// 打开别人的邀请；没有给 [code] 时先让人粘贴。码只在内存里，不写到设备上。
Future<void> openInvite(
  BuildContext context,
  AppController app, {
  String? code,
}) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => JoinPage(app: app, code: code),
  ),
);

class JoinPage extends StatefulWidget {
  const JoinPage({required this.app, this.code, super.key});
  final AppController app;
  final String? code;
  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends State<JoinPage> with PeopleDoing {
  final _paste = TextEditingController();
  late String? _code = widget.code;
  InvitePreview? _found;
  String? _error, _wrong, _asked;
  bool _away = false;

  AppController get _app => widget.app;
  PeopleSource? get _source => _app.people.source;

  /// 登录着，而且连得上。
  bool get _signed => _app.identity == null || _app.identity!.online;

  @override
  void initState() {
    super.initState();
    _app.addListener(_changed);
    _app.identity?.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
  }

  @override
  void dispose() {
    _app.removeListener(_changed);
    _app.identity?.removeListener(_changed);
    _paste.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (!_signed || _app.identity?.busy == true || _app.switchingSpace) return;
    // Signed in just now: come back from the account page to the invitation.
    if (_away) {
      _away = false;
      final here = ModalRoute.of(context);
      if (here != null && !here.isCurrent) {
        Navigator.popUntil(context, (route) => route == here);
      }
    }
    unawaited(_load());
  }

  /// 每个账号看同一个邀请只问一次。
  Future<void> _load({bool again = false}) async {
    final code = _code, source = _source, space = _app.space;
    if (code == null || source == null || space == null) return;
    final key = '${space.id} $code';
    if (key == _asked && !again) return;
    _asked = key;
    setState(() {
      _found = null;
      _error = null;
    });
    try {
      source.bind(space);
      final found = await source.preview(code);
      if (mounted && key == _asked) setState(() => _found = found);
    } catch (error) {
      if (mounted && key == _asked) {
        setState(() => _error = peopleFailure(error));
      }
    }
  }

  void _read() {
    final link = readInvite(_paste.text), here = _app.identity?.server?.uri;
    if (link == null) {
      setState(() => _wrong = '没认出来，请把整条邀请链接粘贴过来。');
      return;
    }
    if (link.from != null && here != null && link.from!.host != here.host) {
      setState(() => _wrong = '这个邀请是另一个服务器（${link.from!.host}）的，要先登录那里的账号。');
      return;
    }
    _paste.clear();
    setState(() {
      _wrong = null;
      _code = link.code;
    });
    unawaited(_load());
  }

  Future<void> _join() async {
    final code = _code!;
    final done = await perform(() async {
      await _app.people.act((source) => source.join(code));
      try {
        await _app.identity?.loadOverview();
      } catch (_) {
        // The next sync brings the list up to date.
      }
    });
    if (!done || !mounted) return;
    _code = null;
    unawaited(_app.autoSync.syncNow());
    showFtToast(context, '加入了，账单正在同步过来');
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Widget _after() => FtBlock(
    '加入以后',
    children: [
      PeopleSay('大家看得到你在这本账里记的每一笔，还有你的昵称和头像。'),
      PeopleSay('看不到你的账户、余额，也看不到你别的账本。'),
      PeopleSay('每个人都一样，没有谁管着谁。想走的时候，可以带着自己的账退出。'),
    ],
  );

  @override
  Widget build(BuildContext context) {
    if (_code == null) {
      return FtTopPage(
        title: '邀请',
        maxWidth: 540,
        figure: const FtTopFigure(
          lead: '有人请你一起记',
          text: '把对方发来的链接或邀请码粘贴到这里',
          inline: false,
        ),
        children: [
          FtPad(
            top: FlowSpace.x5,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FtInputCell(
                  label: '邀请链接或邀请码',
                  controller: _paste,
                  fieldKey: const Key('join-paste'),
                  autofocus: true,
                  onChanged: (_) {
                    if (_wrong != null) setState(() => _wrong = null);
                  },
                  onSubmit: _read,
                ),
                if (_wrong != null)
                  Padding(
                    padding: const EdgeInsets.only(top: FlowSpace.x2),
                    child: Text(
                      _wrong!,
                      style: FlowText.caption.copyWith(
                        color: context.ft.danger,
                      ),
                    ),
                  ),
                const SizedBox(height: FlowSpace.x4),
                FtButton(
                  '看看是哪本账',
                  key: const Key('join-read'),
                  expand: true,
                  onPressed: _read,
                ),
              ],
            ),
          ),
          _after(),
        ],
      );
    }
    if (!_signed) {
      final waiting = _app.identity!.busy;
      return FtTopPage(
        title: '邀请',
        maxWidth: 540,
        figure: const FtTopFigure(
          lead: '有人请你一起记',
          text: '登录以后就能看到是哪本账',
          inline: false,
        ),
        children: [
          if (waiting) const LinearProgressIndicator(),
          FtPad(
            top: FlowSpace.x5,
            child: FtButton(
              '去登录',
              key: const Key('join-sign-in'),
              expand: true,
              onPressed: waiting
                  ? null
                  : () {
                      _away = true;
                      Navigator.pushNamed(context, '/account');
                    },
            ),
          ),
          PeopleSay('还没有账号的话，先向管这个服务器的人要一个注册邀请码，注册好再回来。'),
          _after(),
        ],
      );
    }
    final found = _found;
    if (found == null) {
      return FtTopPage(
        title: '邀请',
        maxWidth: 540,
        children: [
          if (_error == null)
            const LinearProgressIndicator()
          else
            FtEmpty(
              title: '这个邀请打不开',
              message: _error,
              action: '再试一次',
              onAction: () => _load(again: true),
              secondary: '换一个邀请',
              onSecondary: () => setState(() {
                _code = null;
                _error = _asked = null;
              }),
            ),
        ],
      );
    }
    final wide = FlowLayout.isWide(context);
    final day = momentWords(
      found.expiresAt,
      DateTime.now().toIso8601String().substring(0, 10),
    );
    return FtTopPage(
      title: '邀请',
      maxWidth: wide ? 640 : FlowLayout.page,
      figure: FtTopFigure(
        lead: found.already ? '你在里面了' : '${found.inviter}请你一起记',
        text: found.already
            ? '「${found.bookName}」已经在你的账本里'
            : '「${found.bookName}」，邀请到$day有效',
        inline: false,
      ),
      picture: FtFaces(
        people: [
          FtFacing(
            'by',
            found.inviter,
            FtFace(found.inviter, photo: found.photo, size: 64),
          ),
          if (!found.already)
            const FtFacing('me', '你', FtFace.blank(size: 64), faint: true),
        ],
      ),
      bottom: FtActionBar(
        caption: found.waiting ? '还要等那本账里的另一位点头，才能加入' : null,
        button: Row(
          children: [
            if (!found.already) ...[
              Expanded(
                child: FtButton.quiet(
                  '不加入',
                  key: const Key('join-no'),
                  expand: true,
                  onPressed: busy ? null : () => Navigator.pop(context),
                ),
              ),
              const SizedBox(width: FlowSpace.x3),
            ],
            Expanded(
              child: FtButton(
                found.already
                    ? '去看看'
                    : found.waiting
                    ? '再看看好了没'
                    : '加入',
                key: const Key('join-yes'),
                expand: true,
                busy: busy,
                onPressed: busy
                    ? null
                    : found.already
                    ? () => Navigator.of(
                        context,
                      ).popUntil((route) => route.isFirst)
                    : found.waiting
                    ? () => _load(again: true)
                    : _join,
              ),
            ),
          ],
        ),
      ),
      children: [_after()],
    );
  }
}
