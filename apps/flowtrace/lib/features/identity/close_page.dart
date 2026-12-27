import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/people/people_models.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import '../people/people_shell.dart';

/// 注销账号：先说清楚每本账会怎样，再要登录名和密码。到期以前登录时还能反悔。
class CloseAccountPage extends StatefulWidget {
  const CloseAccountPage({required this.app, super.key});
  final AppController app;
  @override
  State<CloseAccountPage> createState() => _CloseAccountPageState();
}

class _CloseAccountPageState extends State<CloseAccountPage> with PeopleDoing {
  final _name = TextEditingController(), _password = TextEditingController();
  ClosePreview? _preview;
  String? _error;

  AppController get _app => widget.app;
  String get _login => _app.people.profile?.username ?? '';

  @override
  void initState() {
    super.initState();
    unawaited(_count());
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _count() async {
    setState(() => _error = null);
    try {
      if (_app.canSync) await _app.autoSync.syncNow();
      final next = await _app.people.source!.closing();
      if (mounted) setState(() => _preview = next);
    } catch (error) {
      if (mounted) setState(() => _error = peopleFailure(error));
    }
  }

  Future<void> _close() async {
    DateTime? due;
    final done = await perform(
      () async => due = await _app.people.source!.closeAccount(
        username: _name.text.trim(),
        password: _password.text,
      ),
    );
    if (!done || !mounted) return;
    final day = momentWords(due!, isoBusinessDate(DateTime.now()));
    _password.clear();
    final navigator = Navigator.of(context);
    showFtToast(context, '已申请注销');
    navigator.popUntil((route) => route.isFirst);
    await _app.identity?.signOut(
      because: '已申请注销，$day以后清掉。在那之前还能反悔：重新登录，点“不注销了”。',
    );
  }

  /// 和谁一起记的。
  String _with(String bookId) => [
    for (final member in _app.people.book(bookId)?.inside ?? const [])
      if (member.userId != _app.people.profile?.userId)
        member.name ?? member.username ?? '',
  ].where((name) => name.isNotEmpty).join('、');

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _app.people,
    builder: (context, _) {
      final preview = _preview;
      final leave = [
        for (final book in preview?.books ?? const <ClosingBook>[])
          if (!book.erased) book,
      ];
      final erase = [
        for (final book in preview?.books ?? const <ClosingBook>[])
          if (book.erased) book,
      ];
      final count = [
        ...leave,
        ...erase,
      ].fold(0, (sum, book) => sum + book.count);
      final blocked = preview?.blocked;
      final ready =
          preview != null &&
          blocked == null &&
          !busy &&
          _login.isNotEmpty &&
          _name.text.trim().toLowerCase() == _login.toLowerCase() &&
          _password.text.isNotEmpty;
      return FtTopPage(
        title: '注销账号',
        listKey: const Key('close-page'),
        figure: FtTopFigure(
          valueKey: const Key('close-total'),
          lead: '归你的',
          value: preview == null ? '' : '$count',
          unit: preview == null ? null : '笔',
          text: preview == null ? '到期以后删掉' : '${preview.days} 天后删掉，之前都能反悔',
          turn: true,
        ),
        picture: count == 0
            ? null
            : FtBand(
                selected: null,
                onSelected: null,
                parts: [
                  for (final book in [...erase, ...leave])
                    if (book.count > 0)
                      FtBandPart(
                        book.id,
                        book.name,
                        book.count.toDouble(),
                        fill: FtFill.hatched,
                        says: '${book.name} ${book.count} 笔',
                      ),
                ],
              ),
        bottom: FtActionBar(
          button: Row(
            children: [
              Expanded(
                child: FtButton.quiet(
                  '不注销',
                  key: const Key('close-stop'),
                  expand: true,
                  onPressed: busy ? null : () => Navigator.pop(context),
                ),
              ),
              const SizedBox(width: FlowSpace.x3),
              Expanded(
                child: FtButton(
                  '注销账号',
                  key: const Key('close-go'),
                  kind: FtButtonKind.danger,
                  expand: true,
                  busy: busy,
                  onPressed: ready ? _close : null,
                ),
              ),
            ],
          ),
        ),
        children: [
          if (_error != null)
            FtBanner(
              danger: true,
              message: _error!,
              action: '再试一次',
              onAction: _count,
            ),
          if (blocked != null)
            const FtBanner(
              key: Key('close-blocked'),
              danger: true,
              message: '服务器现在只有你一个管理员。先在后台让另一个人当管理员，再来注销。',
            ),
          FtSplit(
            columns: [
              [
                if (preview == null && _error == null)
                  const PeopleSay('正在数哪些账归你。', key: Key('close-counting')),
                if (erase.isNotEmpty)
                  FtBlock(
                    '只有你在记的，整本删掉',
                    children: [
                      for (final book in erase)
                        FtLine(
                          key: ValueKey('close-book-${book.id}'),
                          title: book.name,
                          amount: '${book.count} 笔',
                        ),
                    ],
                  ),
                if (leave.isNotEmpty)
                  FtBlock(
                    '一起记的，你退出',
                    children: [
                      for (final book in leave)
                        FtLine(
                          key: ValueKey('close-book-${book.id}'),
                          title: book.name,
                          note: switch (_with(book.id)) {
                            '' => '别人会接着记',
                            final names => '$names会接着记',
                          },
                          amount: '${book.count} 笔',
                        ),
                      const PeopleSay(
                        '归你的账撤走，只给他们留一份不算数的快照。'
                        '你替他们记的照常留着，记的人写成“已注销的人”。',
                      ),
                    ],
                  ),
                if (preview != null)
                  PeopleSay(
                    '${[if (preview.accounts > 0) '${preview.accounts} 个账户', if (preview.persons > 0) '${preview.persons} 个人物和来往', '图片、昵称、头像、连着的 AI'].join('、')} 也一起删掉。',
                  ),
              ],
              [
                FtBlock(
                  '先留一份',
                  children: [
                    FtListItem(
                      key: const Key('close-export'),
                      title: '导出我的账',
                      onTap: () => Navigator.pushNamed(context, '/data-tools'),
                    ),
                  ],
                ),
                FtBlock(
                  '确认是你',
                  children: [
                    FtInputCell(
                      label: '登录名',
                      helper: '照着输一遍：$_login',
                      controller: _name,
                      fieldKey: const Key('close-name'),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: FlowSpace.x2),
                    FtInputCell(
                      label: '登录密码',
                      controller: _password,
                      fieldKey: const Key('close-password'),
                      obscure: true,
                      onChanged: (_) => setState(() {}),
                    ),
                    const PeopleSay(
                      '提交后所有设备马上退出，连着的 AI 也断开。到期以前重新登录，点'
                      '“不注销了”就行，账都还在；到期以后就找不回来了。已经存在设备上的账'
                      '不会跟着删，要卸载应用或清除网站数据才会消失。',
                    ),
                  ],
                ),
              ],
            ],
          ),
        ],
      );
    },
  );
}
