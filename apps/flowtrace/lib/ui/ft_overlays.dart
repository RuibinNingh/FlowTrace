import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_controls.dart';

/// 自适应弹层：手机从底部升起，宽屏（≥880）居中显示为 440 宽的对话框。
///
/// ```dart
/// final picked = await showFtSheet<String>(
///   context,
///   title: '「宵夜」对应到',
///   builder: (context) => ...,
/// );
/// ```
Future<T?> showFtSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  String? title,
  bool scrollable = true,
  double maxWidth = 440,
}) {
  final wide = FlowLayout.isWide(context);
  Widget frame(BuildContext context) {
    final body = builder(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) FtSheetHeader(title: title),
        Flexible(
          child: scrollable
              ? SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: FlowSpace.x7),
                  child: body,
                )
              : body,
        ),
      ],
    );
  }

  if (wide) {
    return showDialog<T>(
      context: context,
      builder: (context) => Dialog(
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(FlowSpace.x6),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: maxWidth,
            maxHeight: MediaQuery.sizeOf(context).height * .86,
          ),
          child: Padding(
            padding: const EdgeInsets.only(top: FlowSpace.x2),
            child: frame(context),
          ),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * .92,
    ),
    builder: frame,
  );
}

/// 弹层标题行：标题 + 关闭按钮。
class FtSheetHeader extends StatelessWidget {
  const FtSheetHeader({required this.title, this.actions, super.key});
  final String title;
  final List<Widget>? actions;
  @override
  Widget build(BuildContext context) {
    final x = FlowSpace.page(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(x, 0, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: FlowText.title.copyWith(color: context.ft.ink),
            ),
          ),
          ...?actions,
          IconButton(
            tooltip: '关闭',
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}

/// 确认对话框。只用于删除、撤销这类破坏性操作；危险按钮写明动作。
///
/// 返回 true 表示用户确认。
Future<bool> showFtConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  String cancel = '取消',
  bool danger = true,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          FtButton.text(cancel, onPressed: () => Navigator.pop(context, false)),
          danger
              ? FtButton.quiet(
                  confirm,
                  key: const Key('ft-confirm'),
                  onPressed: () => Navigator.pop(context, true),
                )
              : FtButton(
                  confirm,
                  key: const Key('ft-confirm'),
                  onPressed: () => Navigator.pop(context, true),
                ),
        ],
      ),
    ) ??
    false;

/// 弹层里的一个可选项：字标 + 名称 + 选中对勾。
class FtPickItem extends StatelessWidget {
  const FtPickItem({
    required this.title,
    required this.onTap,
    this.subtitle,
    this.leading,
    this.selected = false,
    super.key,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final x = FlowSpace.page(context);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: x, vertical: 10),
          child: Row(
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: FlowSpace.x3),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: FlowText.body.copyWith(color: t.ink)),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        style: FlowText.captionSmall.copyWith(color: t.ink2),
                      ),
                  ],
                ),
              ),
              AnimatedOpacity(
                opacity: selected ? 1 : 0,
                duration: FlowMotion.of(context, FlowMotion.fast),
                child: Icon(Icons.check_rounded, size: 20, color: t.accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 弹层里的分组小标题（“相近”“全部支出分类”）。
class FtPickGroup extends StatelessWidget {
  const FtPickGroup(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) {
    final x = FlowSpace.page(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(x, 14, x, 6),
      child: Text(text, style: FlowText.label.copyWith(color: context.ft.ink2)),
    );
  }
}
