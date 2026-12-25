import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'flow_tokens.dart';

/// 顶部那块蓝：流水页的月份、大数字和走势线，桌面的主导航。
///
/// 里面的图标按钮、同步状态会自动换成浅色；系统状态栏的图标也跟着变白。
class FtTopArea extends StatelessWidget {
  const FtTopArea({required this.child, super.key});
  final Widget child;

  /// 现在是不是在蓝底上。
  static bool covers(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_TopScope>() != null;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: const Color(0x00000000),
      ),
      child: _TopScope(
        child: IconButtonTheme(
          data: IconButtonThemeData(
            style: ButtonStyle(
              foregroundColor: WidgetStateProperty.resolveWith(
                (states) => states.contains(WidgetState.disabled)
                    ? t.onTop.withValues(alpha: .35)
                    : t.onTop,
              ),
              overlayColor: WidgetStatePropertyAll(
                t.onTop.withValues(alpha: .14),
              ),
            ),
          ),
          child: Material(
            color: t.top,
            textStyle: FlowText.body.copyWith(color: t.onTop),
            child: child,
          ),
        ),
      ),
    );
  }
}

class _TopScope extends InheritedWidget {
  const _TopScope({required super.child});
  @override
  bool updateShouldNotify(_TopScope old) => false;
}

/// 蓝底上的一个数字加一句话：“花了 5,483.80 / 比11月同期多 660.00”。
///
/// 数字变化时会数过去。[inline] 时那句话接在数字右边（桌面）。
class FtTopFigure extends StatelessWidget {
  const FtTopFigure({
    required this.lead,
    required this.value,
    required this.text,
    this.size = 50,
    this.inline = false,
    this.valueKey,
    super.key,
  });
  final String lead, value, text;
  final double size;
  final bool inline;
  final Key? valueKey;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final duration = FlowMotion.of(context, FlowMotion.base);
    final figure = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(lead, style: FlowText.titleTop.copyWith(color: t.onTop)),
          const SizedBox(width: 10),
          AnimatedDefaultTextStyle(
            duration: duration,
            curve: FlowMotion.ease,
            style: FlowText.figure.copyWith(color: t.onTop, fontSize: size),
            child: Text(value, key: valueKey, maxLines: 1),
          ),
        ],
      ),
    );
    final said = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: FlowText.bodySmall.copyWith(color: t.onTop2),
    );
    if (inline) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Flexible(child: figure),
          const SizedBox(width: FlowSpace.x5),
          Flexible(child: said),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [figure, const SizedBox(height: 2), said],
    );
  }
}
