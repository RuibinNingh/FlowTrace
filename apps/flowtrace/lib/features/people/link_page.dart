import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../data/people/people_source.dart';
import '../../ui/ui.dart';
import 'people_shell.dart';

/// 打开别人发来的链接都要先做的事：没登录先去登录，登录好了自动回来，再问服务器
/// 这是什么。码只在内存里，不写到设备上。
abstract class LinkPageState<W extends StatefulWidget, T> extends State<W>
    with PeopleDoing<W> {
  AppController get app;

  /// 顶上写着这是什么页。
  String get title;
  String? code;
  T? found;
  String? error;
  String? _asked;
  bool _away = false;

  Future<T> look(PeopleSource source, String code);

  /// 登录着，而且连得上。
  bool get signed => app.identity == null || app.identity!.online;

  @override
  void initState() {
    super.initState();
    app.addListener(_changed);
    app.identity?.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_) => _changed());
  }

  @override
  void dispose() {
    app.removeListener(_changed);
    app.identity?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (!signed || app.identity?.busy == true || app.switchingSpace) return;
    // Signed in just now: come back from the account page to the link.
    if (_away) {
      _away = false;
      final here = ModalRoute.of(context);
      if (here != null && !here.isCurrent) {
        Navigator.popUntil(context, (route) => route == here);
      }
    }
    unawaited(load());
  }

  /// 每个账号看同一个链接只问一次。
  Future<void> load({bool again = false}) async {
    final code = this.code, source = app.people.source, space = app.space;
    if (code == null || source == null || space == null) return;
    final key = '${space.id} $code';
    if (key == _asked && !again) return;
    _asked = key;
    setState(() {
      found = null;
      error = null;
    });
    try {
      source.bind(space);
      final seen = await look(source, code);
      if (mounted && key == _asked) setState(() => found = seen);
    } catch (failure) {
      if (mounted && key == _asked) {
        setState(() => error = peopleFailure(failure));
      }
    }
  }

  /// 换一个 [code] 看，或者不看了。
  void turn(String? code) {
    setState(() {
      this.code = code;
      found = null;
      error = _asked = null;
    });
    unawaited(load());
  }

  Widget signIn({
    required String lead,
    required String text,
    required Widget after,
  }) {
    final waiting = app.identity!.busy;
    return FtTopPage(
      title: title,
      maxWidth: 540,
      figure: FtTopFigure(lead: lead, text: text, inline: false),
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
        after,
      ],
    );
  }

  /// 正在问，或者打不开。
  Widget unread(String wrong, {String? other, VoidCallback? onOther}) =>
      FtTopPage(
        title: title,
        maxWidth: 540,
        children: [
          if (error == null)
            const LinearProgressIndicator()
          else
            FtEmpty(
              title: wrong,
              message: error,
              action: '再试一次',
              onAction: () => load(again: true),
              secondary: other,
              onSecondary: onOther,
            ),
        ],
      );
}
