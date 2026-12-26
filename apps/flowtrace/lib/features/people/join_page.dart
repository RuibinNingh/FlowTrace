import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/people/invite_link.dart';
import '../../data/people/people_models.dart';
import '../../data/people/people_source.dart';
import '../../ui/ui.dart';
import 'know_page.dart';
import 'link_page.dart';
import 'people_shell.dart';

/// 打开别人发来的链接；没有给 [link] 时先让人粘贴。
Future<void> openInvite(
  BuildContext context,
  AppController app, {
  InviteLink? link,
}) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (_) => switch (link) {
      (kind: LinkKind.know, :final code, from: _) => KnowPage(
        app: app,
        code: code,
      ),
      _ => JoinPage(app: app, code: link?.code),
    },
  ),
);

class JoinPage extends StatefulWidget {
  const JoinPage({required this.app, this.code, super.key});
  final AppController app;
  final String? code;
  @override
  State<JoinPage> createState() => _JoinPageState();
}

class _JoinPageState extends LinkPageState<JoinPage, InvitePreview> {
  final _paste = TextEditingController();
  String? _wrong;

  /// 粘贴的不是账本的邀请，是请人同意被标上的链接。
  String? _know;

  @override
  AppController get app => widget.app;
  @override
  String get title => '邀请';
  @override
  Future<InvitePreview> look(PeopleSource source, String code) =>
      source.preview(code);

  @override
  void initState() {
    super.initState();
    code = widget.code;
  }

  @override
  void dispose() {
    _paste.dispose();
    super.dispose();
  }

  void _read() {
    final link = readInvite(_paste.text), here = app.identity?.server?.uri;
    if (link == null) {
      setState(() => _wrong = '没认出来，请把整条链接粘贴过来。');
      return;
    }
    if (link.from != null && here != null && link.from!.host != here.host) {
      setState(() => _wrong = '这个链接是另一个服务器（${link.from!.host}）的，要先登录那里的账号。');
      return;
    }
    if (link.kind == LinkKind.know) {
      setState(() => _know = link.code);
      return;
    }
    _paste.clear();
    _wrong = null;
    turn(link.code);
  }

  Future<void> _join() async {
    final token = code!;
    final done = await perform(() async {
      await app.people.act((source) => source.join(token));
      try {
        await app.identity?.loadOverview();
      } catch (_) {
        // The next sync brings the list up to date.
      }
    });
    if (!done || !mounted) return;
    code = null;
    unawaited(app.autoSync.syncNow());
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
    if (_know case final code?) return KnowPage(app: app, code: code);
    if (code == null) {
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
                  label: '链接或邀请码',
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
    if (!signed) {
      return signIn(lead: '有人请你一起记', text: '登录以后就能看到是哪本账', after: _after());
    }
    final found = this.found;
    if (found == null) {
      return unread('这个邀请打不开', other: '换一个邀请', onOther: () => turn(null));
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
                    ? () => load(again: true)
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
