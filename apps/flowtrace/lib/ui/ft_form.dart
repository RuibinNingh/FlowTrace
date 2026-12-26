import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'flow_tokens.dart';
import 'ft_drop.dart';
import 'ft_glass.dart';

/// 表单里的一格：上面是名字，下面是现在的值。没填时显示浅色的 [empty]。
class FtCell extends StatelessWidget {
  const FtCell({
    required this.label,
    required this.onTap,
    this.value,
    this.empty = '',
    this.active = false,
    this.trailing,
    this.locked = false,
    super.key,
  });
  final String label, empty;
  final String? value;

  /// 这一格的选择板正打开着。
  final bool active;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// 这次用不着填，只剩一个框；[empty] 写明为什么。
  final bool locked;

  /// 一格的高度，跟着系统字号变。
  static double heightOf(BuildContext context) =>
      14 + MediaQuery.textScalerOf(context).scale(37);

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final filled = value != null && value!.isNotEmpty;
    return Semantics(
      button: true,
      label: '$label，${filled ? value : empty}',
      excludeSemantics: true,
      onTap: onTap,
      child: _Plot(
        focused: active,
        hollow: locked,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(FlowRadius.control + 2),
          child: SizedBox(
            height: heightOf(context),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 10, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FlowText.captionSmall.copyWith(color: t.ink2),
                        ),
                        Text(
                          filled ? value! : empty,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FlowText.body.copyWith(
                            color: filled ? t.ink : t.ink2,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 和 [FtCell] 一样的格子，值直接在里面打字。[lines] 大于 1 时回车换行，
/// Ctrl+回车触发 [onSubmit]；只有一行时回车触发。
class FtInputCell extends StatefulWidget {
  const FtInputCell({
    required this.label,
    required this.controller,
    this.fieldKey,
    this.focusNode,
    this.hint,
    this.helper,
    this.lines = 1,
    this.big = false,
    this.aside = false,
    this.fill = false,
    this.number = false,
    this.signed = false,
    this.obscure = false,
    this.autofocus = false,
    this.maxLength,
    this.trailing,
    this.onChanged,
    this.onSubmit,
    super.key,
  });
  final String label;
  final TextEditingController controller;

  /// 加在内部 `TextField` 上的 key，供测试和自动化使用。
  final Key? fieldKey;
  final FocusNode? focusNode;
  final String? hint, helper;
  final int lines;

  /// 金额那样的大字。
  final bool big;

  /// 名字放在左边而不是上面。
  final bool aside;

  /// 撑满上层给的高度。
  final bool fill;
  final bool number, signed, obscure, autofocus;
  final int? maxLength;
  final Widget? trailing;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onSubmit;

  @override
  State<FtInputCell> createState() => _FtInputCellState();
}

class _FtInputCellState extends State<FtInputCell> {
  FocusNode? _own;
  FocusNode get _focus => widget.focusNode ?? (_own ??= FocusNode());

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final many = widget.lines > 1;
    // 名字归输入框所有：读屏念「金额，编辑框」，而不是一段游离的文字。
    final label = ExcludeSemantics(
      child: Text(
        widget.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: FlowText.captionSmall.copyWith(color: t.ink2),
      ),
    );
    Widget field = TextField(
      key: widget.fieldKey,
      controller: widget.controller,
      focusNode: _focus,
      autofocus: widget.autofocus,
      obscureText: widget.obscure,
      minLines: 1,
      maxLines: widget.obscure ? 1 : widget.lines,
      maxLength: widget.maxLength,
      keyboardType: widget.number
          ? TextInputType.numberWithOptions(
              decimal: true,
              signed: widget.signed,
            )
          : many
          ? TextInputType.multiline
          : TextInputType.text,
      textInputAction: many ? TextInputAction.newline : TextInputAction.done,
      onChanged: widget.onChanged,
      onSubmitted: many || widget.onSubmit == null
          ? null
          : (_) => widget.onSubmit!(),
      style: widget.big
          ? FlowText.entry.copyWith(color: t.ink, fontSize: 30, height: 1.2)
          : FlowText.body.copyWith(color: t.ink, height: 1.4),
      decoration: InputDecoration(
        isCollapsed: true,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        hintText: widget.hint,
        hintStyle: widget.big
            ? FlowText.entry.copyWith(color: t.ink3, fontSize: 30, height: 1.2)
            : FlowText.body.copyWith(color: t.ink2, height: 1.4),
        counterText: '',
      ),
    );
    field = MergeSemantics(
      child: Semantics(label: widget.label, child: field),
    );
    if (many && widget.onSubmit != null) {
      field = CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.enter, control: true):
              widget.onSubmit!,
          const SingleActivator(LogicalKeyboardKey.enter, meta: true):
              widget.onSubmit!,
          const SingleActivator(LogicalKeyboardKey.numpadEnter, control: true):
              widget.onSubmit!,
        },
        child: field,
      );
    }
    final helper = widget.helper == null
        ? null
        : Text(
            widget.helper!,
            style: FlowText.captionSmall.copyWith(color: t.ink2),
          );
    return ListenableBuilder(
      listenable: _focus,
      builder: (context, child) =>
          _Plot(focused: _focus.hasFocus, child: child!),
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: _focus.requestFocus,
          child: Container(
            constraints: BoxConstraints(
              minHeight: widget.aside ? 46 : FtCell.heightOf(context),
              maxHeight: widget.fill ? double.infinity : 400,
            ),
            alignment: widget.fill ? Alignment.topLeft : null,
            padding: EdgeInsets.fromLTRB(12, widget.aside ? 12 : 7, 12, 8),
            child: widget.aside
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2, right: 14),
                        child: label,
                      ),
                      Expanded(child: field),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      label,
                      Row(
                        children: [
                          Expanded(child: field),
                          ?widget.trailing,
                        ],
                      ),
                      ?helper,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// 格子的底：淡墨色，正在用的那格有一圈强调色。
class _Plot extends StatelessWidget {
  const _Plot({
    required this.focused,
    required this.child,
    this.hollow = false,
  });
  final bool focused, hollow;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final shape = BorderRadius.circular(FlowRadius.control + 2);
    return Material(
      type: hollow ? MaterialType.transparency : MaterialType.canvas,
      color: hollow ? null : _cellOf(context),
      borderRadius: hollow ? null : shape,
      clipBehavior: hollow ? Clip.none : Clip.antiAlias,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: shape,
          border: Border.all(
            color: focused
                ? t.accent
                : hollow
                ? t.line
                : t.accent.withValues(alpha: 0),
            width: hollow && !focused ? 1 : 1.5,
          ),
        ),
        child: child,
      ),
    );
  }
}

/// 占满一行的格子：名字在左，右边几个常用的直接点，其余的点 [more] 去选。
/// 用于“谁付的”。
class FtChoiceCell<T extends Object> extends StatelessWidget {
  const FtChoiceCell({
    required this.label,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.more,
    this.onMore,
    this.moreKey,
    this.active = false,
    super.key,
  });
  final String label;
  final List<FtOption<T>> options;
  final T? selected;
  final ValueChanged<T>? onSelected;
  final String? more;
  final VoidCallback? onMore;
  final Key? moreKey;

  /// 这一格的选择板正打开着。
  final bool active;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    Widget chip(String text, bool on, VoidCallback? tap, {Key? key}) =>
        Semantics(
          button: true,
          selected: on,
          child: Material(
            key: key,
            type: on ? MaterialType.canvas : MaterialType.transparency,
            color: on ? t.pick : null,
            borderRadius: on ? BorderRadius.circular(FlowRadius.pill) : null,
            child: InkWell(
              borderRadius: BorderRadius.circular(FlowRadius.pill),
              onTap: tap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 38, minWidth: 42),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FlowText.body.copyWith(
                        color: on ? t.picked : t.ink,
                        fontWeight: on ? FontWeight.w600 : null,
                        height: 1.35,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    return _Plot(
      focused: active,
      child: SizedBox(
        height: FtCell.heightOf(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 6, 0),
          child: Row(
            children: [
              Text(label, style: FlowText.captionSmall.copyWith(color: t.ink2)),
              const SizedBox(width: FlowSpace.x2),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  spacing: 2,
                  children: [
                    for (final option in options)
                      Flexible(
                        child: chip(
                          option.label,
                          option.value == selected,
                          onSelected == null
                              ? null
                              : () => onSelected!(option.value),
                          key: option.key,
                        ),
                      ),
                    if (more case final more?)
                      chip(more, false, onMore, key: moreKey),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 一小块选项：小类、标签、常记的账。[detail] 是后面的数。
class FtChoice extends StatelessWidget {
  const FtChoice(
    this.label, {
    required this.onTap,
    this.detail,
    this.selected = false,
    this.icon,
    super.key,
  });
  final String label;
  final String? detail;
  final bool selected;
  final IconData? icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final color = selected ? t.picked : t.ink;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? t.pick : _cellOf(context),
        borderRadius: BorderRadius.circular(FlowRadius.pill),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 34, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 16, color: t.ink2),
                    const SizedBox(width: 4),
                  ],
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FlowText.bodySmall.copyWith(
                        color: color,
                        fontWeight: selected ? FontWeight.w500 : null,
                      ),
                    ),
                  ),
                  if (detail != null) ...[
                    const SizedBox(width: 5),
                    Text(
                      detail!,
                      style: FlowText.bodySmall.copyWith(
                        color: t.ink2,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 记账键盘：数字、加减、退格，左下是 [again]，右下是主操作。
class FtKeypad extends StatelessWidget {
  const FtKeypad({
    required this.onKey,
    required this.done,
    required this.onDone,
    this.again,
    this.onAgain,
    this.sums = true,
    super.key,
  });

  /// 收到 `0`–`9`、`.`、`+`、`-`、`⌫`。为 null 时整块不能按。
  final ValueChanged<String>? onKey;
  final String done;
  final String? again;
  final VoidCallback? onDone, onAgain;

  /// 能不能做加减。
  final bool sums;

  static const rowHeight = 54.0;
  static const height = rowHeight * 4;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    Widget key(String value) {
      final off = onKey == null || !sums && (value == '+' || value == '-');
      final quiet = value == '+' || value == '-' || value == '⌫';
      final color = quiet ? t.ink2 : t.ink;
      return _Key(
        key: Key('entry-key-$value'),
        label: switch (value) {
          '⌫' => '退格',
          '-' => '减',
          '+' => '加',
          _ => value,
        },
        onTap: off ? null : () => onKey!(value),
        child: value == '⌫'
            ? Icon(Icons.backspace_outlined, size: 22, color: color)
            : Text(
                value == '-' ? '−' : value,
                style: FlowText.key.copyWith(color: color),
              ),
      );
    }

    return SizedBox(
      height: height,
      child: Column(
        children: [
          for (final row in const [
            ['1', '2', '3', '⌫'],
            ['4', '5', '6', '+'],
            ['7', '8', '9', '-'],
          ])
            Expanded(
              child: Row(
                children: [for (final k in row) Expanded(child: key(k))],
              ),
            ),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: again == null
                      ? const SizedBox.shrink()
                      : _Key(
                          key: const Key('entry-key-再记'),
                          label: '保存并再记一笔',
                          onTap: onAgain,
                          child: Text(
                            again!,
                            style: FlowText.body.copyWith(color: t.ink2),
                          ),
                        ),
                ),
                Expanded(child: key('0')),
                Expanded(child: key('.')),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(2, 2, 10, 2),
                    child: FilledButton(
                      key: const Key('entry-key-保存'),
                      onPressed: onDone,
                      style: FilledButton.styleFrom(
                        shape: const StadiumBorder(),
                        padding: EdgeInsets.zero,
                        minimumSize: const Size.fromHeight(double.infinity),
                        textStyle: FlowText.body.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Text(done, maxLines: 1),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.label,
    required this.onTap,
    required this.child,
    super.key,
  });
  final String label;
  final VoidCallback? onTap;
  final Widget child;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    enabled: onTap != null,
    label: label,
    excludeSemantics: true,
    onTap: onTap,
    child: InkResponse(
      onTap: onTap,
      radius: 40,
      child: Center(
        child: AnimatedOpacity(
          opacity: onTap == null ? .4 : 1,
          duration: FlowMotion.of(context, FlowMotion.fast),
          child: child,
        ),
      ),
    ),
  );
}

/// 玻璃板上的格子用纸色，别处用淡墨色。
Color _cellOf(BuildContext context) {
  final t = context.ft;
  return context.dependOnInheritedWidgetOfExactType<_OnGlass>() == null
      ? t.cell
      : t.ground.withValues(alpha: .58);
}

class _OnGlass extends InheritedWidget {
  const _OnGlass({required super.child});
  @override
  bool updateShouldNotify(_OnGlass old) => false;
}

/// 浮在页面上的一块板：开着玻璃时透出 [behind]，关掉时是带阴影的纸。
class FtPlate extends StatelessWidget {
  const FtPlate({
    required this.child,
    this.behind,
    this.radius = FlowRadius.plate,
    super.key,
  });
  final FtGlassLink? behind;
  final double radius;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    if (context.glass != FtGlassMode.off) {
      return FtGlass(
        style: FlowGlass.sheet,
        radius: radius,
        sources: [?behind],
        child: _OnGlass(
          child: Material(type: MaterialType.transparency, child: child),
        ),
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: t.line),
        boxShadow: t.shadow,
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
