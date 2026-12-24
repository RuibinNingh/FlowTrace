import 'package:flutter/material.dart';

import 'flow_tokens.dart';

/// 按钮种类。每屏最多一个 [FtButtonKind.primary]。
enum FtButtonKind { primary, quiet, text, danger }

/// 统一按钮。文案写“动作 + 对象”，例如“导入 105 笔”。
///
/// [busy] 时显示转圈并禁用；[expand] 时占满宽度。
class FtButton extends StatelessWidget {
  const FtButton(
    this.label, {
    required this.onPressed,
    this.kind = FtButtonKind.primary,
    this.icon,
    this.busy = false,
    this.expand = false,
    super.key,
  });
  const FtButton.quiet(
    this.label, {
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.expand = false,
    super.key,
  }) : kind = FtButtonKind.quiet;
  const FtButton.text(
    this.label, {
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.expand = false,
    super.key,
  }) : kind = FtButtonKind.text;
  const FtButton.danger(
    this.label, {
    required this.onPressed,
    this.icon,
    this.busy = false,
    this.expand = false,
    super.key,
  }) : kind = FtButtonKind.danger;

  final String label;
  final VoidCallback? onPressed;
  final FtButtonKind kind;
  final IconData? icon;
  final bool busy, expand;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final onTap = busy ? null : onPressed;
    final spinner = SizedBox(
      width: 16,
      height: 16,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: kind == FtButtonKind.primary ? t.onAccent : t.ink2,
      ),
    );
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (busy) spinner else if (icon != null) Icon(icon, size: 18),
        if (busy || icon != null) const SizedBox(width: FlowSpace.x2),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    );
    final Widget button = switch (kind) {
      FtButtonKind.primary => FilledButton(onPressed: onTap, child: content),
      FtButtonKind.quiet => OutlinedButton(onPressed: onTap, child: content),
      FtButtonKind.text => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(foregroundColor: t.ink2),
        child: content,
      ),
      FtButtonKind.danger => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(foregroundColor: t.danger),
        child: content,
      ),
    };
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }
}

/// 强调色文字操作（“全部统计”“调整”）。
class FtTextAction extends StatelessWidget {
  const FtTextAction(this.label, {required this.onPressed, super.key});
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      minimumSize: const Size(32, 32),
      padding: const EdgeInsets.symmetric(horizontal: FlowSpace.x2),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      textStyle: FlowText.caption,
    ),
    child: Text(label),
  );
}

/// 分段控件：`surface2` 底、选中块 `surface`。用于“月 / 年”“支出 / 收入 / 转账”。
class FtSegmented<T> extends StatelessWidget {
  const FtSegmented({
    required this.segments,
    required this.selected,
    required this.onChanged,
    super.key,
  });
  final List<(T, String)> segments;
  final T selected;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.surface2,
        borderRadius: BorderRadius.circular(FlowRadius.segment + 2),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (value, label) in segments)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Semantics(
                selected: value == selected,
                button: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(FlowRadius.segment),
                  onTap: onChanged == null ? null : () => onChanged!(value),
                  child: AnimatedContainer(
                    duration: FlowMotion.of(context, FlowMotion.fast),
                    height: 30,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: value == selected ? t.surface : null,
                      borderRadius: BorderRadius.circular(FlowRadius.segment),
                    ),
                    child: Text(
                      label,
                      style: FlowText.caption.copyWith(
                        color: value == selected ? t.ink : t.ink2,
                        fontWeight: value == selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 筛选胶囊，带计数；选中时反色。多个放进 [FtChipRow]。
class FtFilterChip extends StatelessWidget {
  const FtFilterChip(
    this.label, {
    required this.selected,
    required this.onTap,
    this.count,
    super.key,
  });
  final String label;
  final bool selected;
  final int? count;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(FlowRadius.pill),
        onTap: onTap,
        child: AnimatedContainer(
          duration: FlowMotion.of(context, FlowMotion.fast),
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? t.ink : null,
            border: Border.all(color: selected ? t.ink : t.line),
            borderRadius: BorderRadius.circular(FlowRadius.pill),
          ),
          child: Text.rich(
            TextSpan(
              text: label,
              children: [
                if (count != null)
                  TextSpan(
                    text: ' $count',
                    style: TextStyle(
                      color: selected
                          ? Color.lerp(t.ground, t.ink, .35)
                          : t.ink2,
                    ),
                  ),
              ],
            ),
            style: FlowText.caption.copyWith(
              color: selected ? t.ground : t.ink2,
              fontFeatures: FlowText.tabular,
            ),
          ),
        ),
      ),
    );
  }
}

/// 一行可横向滚动的筛选胶囊。
class FtChipRow extends StatelessWidget {
  const FtChipRow({required this.children, super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final x = FlowSpace.page(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: x),
      child: Row(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(width: FlowSpace.x2),
            children[i],
          ],
        ],
      ),
    );
  }
}

enum FtTagTone { neutral, accent, danger, income }

/// 11 号字的小标签：“同名”“将新建”“退款”“有冲突”。
class FtTag extends StatelessWidget {
  const FtTag(this.text, {this.tone = FtTagTone.neutral, super.key});
  final String text;
  final FtTagTone tone;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final (background, foreground) = switch (tone) {
      FtTagTone.neutral => (t.surface2, t.ink2),
      FtTagTone.accent => (t.accentWash(), t.accent),
      FtTagTone.danger => (t.dangerWash(), t.danger),
      FtTagTone.income => (t.incomeWash(), t.income),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: FlowText.tag.copyWith(color: foreground),
      ),
    );
  }
}

/// 一行“标签”式的轻按钮（记一笔里的“今天”“微信零钱”“更多”）。
class FtPillButton extends StatelessWidget {
  const FtPillButton(
    this.label, {
    required this.onTap,
    this.onLongPress,
    this.icon,
    super.key,
  });
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return InkWell(
      borderRadius: BorderRadius.circular(FlowRadius.pill),
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          border: Border.all(color: t.line),
          borderRadius: BorderRadius.circular(FlowRadius.pill),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 15, color: t.ink2),
              const SizedBox(width: 6),
            ],
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: FlowText.caption.copyWith(color: t.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 账本和标签的用户颜色。这里只展示保存的颜色，不用它替代界面的语义色。
class FtColorSwatch extends StatelessWidget {
  const FtColorSwatch(
    this.value, {
    this.selected = false,
    this.onTap,
    super.key,
  });
  final String? value;
  final bool selected;
  final VoidCallback? onTap;
  static const palette = [
    '#2279D7',
    '#F2A4CB',
    '#DD0087',
    '#FF8800',
    '#D72626',
    '#00A89C',
    '#07879A',
    '#277523',
    '#005973',
    '#326CE5',
    '#6827D9',
    '#8E4938',
    '#748694',
    '#844A88',
    '#77815C',
    '#51544B',
    '#455A64',
  ];

  /// 保存的 `#RRGGBB`；格式不对时返回 null。
  static Color? parse(String? value) =>
      RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value ?? '')
      ? Color(int.parse(value!.substring(1), radix: 16) | 0xFF000000)
      : null;

  @override
  Widget build(BuildContext context) {
    final raw = value ?? '';
    final color = parse(value) ?? context.ft.accent;
    final selectable = onTap != null;
    return Semantics(
      label: selectable ? '选择颜色$raw' : null,
      selected: selectable ? selected : null,
      button: selectable,
      child: InkResponse(
        onTap: onTap,
        child: SizedBox.square(
          dimension: selectable ? 44 : 32,
          child: Center(
            child: Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                border: Border.all(color: context.ft.line),
              ),
              child: selected
                  ? Icon(
                      Icons.check_rounded,
                      size: 18,
                      color: color.computeLuminance() > .179
                          ? Colors.black
                          : Colors.white,
                    )
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
