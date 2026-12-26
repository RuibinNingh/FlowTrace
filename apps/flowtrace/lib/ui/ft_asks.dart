import 'package:flutter/material.dart';

import 'flow_tokens.dart';

/// 列表最上面等你看一眼的几件事，不理它也不影响别的。[children] 是 [FtAsk]。
class FtAsks extends StatelessWidget {
  const FtAsks({required this.children, super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final shape = BorderRadius.circular(FlowRadius.tile);
    Widget plate(Widget child) => Material(
      color: t.surface2,
      borderRadius: shape,
      clipBehavior: Clip.antiAlias,
      child: child,
    );
    final x = FlowSpace.page(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(x, wide ? 12 : 10, x, 2),
      child: wide
          ? Wrap(
              spacing: FlowSpace.x3,
              runSpacing: FlowSpace.x3,
              children: [
                for (final child in children)
                  SizedBox(width: 440, child: plate(child)),
              ],
            )
          : plate(
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (i, child) in children.indexed) ...[
                    if (i > 0) Divider(height: 1, thickness: 1, color: t.line),
                    child,
                  ],
                ],
              ),
            ),
    );
  }
}

/// [FtAsks] 里的一件事：一句话、右边一个数。给出 [children] 时就地展开，
/// 否则点了去别处。
class FtAsk extends StatelessWidget {
  const FtAsk({
    required this.text,
    required this.onTap,
    this.value,
    this.open = false,
    this.children,
    super.key,
  });
  final String text;
  final String? value;
  final bool open;
  final VoidCallback? onTap;
  final List<Widget>? children;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final inside = children;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: inside == null ? null : open,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 46),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        text,
                        style: FlowText.bodySmall.copyWith(
                          color: t.ink,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (value case final value?) ...[
                      const SizedBox(width: FlowSpace.x3),
                      Text(
                        value,
                        style: FlowText.bodySmall.copyWith(
                          color: t.ink2,
                          fontWeight: FontWeight.w500,
                          fontFeatures: FlowText.tabular,
                        ),
                      ),
                    ],
                    const SizedBox(width: 6),
                    AnimatedRotation(
                      turns: open ? .5 : 0,
                      duration: FlowMotion.of(context, FlowMotion.fast),
                      child: Icon(
                        inside == null
                            ? Icons.chevron_right_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: t.ink2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (inside != null && open)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: inside,
            ),
          ),
      ],
    );
  }
}

/// [FtAsk] 展开后的一笔账：是什么、怎么来的、多少钱，下面是 [answers]。
class FtAskRow extends StatelessWidget {
  const FtAskRow({
    required this.title,
    required this.amount,
    required this.answers,
    this.detail,
    this.warning,
    super.key,
  });
  final String title, amount;
  final String? detail;

  /// 要多看一眼的地方，例如“金额改过”。
  final String? warning;

  /// 通常是几个 [FtAnswer]。
  final List<Widget> answers;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => _row(context, box.maxWidth * .45),
  );

  /// 金额最多占 [most] 宽，再大就缩小，给名字留地方。
  Widget _row(BuildContext context, double most) {
    final t = context.ft;
    return Container(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 10),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: FlowText.body.copyWith(
                        color: t.ink,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (detail case final detail?)
                      Text(
                        detail,
                        style: FlowText.caption.copyWith(color: t.ink2),
                      ),
                    if (warning case final warning?)
                      Text(
                        warning,
                        style: FlowText.caption.copyWith(color: t.danger),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: FlowSpace.x3),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: most),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    amount,
                    style: FlowText.figureRow.copyWith(
                      color: t.ink,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: FlowSpace.x2),
          Wrap(
            spacing: FlowSpace.x2,
            runSpacing: FlowSpace.x2,
            children: answers,
          ),
        ],
      ),
    );
  }
}

/// 提醒里的一个回答：“没错”“先不算”。
class FtAnswer extends StatelessWidget {
  const FtAnswer(this.label, {required this.onPressed, super.key});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      child: Material(
        color: t.pick,
        borderRadius: BorderRadius.circular(FlowRadius.pill),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 36, minWidth: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  label,
                  style: FlowText.bodySmall.copyWith(
                    color: onPressed == null ? t.ink2 : t.picked,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
