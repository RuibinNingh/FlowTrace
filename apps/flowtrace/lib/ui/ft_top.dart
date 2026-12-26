import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'flow_tokens.dart';
import 'text_width.dart';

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
/// [turn] 换了（换分类、换月份）时，数字从旧的数过去，两边的字淡入淡出；
/// 不换时直接更新，这样手指沿着线走，数字紧跟着。[inline] 时那句话接在数字
/// 右边，不给出时宽屏上就是这样。[unit] 是数字后面的“笔”。
class FtTopFigure extends StatefulWidget {
  const FtTopFigure({
    required this.lead,
    required this.text,
    this.value = '',
    this.turn,
    this.size,
    this.inline,
    this.unit,
    this.valueKey,
    super.key,
  });

  /// [value] 为空时只有 [lead]，写得大一些：“欢迎回来”。
  final String lead, value, text;
  final String? unit;
  final Object? turn;
  final double? size;
  final bool? inline;
  final Key? valueKey;

  @override
  State<FtTopFigure> createState() => _FtTopFigureState();
}

class _FtTopFigureState extends State<FtTopFigure>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn;
  String _lead = '', _value = '', _text = '';

  /// In step with the line, whose end this number is.
  double get _at => Curves.easeOutCubic.transform(_turn.value);

  @override
  void initState() {
    super.initState();
    _turn = AnimationController(
      vsync: this,
      value: 1,
      duration: FlowMotion.turn,
    );
  }

  @override
  void didUpdateWidget(FtTopFigure old) {
    super.didUpdateWidget(old);
    if (old.lead == widget.lead &&
        old.value == widget.value &&
        old.text == widget.text) {
      return;
    }
    if (old.turn == null ||
        widget.turn == null ||
        old.turn == widget.turn ||
        MediaQuery.disableAnimationsOf(context)) {
      _turn.value = 1;
      return;
    }
    _value = _between(_value, old.value, _at);
    _lead = old.lead;
    _text = old.text;
    _turn.forward(from: 0);
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  static final _number = RegExp(r'^(\D*)(\d[\d,]*)(?:\.(\d+))?$');

  /// 从 [from] 数到 [to] 的半路上；不是同一种写法时直接是 [to]。
  static String _between(String from, String to, double t) {
    if (t >= 1) return to;
    final a = _number.firstMatch(from), b = _number.firstMatch(to);
    if (a == null || b == null || a[1] != b[1]) return to;
    final places = b[3]?.length ?? 0;
    if ((a[3]?.length ?? 0) != places) return to;
    BigInt minor(RegExpMatch m) =>
        BigInt.parse('${m[2]!.replaceAll(',', '')}${m[3] ?? ''}');
    const whole = 100000;
    final start = minor(a), way = minor(b) - start;
    final now =
        start + way * BigInt.from((t * whole).round()) ~/ BigInt.from(whole);
    final digits = now.toString().padLeft(places + 1, '0');
    var units = digits.substring(0, digits.length - places);
    if (from.contains(',') || to.contains(',')) {
      units = units.replaceAllMapped(
        RegExp(r'(\d)(?=(\d{3})+$)'),
        (m) => '${m[1]},',
      );
    }
    final rest = digits.substring(digits.length - places);
    return '${b[1]}$units${places == 0 ? '' : '.$rest'}';
  }

  // The old words are gone before the new ones come.
  static double _out(double at) => (1 - at * 2).clamp(0, 1).toDouble();
  static double _in(double at) => (at * 2 - 1).clamp(0, 1).toDouble();

  /// 两个说法都靠着数字那一边：相同的“花了”一直在，前面的名字一个退完一个再来。
  Widget _leading(TextStyle style, double at) {
    if (at >= 1 || _lead == widget.lead) return Text(widget.lead, style: style);
    double width(String text) =>
        textWidth(context, TextSpan(text: text), style);
    final old = _lead.characters.toList(),
        now = widget.lead.characters.toList();
    var same = 0;
    while (same < old.length &&
        same < now.length &&
        old[old.length - 1 - same] == now[now.length - 1 - same]) {
      same++;
    }
    final color = style.color!;
    Widget side(
      List<String> text,
      double name,
      double rest, {
      bool quiet = false,
    }) => Positioned(
      top: 0,
      right: 0,
      child: ExcludeSemantics(
        excluding: quiet,
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: text.take(text.length - same).join(),
                style: TextStyle(color: color.withValues(alpha: name)),
              ),
              TextSpan(
                text: text.skip(text.length - same).join(),
                style: TextStyle(color: color.withValues(alpha: rest)),
              ),
            ],
          ),
          softWrap: false,
          maxLines: 1,
          style: style,
        ),
      ),
    );
    return SizedBox(
      width: lerpDouble(width(_lead), width(widget.lead), at),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Text('', style: style),
          side(old, _out(at), 0, quiet: true),
          side(now, _in(at), 1),
        ],
      ),
    );
  }

  Widget _said(TextStyle style, double at) {
    Widget line(String text) =>
        Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    if (at >= 1 || _text == widget.text) return line(widget.text);
    return Stack(
      children: [
        ExcludeSemantics(
          child: Opacity(opacity: _out(at), child: line(_text)),
        ),
        Opacity(opacity: _in(at), child: line(widget.text)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final duration = FlowMotion.of(context, FlowMotion.base);
    final leading = FlowText.titleTop.copyWith(color: t.onTop);
    final saying = FlowText.bodySmall.copyWith(color: t.onTop2);
    return AnimatedBuilder(
      animation: _turn,
      builder: (context, _) {
        final at = _turn.isAnimating ? _at : 1.0;
        final figure = widget.value.isEmpty
            ? SizedBox(
                height: MediaQuery.textScalerOf(context).scale(wide ? 56 : 50),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    widget.lead,
                    key: widget.valueKey,
                    maxLines: 1,
                    style: FlowText.lead.copyWith(
                      color: t.onTop,
                      fontSize: wide ? 34 : 30,
                    ),
                  ),
                ),
              )
            : FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    _leading(leading, at),
                    if (widget.lead.isNotEmpty) const SizedBox(width: 10),
                    AnimatedDefaultTextStyle(
                      duration: duration,
                      curve: FlowMotion.ease,
                      style: FlowText.figure.copyWith(
                        color: t.onTop,
                        fontSize: widget.size ?? (wide ? 56 : 50),
                      ),
                      child: Text(
                        _between(_value, widget.value, at),
                        key: widget.valueKey,
                        maxLines: 1,
                        // A screen reader hears the result, not the counting.
                        semanticsLabel: at < 1 ? widget.value : null,
                      ),
                    ),
                    if (widget.unit case final unit?) ...[
                      const SizedBox(width: 5),
                      Text(
                        unit,
                        style: FlowText.titleWide.copyWith(color: t.onTop),
                      ),
                    ],
                  ],
                ),
              );
        final said = _said(saying, at);
        if (widget.inline ?? wide) {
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
      },
    );
  }
}
