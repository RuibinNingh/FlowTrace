import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../ui/ui.dart';

/// Hides a page as soon as the account it was opened for is no longer current.
class AccountGuard extends StatefulWidget {
  const AccountGuard({
    required this.app,
    required this.title,
    required this.builder,
    super.key,
  });
  final AppController app;
  final String title;
  final WidgetBuilder builder;
  @override
  State<AccountGuard> createState() => _AccountGuardState();
}

class _AccountGuardState extends State<AccountGuard> {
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
