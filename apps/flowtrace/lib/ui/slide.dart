import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'flow_tokens.dart';
import 'ft_glass.dart';
import 'ft_top.dart';
import 'spring.dart';

/// 可以按住左右拖的图：资产的线、预算的带子、导出的范围。
///
/// 这里只管手势、键盘、读屏和弹簧；画什么由 [builder] 决定，`x` 是把手现在
/// 的位置，`lift` 是 0（贴着）到 1（按住时浮起来），`picture` 给玻璃用。
class SlideControl extends StatefulWidget {
  const SlideControl({
    required this.label,
    required this.value,
    required this.height,
    required this.x,
    required this.builder,
    this.onSlide,
    this.onDone,
    this.onStep,
    this.more,
    this.less,
    this.cursor = SystemMouseCursors.resizeLeftRight,
    super.key,
  });
  final String label, value;

  /// 往右、往左一步后读作什么；为 null 时那一头走不动了。
  final String? more, less;
  final double height;

  /// 把手该在哪儿，给出图的宽度。
  final double Function(double width) x;
  final Widget Function(
    BuildContext context,
    Size size,
    double x,
    double lift,
    FtGlassLink picture,
  )
  builder;

  /// 手指在图上的横坐标和图的宽度。为 null 时只看不动。
  final void Function(double dx, double width)? onSlide;
  final VoidCallback? onDone;
  final ValueChanged<int>? onStep;
  final MouseCursor cursor;

  @override
  State<SlideControl> createState() => _SlideControlState();
}

class _SlideControlState extends State<SlideControl>
    with SingleTickerProviderStateMixin {
  final _x = Spring(420, 34), _lift = Spring(520, 38);
  final _focus = FocusNode();
  final _picture = FtGlassLink();
  late final Ticker _ticker;
  Duration? _last;
  double _width = 0;
  bool _held = false, _placed = false;

  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  @override
  void didUpdateWidget(SlideControl old) {
    super.didUpdateWidget(old);
    _aim();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _aim() {
    if (_width == 0) return;
    _x.to = widget.x(_width);
    _lift.to = _held ? 1 : 0;
    if (_still || !_placed) {
      _placed = true;
      _x.settle(_x.to);
      _lift.settle(_lift.to);
    } else if (!_ticker.isActive && !(_x.still() && _lift.still(.004))) {
      _last = null;
      _ticker.start();
    }
  }

  void _tick(Duration now) {
    var left = _last == null
        ? 1 / 120
        : math.min((now - _last!).inMicroseconds / 1e6, .05);
    _last = now;
    left *= Spring.pace;
    while (left > 0) {
      final dt = math.min(left, 1 / 240);
      left -= dt;
      _x.step(dt);
      _lift.step(dt);
    }
    if (_x.still() && _lift.still(.004)) {
      _x.settle(_x.to);
      _lift.settle(_lift.to);
      _ticker.stop();
    }
    setState(() {});
  }

  void _hold(bool on) {
    if (_held == on) return;
    setState(() => _held = on);
    _aim();
  }

  void _slide(Offset at) => widget.onSlide!(at.dx.clamp(0, _width), _width);

  void _done() {
    _hold(false);
    widget.onDone?.call();
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    final by = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => null,
    };
    if (by == null) return KeyEventResult.ignored;
    if (event is KeyUpEvent) {
      widget.onDone?.call();
    } else if ((by > 0 ? widget.more : widget.less) != null) {
      widget.onStep?.call(by);
    }
    return KeyEventResult.handled;
  }

  void _step(int by) {
    widget.onStep!(by);
    widget.onDone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final picture = RepaintBoundary(
      child: SizedBox(
        height: widget.height,
        child: LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth != _width) {
              _width = box.maxWidth;
              _placed = false;
              _aim();
            }
            return widget.builder(
              context,
              Size(box.maxWidth, widget.height),
              _x.at,
              _lift.at.clamp(0.0, 1.0),
              _picture,
            );
          },
        ),
      ),
    );
    final active = widget.onSlide != null;
    return Semantics(
      container: true,
      label: widget.label,
      value: widget.value,
      slider: active,
      increasedValue: active ? widget.more : null,
      decreasedValue: active ? widget.less : null,
      onIncrease: active && widget.more != null ? () => _step(1) : null,
      onDecrease: active && widget.less != null ? () => _step(-1) : null,
      child: !active
          ? picture
          : Focus(
              focusNode: _focus,
              onKeyEvent: _key,
              onFocusChange: (_) => setState(() {}),
              child: MouseRegion(
                cursor: widget.cursor,
                child: RawGestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  gestures: {
                    TapGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                          TapGestureRecognizer
                        >(
                          TapGestureRecognizer.new,
                          (tap) => tap
                            ..onTapDown = ((_) => _hold(true))
                            ..onTapCancel = (() => _hold(false))
                            ..onTapUp = ((e) {
                              _slide(e.localPosition);
                              _done();
                            }),
                        ),
                    HorizontalDragGestureRecognizer:
                        GestureRecognizerFactoryWithHandlers<
                          HorizontalDragGestureRecognizer
                        >(
                          HorizontalDragGestureRecognizer.new,
                          (drag) => drag
                            ..onStart = ((e) {
                              _hold(true);
                              _slide(e.localPosition);
                            })
                            ..onUpdate = ((e) => _slide(e.localPosition))
                            ..onEnd = ((_) => _done())
                            ..onCancel = (() => _hold(false)),
                        ),
                  },
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(FlowRadius.segment),
                      border:
                          _focus.hasFocus &&
                              FocusManager.instance.highlightMode ==
                                  FocusHighlightMode.traditional
                          ? Border.all(
                              color: FtTopArea.covers(context)
                                  ? context.ft.onTop
                                  : context.ft.accent,
                              width: 2,
                            )
                          : null,
                    ),
                    child: picture,
                  ),
                ),
              ),
            ),
    );
  }
}

/// 单调三次插值：曲线顺滑，但不会凭空冲高或回落。
double Function(double) smoothLine(List<double> ys) {
  final n = ys.length;
  if (n < 2) return (_) => ys.isEmpty ? 0 : ys.first;
  final d = [for (var i = 0; i < n - 1; i++) ys[i + 1] - ys[i]];
  final m = [
    d.first,
    for (var i = 1; i < n - 1; i++)
      d[i - 1] * d[i] <= 0 ? 0.0 : 2 * d[i - 1] * d[i] / (d[i - 1] + d[i]),
    d.last,
  ];
  return (t) {
    final i = t.floor().clamp(0, n - 2);
    final u = t - i, u2 = u * u, u3 = u2 * u;
    return (2 * u3 - 3 * u2 + 1) * ys[i] +
        (u3 - 2 * u2 + u) * m[i] +
        (-2 * u3 + 3 * u2) * ys[i + 1] +
        (u3 - u2) * m[i + 1];
  };
}
