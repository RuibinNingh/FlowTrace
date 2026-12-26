import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_glass.dart';
import 'slide.dart';

/// 钱的多少随日子走的一条线，拖到哪天就停在哪天。放在 [FtTopArea] 里。
///
/// 和累计的 [FtTrace] 不同，这条线有涨有落，停下的地方后面的线变细。
class FtWave extends StatelessWidget {
  const FtWave({
    required this.values,
    required this.at,
    required this.label,
    required this.describe,
    this.ticks = const {},
    this.onAt,
    this.height,
    super.key,
  });

  /// 每天一个数，只用来画图。
  final List<double> values;
  final int at;
  final String label;
  final String Function(int index) describe;

  /// 第几格下面写什么：“11月”。
  final Map<int, String> ticks;
  final ValueChanged<int>? onAt;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final last = values.length - 1;
    final tall = height ?? (FlowLayout.isWide(context) ? 170 : 128);
    if (last < 1) return SizedBox(height: tall);
    final glass = context.glass != FtGlassMode.off;
    double x(int i, double width) => width * i / last;
    return SlideControl(
      label: label,
      value: describe(at),
      more: at < last ? describe(at + 1) : null,
      less: at > 0 ? describe(at - 1) : null,
      height: tall,
      x: (width) => x(at, width),
      onSlide: onAt == null
          ? null
          : (dx, width) =>
                onAt!((dx / width * last).round().clamp(0, last).toInt()),
      onStep: onAt == null
          ? null
          : (by) => onAt!((at + by).clamp(0, last).toInt()),
      builder: (context, size, now, lift, picture) {
        final plot = _Wave(values, size, foot: ticks.isEmpty ? 8 : 24);
        final here = Offset(now, plot.y(plot.line(now / size.width * last)));
        final drop = Size(34 + 30 * lift, 32 + 24 * lift);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -20,
              right: -20,
              top: -20,
              bottom: -4,
              child: FtGlassSource(
                link: picture,
                child: ColoredBox(
                  color: t.top,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
                    child: CustomPaint(
                      painter: _WavePainter(
                        plot: plot,
                        at: here,
                        ticks: ticks,
                        tokens: t,
                        dot: glass ? 1 - lift : null,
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
                  center: here,
                  width: drop.width,
                  height: drop.height,
                ),
                child: IgnorePointer(
                  child: FtGlass(
                    style: FlowGlass.lens,
                    radius: drop.height / 2,
                    lift: .4 + .6 * lift,
                    ground: t.top,
                    sources: [picture],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _Wave {
  _Wave(this.values, this.size, {required this.foot})
    : line = smoothLine(values),
      low = values.reduce(math.min),
      high = values.reduce(math.max);
  final List<double> values;
  final Size size;
  final double foot, low, high;
  final double Function(double) line;

  double y(double v) => high - low < 1e-9
      ? (size.height - foot) / 2
      : 10 + (1 - (v - low) / (high - low)) * (size.height - foot - 22);

  Path path(double from, double to) {
    final last = values.length - 1;
    // Two points for every pixel are more than enough.
    final steps = math.max(
      2,
      math.min(last * 6, (size.width * 2).round()) * (to - from) ~/ last,
    );
    final path = Path();
    for (var i = 0; i <= steps; i++) {
      final t = from + (to - from) * i / steps;
      final p = Offset(t / last * size.width, y(line(t)));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path;
  }
}

class _WavePainter extends CustomPainter {
  _WavePainter({
    required this.plot,
    required this.at,
    required this.ticks,
    required this.tokens,
    required this.dot,
    required this.scaler,
  });
  final _Wave plot;
  final Offset at;
  final Map<int, String> ticks;
  final FlowTokens tokens;
  final double? dot;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    final last = plot.values.length - 1;
    Paint pen(Color color, double width) => Paint()
      ..color = color
      ..strokeWidth = width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final here = (at.dx / size.width * last).clamp(0.0, last.toDouble());
    if (here < last) {
      canvas.drawPath(
        plot.path(here, last.toDouble()),
        pen(tokens.topFaint, 1.5),
      );
    }
    if (here > 0) canvas.drawPath(plot.path(0, here), pen(tokens.onTop, 3.5));
    paintTicks(canvas, size, ticks, last, tokens, scaler);
    final solid = dot;
    if (solid != null) {
      canvas.drawCircle(
        at,
        5,
        Paint()..color = tokens.onTop.withValues(alpha: solid),
      );
    } else {
      canvas
        ..drawCircle(at, 6, Paint()..color = tokens.top)
        ..drawCircle(at, 6, pen(tokens.onTop, 3));
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => true;
}

/// 图下面的月份；挤不下的不写。
void paintTicks(
  Canvas canvas,
  Size size,
  Map<int, String> ticks,
  int last,
  FlowTokens tokens,
  TextScaler scaler,
) {
  var free = double.negativeInfinity;
  for (final MapEntry(:key, :value) in ticks.entries) {
    final painter = TextPainter(
      text: TextSpan(
        text: value,
        style: FlowText.captionSmall.copyWith(
          fontSize: 12,
          height: 14 / 12,
          color: tokens.onTop2,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    final x = last <= 0 ? 0.0 : size.width * key / last;
    if (x >= free && x + painter.width <= size.width + 8) {
      painter.paint(canvas, Offset(x, size.height - painter.height));
      free = x + painter.width + 10;
    }
    painter.dispose();
  }
}
