import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_controls.dart';
import 'ft_overlays.dart';

/// 页面左右边距的水平内边距。
EdgeInsets ftPagePadding(
  BuildContext context, {
  double top = 0,
  double bottom = 0,
}) {
  final x = FlowSpace.page(context);
  return EdgeInsets.fromLTRB(x, top, x, bottom);
}

/// 左右按页面边距留白。边距在它所在的位置算：放进 `FtSplit` 的一栏里就是 0，
/// 所以正文里用它，不用页面自己的 context 去取 [ftPagePadding]。
class FtPad extends StatelessWidget {
  const FtPad({required this.child, this.top = 0, this.bottom = 0, super.key});
  final double top, bottom;
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: ftPagePadding(context, top: top, bottom: bottom),
    child: child,
  );
}

/// 把 [marks] 标出的文字加上强调色浅底，其余原样。
TextSpan ftMarked(BuildContext context, String text, List<(int, int)> marks) {
  if (marks.isEmpty) return TextSpan(text: text);
  final style = TextStyle(
    backgroundColor: context.ft.accent.withValues(alpha: .2),
  );
  final spans = <TextSpan>[];
  var at = 0;
  for (final (start, end) in marks) {
    if (start < at || end > text.length) continue;
    if (start > at) spans.add(TextSpan(text: text.substring(at, start)));
    spans.add(TextSpan(text: text.substring(start, end), style: style));
    at = end;
  }
  if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
  return TextSpan(children: spans);
}

/// 日表头：“今天 12月20日 周日 ……… 支出 48.00 收入 200.00”，下方 1px 细线。
class FtDayHeader extends StatelessWidget {
  const FtDayHeader({
    required this.title,
    this.caption,
    this.trailing,
    super.key,
  });

  /// 加粗的主名称，例如“今天”“12月18日”“11月”。
  final String title;

  /// 跟在后面的浅色说明，例如“周日”“24 笔”。
  final String? caption;

  /// 右侧合计，例如“支出 48.00　收入 200.00”。
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final small = FlowText.captionSmall.copyWith(color: t.ink2, fontSize: 12);
    return Container(
      padding: ftPagePadding(context, top: 18, bottom: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            title,
            style: FlowText.caption.copyWith(
              color: t.ink,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (caption != null) ...[
            const SizedBox(width: 6),
            Text(caption!, style: small),
          ],
          const SizedBox(width: FlowSpace.x3),
          if (trailing != null)
            Expanded(
              child: Text(
                trailing!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: small.copyWith(fontFeatures: FlowText.tabular),
              ),
            ),
        ],
      ),
    );
  }
}

/// 账单行：字标 + 标题（可带小标签）+ 副标题 + 右侧金额。整行可点。
///
/// [highlight] 为 true 时用强调色浅底闪一次（新记的、刚导入的）。
class FtLedgerRow extends StatefulWidget {
  const FtLedgerRow({
    this.leading,
    required this.title,
    this.subtitle,
    this.tag,
    this.trailing,
    this.onTap,
    this.onSecondaryTapDown,
    this.onLongPress,
    this.highlight = false,
    this.divider = true,
    this.tags = const [],
    this.titleMarks = const [],
    this.subtitleMarks = const [],
    super.key,
  });

  /// 通常是 [FtGlyph]；用户关闭分类图标时可以为 null。
  final Widget? leading;
  final String title;
  final String? subtitle;

  /// 标题后的小标签，例如“退款”“有冲突”。
  final String? tag;
  final Widget? trailing;
  final VoidCallback? onTap;
  final GestureTapDownCallback? onSecondaryTapDown;
  final VoidCallback? onLongPress;
  final bool highlight;

  /// 行底部是否画细线（从字标右侧开始）。
  final bool divider;

  /// 标题后的用户标签（搜索结果里显示），放不下时截断。
  final List<String> tags;

  /// 标题、副标题里要标出来的 [起, 止) 位置（搜索命中的文字）。
  final List<(int, int)> titleMarks, subtitleMarks;

  @override
  State<FtLedgerRow> createState() => _FtLedgerRowState();
}

class _FtLedgerRowState extends State<FtLedgerRow>
    with SingleTickerProviderStateMixin {
  late final _flash = AnimationController(vsync: this, value: 0);

  @override
  void initState() {
    super.initState();
    if (widget.highlight) _start();
  }

  @override
  void didUpdateWidget(FtLedgerRow old) {
    super.didUpdateWidget(old);
    if (widget.highlight && !old.highlight) _start();
  }

  void _start() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final duration = FlowMotion.of(context, FlowMotion.flash);
      if (duration == Duration.zero) return;
      _flash
        ..duration = duration
        ..value = 1
        ..animateTo(0, curve: Curves.easeOut);
    });
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final x = FlowSpace.page(context);
    final row = LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: EdgeInsets.symmetric(horizontal: x, vertical: FlowSpace.x3),
        child: Row(
          children: [
            if (widget.leading != null) ...[
              widget.leading!,
              const SizedBox(width: FlowSpace.x3),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text.rich(
                          ftMarked(context, widget.title, widget.titleMarks),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FlowText.body.copyWith(color: t.ink),
                        ),
                      ),
                      for (final tag in widget.tags) ...[
                        const SizedBox(width: 6),
                        Flexible(child: FtTag('#$tag')),
                      ],
                      if (widget.tag != null) ...[
                        const SizedBox(width: 6),
                        FtTag(widget.tag!),
                      ],
                    ],
                  ),
                  if (widget.subtitle != null && widget.subtitle!.isNotEmpty)
                    Text.rich(
                      ftMarked(context, widget.subtitle!, widget.subtitleMarks),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FlowText.captionSmall.copyWith(color: t.ink2),
                    ),
                ],
              ),
            ),
            if (widget.trailing != null) ...[
              const SizedBox(width: FlowSpace.x3),
              // At most half the row; very long amounts scale down, never overflow.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth.isFinite
                      ? constraints.maxWidth * .5
                      : 240,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: widget.trailing!,
                ),
              ),
            ],
          ],
        ),
      ),
    );
    return AnimatedBuilder(
      animation: _flash,
      builder: (context, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: _flash.value == 0
              ? null
              : t.accent.withValues(alpha: .16 * _flash.value),
        ),
        child: child,
      ),
      child: GestureDetector(
        onSecondaryTapDown: widget.onSecondaryTapDown,
        child: InkWell(
          onTap: widget.onTap,
          onLongPress: widget.onLongPress,
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: widget.divider
                  ? Border(
                      bottom: BorderSide(color: t.line.withValues(alpha: .6)),
                    )
                  : null,
            ),
            child: row,
          ),
        ),
      ),
    );
  }
}

/// 小节标题：左侧标题，右侧说明或操作，下面一条细线。
class FtSectionHeader extends StatelessWidget {
  const FtSectionHeader(
    this.title, {
    this.caption,
    this.action,
    this.onAction,
    this.trailing,
    this.padding,
    super.key,
  });
  final String title;
  final String? caption;

  /// 右侧自己排的操作。
  final Widget? trailing;

  /// 右侧文字操作，例如“全部统计”。
  final String? action;
  final VoidCallback? onAction;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Padding(
      padding: padding ?? ftPagePadding(context, top: 18, bottom: 4),
      child: LayoutBuilder(
        builder: (context, constraints) => FtRuled(
          children: [
            Expanded(
              child: Text(
                title,
                style: FlowText.bodySmall.copyWith(
                  color: t.ink2,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            // 标题可能是用户起的长名字，说明也可能很长：说明最多占六成。
            if (caption != null)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .6,
                ),
                child: Text(
                  caption!,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: FlowText.caption.copyWith(
                    color: t.ink2,
                    fontFeatures: FlowText.tabular,
                  ),
                ),
              ),
            if (action != null) FtTextAction(action!, onPressed: onAction),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// 小节标题那一行：高度固定，下面一条细线。
class FtRuled extends StatelessWidget {
  const FtRuled({required this.children, super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: context.ft.line)),
    ),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: Row(children: children),
    ),
  );
}

/// 一组设置项，每项下方一条细线。上面的那条线属于小节标题。
class FtGroup extends StatelessWidget {
  const FtGroup({required this.children, this.padding, super.key});
  final List<Widget> children;
  final EdgeInsets? padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding ?? ftPagePadding(context),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// 设置 / 菜单项：可选字标、标题、副标题、右侧值、箭头。放在 [FtGroup] 里。
class FtListItem extends StatelessWidget {
  const FtListItem({
    required this.title,
    this.subtitle,
    this.warning,
    this.value,
    this.leading,
    this.trailing,
    this.onTap,
    this.feature = false,
    this.danger = false,
    this.chevron,
    super.key,
  });
  final String title;
  final String? subtitle, value;

  /// 副标题下面的风险说明，用警示色。
  final String? warning;
  final Widget? leading, trailing;
  final VoidCallback? onTap;

  /// 大行（主要入口，例如“从钱迹导入”）。
  final bool feature;
  final bool danger;

  /// 默认在可点时显示箭头。
  final bool? chevron;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final showChevron = chevron ?? (onTap != null && trailing == null);
    return InkWell(
      onTap: onTap,
      child: Container(
        constraints: BoxConstraints(minHeight: feature ? 72 : 54),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: t.line)),
        ),
        child: Row(
          children: [
            if (leading != null) ...[
              leading!,
              const SizedBox(width: FlowSpace.x3),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: (feature ? FlowText.bodyStrong : FlowText.body)
                        .copyWith(
                          color: danger ? t.danger : t.ink,
                          fontWeight: feature ? FontWeight.w600 : null,
                        ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: FlowText.captionSmall.copyWith(color: t.ink2),
                    ),
                  if (warning != null)
                    Text(
                      warning!,
                      style: FlowText.captionSmall.copyWith(color: t.danger),
                    ),
                ],
              ),
            ),
            if (value != null) ...[
              const SizedBox(width: FlowSpace.x2),
              ConstrainedBox(
                // 窄屏上值最多占四成，标题始终有地方。
                constraints: BoxConstraints(
                  maxWidth: math.min(
                    200,
                    MediaQuery.sizeOf(context).width * .4,
                  ),
                ),
                child: Text(
                  value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: FlowText.caption.copyWith(color: t.ink2),
                ),
              ),
            ],
            ?trailing,
            if (showChevron) ...[
              const SizedBox(width: FlowSpace.x1),
              Icon(Icons.chevron_right_rounded, size: 20, color: t.ink3),
            ],
          ],
        ),
      ),
    );
  }
}

/// 开关行：标题 + 说明 + 右侧开关。整行可点。放在 [FtGroup] 里。
class FtSwitchItem extends StatelessWidget {
  const FtSwitchItem({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.warning,
    super.key,
  });
  final String title;
  final String? subtitle, warning;
  final bool value;

  /// 为 null 时禁用。
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: value,
    child: FtListItem(
      title: title,
      subtitle: subtitle,
      warning: warning,
      chevron: false,
      onTap: onChanged == null ? null : () => onChanged!(!value),
      trailing: Switch.adaptive(value: value, onChanged: onChanged),
    ),
  );
}

/// 单选行：右侧显示当前值，点按弹出选择层（手机底部 / 宽屏居中）。
/// 用来代替下拉框。
class FtChoiceItem<T> extends StatelessWidget {
  const FtChoiceItem({
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.subtitle,
    super.key,
  });
  final String title;
  final String? subtitle;
  final T value;

  /// (值, 显示文字)。
  final List<(T, String)> options;

  /// 为 null 时禁用。
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final current = options
        .where((option) => option.$1 == value)
        .map((option) => option.$2)
        .firstOrNull;
    return FtListItem(
      title: title,
      subtitle: subtitle,
      value: current,
      onTap: onChanged == null
          ? null
          : () async {
              final picked = await showFtSheet<(T,)>(
                context,
                title: title,
                builder: (sheet) => Column(
                  children: [
                    for (final (option, label) in options)
                      FtPickItem(
                        title: label,
                        selected: option == value,
                        onTap: () => Navigator.pop(sheet, (option,)),
                      ),
                  ],
                ),
              );
              if (picked != null && picked.$1 != value) onChanged!(picked.$1);
            },
    );
  }
}
