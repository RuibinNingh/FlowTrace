import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'flow_tokens.dart';
import 'ft_glass.dart';
import 'slide.dart';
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

  /// 换了月份就换一个，线会从头走一遍；换分类时不变，线会变形成新的样子。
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
  const _Shape({
    required this.values,
    required this.base,
    required this.top,
    required this.reach,
    required this.from,
    required this.before,
    required this.limit,
    required this.beforeShown,
    required this.limitShown,
    required this.paceShown,
    required this.beforeText,
    required this.limitText,
    required this.firstText,
  });
  final List<double> values;
  final double base, top, reach;

  /// 从哪一格起笔；第一格就很高时是 1，否则是 0。
  final double from;
  final List<double>? before;
  final double? limit;

  /// 细线、预算线、虚线各有多明显；有的分类没有这些，换过去时淡出。
  final double beforeShown, limitShown, paceShown;
  final String beforeText, limitText, firstText;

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
    final thin = before != null && before.length > 1;
    return _Shape(
      values: d.values,
      base: base,
      top: base + (peak - base) * 1.06,
      reach: d.upto.toDouble(),
      from: base > 0 ? 1 : 0,
      before: thin ? before : null,
      limit: d.limit,
      beforeShown: thin ? 1 : 0,
      limitShown: d.limit == null ? 0 : 1,
      paceShown: d.pace && d.limit != null ? 1 : 0,
      beforeText: d.beforeText,
      limitText: d.limitText,
      firstText: d.firstText,
    );
  }

  /// 同样的线，还没开始走。
  _Shape get unwalked => _Shape(
    values: values,
    base: base,
    top: top,
    reach: 0,
    from: from,
    before: before,
    limit: limit,
    beforeShown: beforeShown,
    limitShown: limitShown,
    paceShown: paceShown,
    beforeText: beforeText,
    limitText: limitText,
    firstText: firstText,
  );

  _Shape mix(_Shape to, double t) {
    if (t >= 1) return to;
    double m(double a, double b) => a + (b - a) * t;
    List<double> all(List<double> a, List<double> b) => [
      for (var i = 0; i < b.length; i++) m(i < a.length ? a[i] : b[i], b[i]),
    ];
    final thin = before, next = to.before, line = limit, goal = to.limit;
    return _Shape(
      values: all(values, to.values),
      base: m(base, to.base),
      top: m(top, to.top),
      reach: m(reach, to.reach),
      from: m(from, to.from),
      before: thin == null || next == null ? next ?? thin : all(thin, next),
      limit: line == null || goal == null ? goal ?? line : m(line, goal),
      beforeShown: m(beforeShown, to.beforeShown),
      limitShown: m(limitShown, to.limitShown),
      paceShown: m(paceShown, to.paceShown),
      beforeText: next == null ? beforeText : to.beforeText,
      limitText: goal == null ? limitText : to.limitText,
      firstText: to.from == 0 ? firstText : to.firstText,
    );
  }
}

class _Plot {
  _Plot(this.data, this.shape, this.size)
    : line = smoothLine(shape.values),
      foot = size.height >= 80 ? 8 + 16 * shape.from : 8;
  final FtTraceData data;
  final _Shape shape;
  final Size size;
  final double Function(double) line;
  final double foot;
  static const head = 6.0;

  double get slot => size.width / data.slots;

  double get from => shape.from;
  double x(double t) => (t < 1 ? t * .5 : t - .5) * slot;
  double y(double v) =>
      size.height -
      foot -
      // Between two shapes the start of the line can be under the base.
      math.max(v - shape.base, 0) /
          (shape.top - shape.base) *
          (size.height - foot - head);

  /// 线在横坐标 [px] 处的高度。
  double ride(double px) => y(
    line((px / slot + .5).clamp(from, math.max(from, shape.reach)).toDouble()),
  );
}

class _FtTraceState extends State<FtTrace> with TickerProviderStateMixin {
  final _picture = FtGlassLink();
  final _focus = FocusNode();
  late final _grow = AnimationController(vsync: this, value: 1);
  late final Ticker _ticker;
  late _Shape _from = _Shape.of(widget.data), _to = _from;
  bool _sweeping = false, _held = false, _placed = false;
  int _run = 0;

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
    _ticker = createTicker(_tick);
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
      a.limit == b.limit &&
      a.paceShown == b.paceShown &&
      a.beforeText == b.beforeText &&
      a.limitText == b.limitText &&
      a.firstText == b.firstText &&
      listEquals(a.values, b.values) &&
      listEquals(a.before, b.before);

  void _start({required bool fresh}) {
    final run = ++_run;
    if (_still) {
      _sweeping = false;
      _from = _to;
      _grow.value = 1;
      setState(() {});
      _aim();
      return;
    }
    if (fresh) _from = _to.unwalked;
    // Corrected figures can arrive while the line is still being drawn; the
    // drop stays on its tip.
    _sweeping = fresh || _sweeping;
    _grow
      ..duration = fresh ? const Duration(milliseconds: 720) : FlowMotion.turn
      ..forward(from: 0).whenCompleteOrCancel(() {
        if (!mounted || run != _run) return;
        // The last frames may have been skipped; do not leave it behind.
        if (_sweeping && _width > 0) {
          _x.settle(_target(_plot(Size(_width, widget.height))));
        }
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
    final chart = RepaintBoundary(
      child: SizedBox(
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

  void _label(
    Canvas canvas,
    String text,
    double top,
    double shown, {
    bool right = false,
  }) {
    if (text.isEmpty || shown <= 0) return;
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: FlowText.captionSmall.copyWith(
          fontSize: 12,
          height: 1,
          color: _fade(tokens.onTop2, shown),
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

  static Color _fade(Color color, double shown) =>
      shown >= 1 ? color : color.withValues(alpha: color.a * shown);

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

    final limit = s.limit;
    final limitY = limit == null ? 0.0 : plot.y(limit);
    // On its way to a much smaller scale it leaves through the top; it must not
    // be drawn across what stands above the line.
    final room = (1 + limitY / 14).clamp(0.0, 1.0);
    final limitShown = s.limitShown * room, paceShown = s.paceShown * room;
    if (limit != null && limitShown > 0) {
      canvas.drawLine(
        Offset(0, limitY),
        Offset(size.width, limitY),
        stroke(_fade(tokens.topLine, limitShown), 1),
      );
      if (labels && tall) {
        _label(canvas, s.limitText, limitY + 6, limitShown);
      }
    }

    final before = s.before;
    if (before != null && s.beforeShown > 0) {
      final last = math.min(before.length - 1, d.slots).toDouble();
      canvas.drawPath(
        _curve(smoothLine(before), math.min(plot.from, last), last),
        stroke(_fade(tokens.topFaint, s.beforeShown), 1.5),
      );
      if (labels && tall) {
        final y = plot.y(before[math.max(0, last.toInt() - 1)]) + 7;
        _label(
          canvas,
          s.beforeText,
          math.min(y, size.height - 12),
          s.beforeShown,
          right: true,
        );
      }
    }
    if (labels && tall) {
      _label(canvas, s.firstText, size.height - 13, s.from);
    }

    final tip = Offset(plot.x(s.reach), plot.ride(plot.x(s.reach)));
    if (paceShown > 0 && limit != null && s.reach >= d.upto - .01) {
      final to = Offset(size.width, limitY);
      final way = to - tip, length = way.distance;
      final pen = stroke(_fade(tokens.onTop, paceShown), 1.8);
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
