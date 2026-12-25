import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'flow_tokens.dart';
import 'ft_glass.dart';
import 'spring.dart';

/// 走势线的数据。所有数值同一单位（元或分都行），只用来画图。
@immutable
final class FtTraceData {
  const FtTraceData({
    required this.id,
    required this.slots,
    required this.upto,
    required this.values,
    this.before,
    this.limit,
    this.pace = false,
    this.beforeText = '',
    this.limitText = '',
    this.firstText = '',
  });

  /// 换了月份或分类就换一个；线会重新走一遍。
  final Object id;

  /// 横轴一共几格，已经走到第几格。
  final int slots, upto;

  /// 累计值，下标 0 是起点（0），长度为 [upto] + 1。
  final List<double> values;

  /// 上一段时间的累计值，画成细线。
  final List<double>? before;

  /// 预算。
  final double? limit;

  /// 是否画出从现在走到预算线的虚线。
  final bool pace;
  final String beforeText, limitText;

  /// 第一格就很高（房租）时，线从那里起画，这里写明起点是多少。
  final String firstText;
}

/// 累计走势线：粗细一致的主线、上一段时间的细线、预算线。
///
/// 按住线左右移动、悬停、或用左右键，[onPick] 会告诉你是哪一格；松手时
/// `done` 为 true。[mark] 是当前那一格，为 null 时停在线的尽头。
/// 开启液态玻璃后，当前位置是一颗沿线滑动的水滴。
class FtTrace extends StatefulWidget {
  const FtTrace({
    required this.data,
    required this.height,
    required this.semanticLabel,
    this.mark,
    this.onPick,
    this.describe,
    this.labels = true,
    this.hover = false,
    super.key,
  });
  final FtTraceData data;
  final double height;
  final int? mark;
  final void Function(int? slot, bool done)? onPick;
  final String semanticLabel;

  /// 读屏怎么念某一格；null 是线的尽头。
  final String Function(int? slot)? describe;
  final bool labels, hover;

  @override
  State<FtTrace> createState() => _FtTraceState();
}

/// 屏幕上正在画的数值；补间在两组之间进行。
class _Shape {
  _Shape(this.values, this.base, this.top, this.reach);
  final List<double> values;
  final double base, top, reach;

  factory _Shape.of(FtTraceData d) {
    final before = d.before;
    final peak = [
      d.limit ?? 0,
      d.values.last,
      if (before != null && before.isNotEmpty) before.last,
      1e-9,
    ].reduce(math.max);
    // A rent payment on the first day would press everything after it flat.
    final first = math.min(
      d.values.length > 1 ? d.values[1] : 0.0,
      before != null && before.length > 1 ? before[1] : double.infinity,
    );
    final base = first > peak * .3 ? first * .86 : 0.0;
    return _Shape(
      d.values,
      base,
      base + (peak - base) * 1.06,
      d.upto.toDouble(),
    );
  }

  _Shape mix(_Shape to, double t) {
    double m(double a, double b) => a + (b - a) * t;
    return _Shape(
      [
        for (var i = 0; i < to.values.length; i++)
          m(i < values.length ? values[i] : to.values[i], to.values[i]),
      ],
      m(base, to.base),
      m(top, to.top),
      m(reach, to.reach),
    );
  }
}

/// 单调三次插值：曲线顺滑，但不会凭空冲高或回落。
double Function(double) _smooth(List<double> ys) {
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

class _Plot {
  _Plot(this.data, this.shape, this.size)
    : line = _smooth(shape.values),
      foot = shape.base > 0 && size.height >= 80 ? 24 : 8;
  final FtTraceData data;
  final _Shape shape;
  final Size size;
  final double Function(double) line;
  final double foot;
  static const head = 6.0;

  double get slot => size.width / data.slots;

  /// 从哪一格起笔。
  double get from => shape.base > 0 ? 1 : 0;
  double x(double t) => (t < 1 ? t * .5 : t - .5) * slot;
  double y(double v) =>
      size.height -
      foot -
      (v - shape.base) / (shape.top - shape.base) * (size.height - foot - head);

  /// 线在横坐标 [px] 处的高度。
  double ride(double px) => y(
    line((px / slot + .5).clamp(from, math.max(from, shape.reach)).toDouble()),
  );
}

class _FtTraceState extends State<FtTrace> with TickerProviderStateMixin {
  final _picture = FtGlassLink();
  final _focus = FocusNode();
  late final _grow = AnimationController(vsync: this, value: 1);
  late final Ticker _ticker = createTicker(_tick);
  late _Shape _from = _Shape.of(widget.data), _to = _from;
  bool _sweeping = false, _held = false, _placed = false;

  // The drop: where it is along the line and how far it is lifted.
  final _x = Spring(420, 34), _lift = Spring(520, 38);
  Duration? _last;
  double _width = 0;

  bool get _still => MediaQuery.disableAnimationsOf(context);
  _Shape get _shape =>
      _from.mix(_to, Curves.easeOutCubic.transform(_grow.value));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _start(fresh: true);
    });
  }

  @override
  void didUpdateWidget(FtTrace old) {
    super.didUpdateWidget(old);
    if (!identical(old.data, widget.data)) {
      final next = _Shape.of(widget.data);
      if (old.data.id != widget.data.id) {
        _to = next;
        _start(fresh: true);
      } else if (!_same(next, _to)) {
        final now = _shape;
        _to = next;
        _from = now;
        _start(fresh: false);
      }
    }
    if (old.mark != widget.mark) _aim();
  }

  static bool _same(_Shape a, _Shape b) =>
      a.base == b.base &&
      a.top == b.top &&
      a.reach == b.reach &&
      a.values.length == b.values.length &&
      Iterable.generate(
        a.values.length,
      ).every((i) => a.values[i] == b.values[i]);

  void _start({required bool fresh}) {
    if (_still) {
      _from = _to;
      _grow.value = 1;
      setState(() {});
      _aim();
      return;
    }
    if (fresh) _from = _Shape(_to.values, _to.base, _to.top, 0);
    _sweeping = fresh;
    _grow
      ..duration = Duration(milliseconds: fresh ? 720 : 340)
      ..forward(from: 0).whenCompleteOrCancel(() {
        if (!mounted) return;
        _sweeping = false;
        _aim();
      });
    _aim();
  }

  _Plot _plot(Size size) => _Plot(widget.data, _shape, size);

  double _target(_Plot plot) {
    final mark = widget.mark;
    return plot.x(
      mark == null
          ? plot.shape.reach
          : mark.clamp(0, widget.data.upto).toDouble(),
    );
  }

  void _aim() {
    if (_width == 0) return;
    _x.to = _target(_plot(Size(_width, widget.height)));
    _lift.to = _held ? 1 : 0;
    if (_still || !_placed) {
      _x.settle(_x.to);
      _lift.settle(_lift.to);
      _placed = true;
      setState(() {});
    } else if (!_ticker.isActive) {
      _last = null;
      _ticker.start();
    }
  }

  void _tick(Duration now) {
    var left = _last == null
        ? 1 / 120
        : math.min((now - _last!).inMicroseconds / 1e6, .05);
    _last = now;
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

  int _slotAt(double dx) =>
      (dx / _width * widget.data.slots).ceil().clamp(1, widget.data.upto);

  void _pick(double dx, {bool done = false}) {
    if (widget.onPick == null || widget.data.upto < 1) return;
    widget.onPick!(_slotAt(dx), done);
  }

  void _hold(bool on) {
    if (_held == on) return;
    _held = on;
    _aim();
  }

  void _step(int by) {
    final upto = widget.data.upto;
    if (upto < 1) return;
    widget.onPick?.call(((widget.mark ?? upto) + by).clamp(1, upto), true);
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final by = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -1,
      LogicalKeyboardKey.arrowRight => 1,
      _ => null,
    };
    if (by == null) return KeyEventResult.ignored;
    _step(by);
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _grow.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final glass = context.glass != FtGlassMode.off;
    final active = widget.onPick != null;
    final chart = SizedBox(
      height: widget.height,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = Size(box.maxWidth, widget.height);
          if (_width != size.width) {
            _width = size.width;
            _placed = false;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !_placed) _aim();
            });
          }
          return AnimatedBuilder(
            animation: _grow,
            builder: (context, _) {
              final plot = _plot(size);
              final x = _sweeping || !_placed ? _target(plot) : _x.at;
              if (_sweeping) _x.settle(x);
              final at = Offset(x, plot.ride(x));
              final up = _lift.at.clamp(0.0, 1.0);
              final drop = Size(38 + 28 * up, 34 + 22 * up);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: -20,
                    right: -20,
                    top: -20,
                    bottom: -8,
                    child: FtGlassSource(
                      link: _picture,
                      child: ColoredBox(
                        color: t.top,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                          child: CustomPaint(
                            painter: _TracePainter(
                              plot: plot,
                              tokens: t,
                              at: at,
                              marked: widget.mark != null,
                              dot: glass ? 1 - up : null,
                              labels: widget.labels,
                              scaler: MediaQuery.textScalerOf(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (glass)
                    Positioned.fromRect(
                      rect: Rect.fromCenter(
                        center: at,
                        width: drop.width,
                        height: drop.height,
                      ),
                      child: IgnorePointer(
                        child: FtGlass(
                          style: FlowGlass.lens,
                          radius: drop.height / 2,
                          lift: .4 + .6 * up,
                          sources: [_picture],
                        ),
                      ),
                    ),
                ],
              );
            },
          );
        },
      ),
    );
    final upto = widget.data.upto, here = widget.mark ?? upto;
    // A step is only offered where there is a day to step to.
    final next = active && here < upto, previous = active && here > 1;
    return Semantics(
      label: widget.semanticLabel,
      value: widget.describe?.call(widget.mark),
      slider: active,
      increasedValue: next ? widget.describe?.call(here + 1) : null,
      decreasedValue: previous ? widget.describe?.call(here - 1) : null,
      onIncrease: next ? () => _step(1) : null,
      onDecrease: previous ? () => _step(-1) : null,
      child: !active
          ? chart
          : Focus(
              focusNode: _focus,
              onKeyEvent: _key,
              onFocusChange: (on) => setState(() {}),
              child: MouseRegion(
                cursor: SystemMouseCursors.precise,
                onHover: !widget.hover
                    ? null
                    : (e) {
                        _hold(true);
                        _pick(e.localPosition.dx);
                      },
                onExit: !widget.hover
                    ? null
                    : (_) {
                        _hold(false);
                        widget.onPick!(null, true);
                      },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (e) => _pick(e.localPosition.dx, done: true),
                  onHorizontalDragStart: (e) {
                    _hold(true);
                    _pick(e.localPosition.dx);
                  },
                  onHorizontalDragUpdate: (e) => _pick(e.localPosition.dx),
                  onHorizontalDragEnd: (e) {
                    _hold(false);
                    widget.onPick!(widget.mark, true);
                  },
                  onHorizontalDragCancel: () => _hold(false),
                  child: DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(FlowRadius.segment),
                      border:
                          _focus.hasFocus &&
                              FocusManager.instance.highlightMode ==
                                  FocusHighlightMode.traditional
                          ? Border.all(color: t.onTop, width: 2)
                          : null,
                    ),
                    child: chart,
                  ),
                ),
              ),
            ),
    );
  }
}

class _TracePainter extends CustomPainter {
  _TracePainter({
    required this.plot,
    required this.tokens,
    required this.at,
    required this.marked,
    required this.dot,
    required this.labels,
    required this.scaler,
  });
  final _Plot plot;
  final FlowTokens tokens;
  final Offset at;
  final bool marked, labels;

  /// 玻璃水滴里的实心点有多明显；为 null 时画空心圆点。
  final double? dot;
  final TextScaler scaler;

  void _label(Canvas canvas, String text, double top, {bool right = false}) {
    if (text.isEmpty) return;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: FlowText.captionSmall.copyWith(
          fontSize: 12,
          height: 1,
          color: tokens.onTop2,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout(maxWidth: plot.size.width / 2);
    painter.paint(
      canvas,
      Offset(right ? plot.size.width - painter.width : 0, top),
    );
    painter.dispose();
  }

  Path _curve(double Function(double) line, double from, double to) {
    final steps = math.max(1, ((to - from) * 20).ceil());
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final t = from + (to - from) * i / steps;
      final p = Offset(plot.x(t), plot.y(line(t)));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final d = plot.data, s = plot.shape;
    final tall = size.height >= 80;
    Paint stroke(Color color, double width) => Paint()
      ..color = color
      ..strokeWidth = width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final limit = d.limit;
    final limitY = limit == null ? 0.0 : plot.y(limit);
    if (limit != null) {
      canvas.drawLine(
        Offset(0, limitY),
        Offset(size.width, limitY),
        stroke(tokens.topLine, 1),
      );
      if (labels && tall) _label(canvas, d.limitText, limitY + 6);
    }

    final before = d.before;
    if (before != null && before.length > 1) {
      final last = math.min(before.length - 1, d.slots).toDouble();
      canvas.drawPath(
        _curve(_smooth(before), math.min(plot.from, last), last),
        stroke(tokens.topFaint, 1.5),
      );
      if (labels && tall) {
        final y = plot.y(before[math.max(0, last.toInt() - 1)]) + 7;
        _label(
          canvas,
          d.beforeText,
          math.min(y, size.height - 12),
          right: true,
        );
      }
    }
    if (labels && tall && s.base > 0) {
      _label(canvas, d.firstText, size.height - 13);
    }

    final tip = Offset(plot.x(s.reach), plot.ride(plot.x(s.reach)));
    if (d.pace && limit != null && s.reach >= d.upto - .01) {
      final to = Offset(size.width, limitY);
      final way = to - tip, length = way.distance;
      final pen = stroke(tokens.onTop, 1.8);
      for (var at = 10.0; at < length; at += 6) {
        canvas.drawPoints(ui.PointMode.points, [
          tip + way * (at / length),
        ], pen);
      }
    }
    if (s.reach > plot.from + .02 && s.values.length > 1) {
      canvas.drawPath(
        _curve(plot.line, plot.from, s.reach),
        stroke(tokens.onTop, tall ? 3.5 : 2.5),
      );
    }

    if (marked) {
      canvas.drawLine(
        at,
        Offset(at.dx, size.height),
        stroke(tokens.topLine, 1),
      );
    }
    final solid = dot;
    if (solid != null) {
      canvas.drawCircle(
        at,
        5,
        Paint()..color = tokens.onTop.withValues(alpha: solid),
      );
    } else if (marked || d.pace) {
      canvas
        ..drawCircle(at, 6, Paint()..color = tokens.top)
        ..drawCircle(at, 6, stroke(tokens.onTop, 3));
    }
  }

  @override
  bool shouldRepaint(_TracePainter old) => true;
}
