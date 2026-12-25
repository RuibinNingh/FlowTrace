import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_top.dart';

/// 一组选项下面的水滴：标出你选的是哪一个，换一个时滑过去。
///
/// 每个选项用 [FtDropSpot] 包住并给出自己的 `value`；水滴停在 [selected]
/// 那一个下面，为 null 或找不到时不显示。
class FtDrop extends StatefulWidget {
  const FtDrop({
    required this.selected,
    required this.child,
    this.height,
    super.key,
  });
  final Object? selected;
  final Widget child;

  /// 水滴的高度；为 null 时和选项一样高。
  final double? height;

  @override
  State<FtDrop> createState() => _FtDropState();
}

class _FtDropState extends State<FtDrop> {
  final _spots = <Object, BuildContext>{};
  Rect? _at;
  bool _moving = false;

  void _measure() {
    if (!mounted) return;
    final box = context.findRenderObject();
    final spot = _spots[widget.selected]?.findRenderObject();
    Rect? next;
    if (box is RenderBox &&
        spot is RenderBox &&
        spot.attached &&
        spot.hasSize) {
      next = spot.localToGlobal(Offset.zero, ancestor: box) & spot.size;
      final height = widget.height;
      if (height != null) {
        next = Rect.fromCenter(
          center: next.center,
          width: next.width,
          height: height,
        );
      }
    }
    if (next == _at) return;
    setState(() {
      _moving = _at != null && next != null;
      _at = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final t = context.ft;
    final at = _at;
    return _DropScope(
      state: this,
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
          return false;
        },
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (at != null)
              AnimatedPositioned.fromRect(
                rect: at,
                duration: _moving
                    ? FlowMotion.of(context, FlowMotion.sheet)
                    : Duration.zero,
                curve: FlowMotion.settle,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: FtTopArea.covers(context)
                        ? t.onTop.withValues(alpha: .17)
                        : t.pick,
                    borderRadius: BorderRadius.circular(FlowRadius.pill),
                  ),
                ),
              ),
            SizeChangedLayoutNotifier(child: widget.child),
          ],
        ),
      ),
    );
  }
}

class _DropScope extends InheritedWidget {
  const _DropScope({required this.state, required super.child});
  final _FtDropState state;
  @override
  bool updateShouldNotify(_DropScope old) => false;
}

/// [FtDrop] 里的一个位置。
class FtDropSpot extends StatefulWidget {
  const FtDropSpot({required this.value, required this.child, super.key});
  final Object value;
  final Widget child;
  @override
  State<FtDropSpot> createState() => _FtDropSpotState();
}

class _FtDropSpotState extends State<FtDropSpot> {
  _FtDropState? _drop;

  void _join() => _drop?._spots[widget.value] = context;
  void _leave(Object value) {
    if (identical(_drop?._spots[value], context)) _drop?._spots.remove(value);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _drop = context.getInheritedWidgetOfExactType<_DropScope>()?.state;
    _join();
  }

  @override
  void didUpdateWidget(FtDropSpot old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _leave(old.value);
    _join();
  }

  @override
  void dispose() {
    _leave(widget.value);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 一项文字选项。[detail] 是名字后面的数，例如分类的金额。
@immutable
final class FtOption<T extends Object> {
  const FtOption(this.value, this.label, {this.detail, this.key});
  final T value;
  final String label;
  final String? detail;
  final Key? key;
}

/// 一排文字选项，当前那一项下面垫着水滴：分类、支出 / 收入 / 转账、主导航。
///
/// 放在 [FtTopArea] 里时是白字，其余地方是墨色字。
class FtOptions<T extends Object> extends StatelessWidget {
  const FtOptions({
    required this.options,
    required this.selected,
    required this.onSelected,
    this.height = 44,
    this.inset = 11,
    this.style,
    super.key,
  });
  final List<FtOption<T>> options;
  final T? selected;
  final ValueChanged<T>? onSelected;
  final double height, inset;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final top = FtTopArea.covers(context);
    final base = style ?? FlowText.bodySmall;
    return FtDrop(
      selected: selected,
      height: 34,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in options)
            FtDropSpot(
              value: option.value,
              child: Semantics(
                button: true,
                selected: option.value == selected,
                child: InkWell(
                  key: option.key,
                  borderRadius: BorderRadius.circular(FlowRadius.pill),
                  onTap: onSelected == null
                      ? null
                      : () => onSelected!(option.value),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: height),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: inset),
                      child: Center(
                        widthFactor: 1,
                        child: Text.rich(
                          TextSpan(
                            text: option.label,
                            children: [
                              if (option.detail != null)
                                TextSpan(
                                  text: ' ${option.detail}',
                                  style: const TextStyle(
                                    fontFeatures: FlowText.tabular,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                            ],
                          ),
                          maxLines: 1,
                          style: base.copyWith(
                            color: option.value == selected
                                ? (top ? t.onTop : t.picked)
                                : (top ? t.onTop2 : t.ink2),
                            fontWeight: option.value == selected
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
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
