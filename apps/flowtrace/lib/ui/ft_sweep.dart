import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';

/// 登录和锁屏上那条线：打开时自己画出来一次，不代表任何数字。
///
/// 放在 `FtTopArea` 里；关掉动画时直接画好。
class FtSweep extends StatefulWidget {
  const FtSweep({super.key});
  @override
  State<FtSweep> createState() => _FtSweepState();
}

class _FtSweepState extends State<FtSweep> with SingleTickerProviderStateMixin {
  late final AnimationController _drawn;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _drawn = AnimationController(vsync: this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _drawn.value = 1;
    } else {
      _drawn
        ..duration = const Duration(milliseconds: 900)
        ..forward();
    }
  }

  @override
  void dispose() {
    _drawn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, FlowLayout.isWide(context) ? 104 : 132),
        painter: _SweepPainter(_drawn, context.ft.onTop),
      ),
    ),
  );
}

class _SweepPainter extends CustomPainter {
  _SweepPainter(this.drawn, this.color) : super(repaint: drawn);
  final Animation<double> drawn;
  final Color color;

  static const _steps = [
    0.0,
    .3,
    .33,
    .38,
    .4,
    .52,
    .55,
    .6,
    .62,
    .8,
    .83,
    1.0,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    const edge = 4.0;
    final w = size.width - edge * 2, h = size.height - edge * 2;
    Offset at(int i) =>
        Offset(edge + w * i / (_steps.length - 1), edge + h * (1 - _steps[i]));
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < _steps.length; i++) {
      final a = at(i - 1), b = at(i), mid = (a.dx + b.dx) / 2;
      path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
    }
    final ui.PathMetric line = path.computeMetrics().first;
    final to = line.length * Curves.easeInOutCubic.transform(drawn.value);
    canvas.drawPath(
      line.extractPath(0, to),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
    if (line.getTangentForOffset(to) case final end?) {
      canvas.drawCircle(end.position, edge, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_SweepPainter old) =>
      old.color != color || old.drawn != drawn;
}
