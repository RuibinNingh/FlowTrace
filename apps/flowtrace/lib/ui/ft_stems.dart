import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_wave.dart' show paintTicks;
import 'slide.dart';

/// 一根柱线：落在哪一格，有多高（0–1），是不是突出的。
typedef FtStem = ({int slot, double size, bool strong});

/// 每笔账（或每一天）立成一根细柱，落在日子上。放在 [FtTopArea] 里。
///
/// 搜索、导入、同步用它说明“都在哪些时候”；给出 [range] 和 [onRange] 后两头
/// 可以拖，用来选一段时间。
class FtStems extends StatelessWidget {
  const FtStems({
    required this.slots,
    required this.stems,
    required this.label,
    this.ticks = const {},
    this.hollow = false,
    this.range,
    this.onRange,
    this.describe,
    this.height,
    super.key,
  });

  /// 一共多少格。
  final int slots;
  final List<FtStem> stems;
  final String label;
  final Map<int, String> ticks;

  /// 突出的那些画成空心：还没同步。
  final bool hollow;

  /// 选中的一段，两头都含。
  final (int, int)? range;
  final void Function(int from, int to)? onRange;
  final double? height;

  /// 读屏念出从哪一格到哪一格，例如“10月1日到12月26日”。
  final String Function(int from, int to)? describe;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final tall = height ?? (FlowLayout.isWide(context) ? 132.0 : 98.0);
    final scaler = MediaQuery.textScalerOf(context);
    final chosen = range, change = onRange;
    if (chosen == null || change == null || slots < 2) {
      return Semantics(
        label: label,
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(double.infinity, tall),
            painter: _StemPainter(this, t, scaler),
          ),
        ),
      );
    }
    return _RangeStems(
      stems: this,
      height: tall,
      from: chosen.$1,
      to: chosen.$2,
      onRange: change,
    );
  }
}

class _RangeStems extends StatefulWidget {
  const _RangeStems({
    required this.stems,
    required this.height,
    required this.from,
    required this.to,
    required this.onRange,
  });
  final FtStems stems;
  final double height;
  final int from, to;
  final void Function(int from, int to) onRange;
  @override
  State<_RangeStems> createState() => _RangeStemsState();
}

class _RangeStemsState extends State<_RangeStems> {
  bool? _second;

  void _slide(double dx, double width) {
    final slots = widget.stems.slots;
    final at = (dx / width * slots - .5).round().clamp(0, slots - 1);
    // The nearer end follows the finger until it lets go.
    final second = _second ??=
        (at - widget.from).abs() > (at - widget.to).abs() || at > widget.to;
    second
        ? widget.onRange(widget.from, math.max(at, widget.from))
        : widget.onRange(math.min(at, widget.to), widget.to);
  }

  @override
  Widget build(BuildContext context) {
    final slots = widget.stems.slots;
    String says(int to) =>
        widget.stems.describe?.call(widget.from, to) ??
        '第 ${widget.from + 1} 到第 ${to + 1} 格';
    return SlideControl(
      label: widget.stems.label,
      value: says(widget.to),
      height: widget.height,
      more: widget.to < slots - 1 ? says(widget.to + 1) : null,
      less: widget.to > widget.from ? says(widget.to - 1) : null,
      x: (width) => width * (widget.to + .5) / slots,
      onSlide: _slide,
      onStep: (by) => widget.onRange(
        widget.from,
        (widget.to + by).clamp(widget.from, slots - 1),
      ),
      onDone: () => _second = null,
      builder: (context, size, x, lift, _) => CustomPaint(
        size: size,
        painter: _StemPainter(
          widget.stems,
          context.ft,
          MediaQuery.textScalerOf(context),
          lift: lift,
        ),
      ),
    );
  }
}

class _StemPainter extends CustomPainter {
  _StemPainter(this.stems, this.t, this.scaler, {this.lift = 0});
  final FtStems stems;
  final FlowTokens t;
  final TextScaler scaler;
  final double lift;

  @override
  void paint(Canvas canvas, Size size) {
    final foot = stems.ticks.isEmpty ? 0.0 : 24.0;
    final ground = size.height - foot;
    final slot = size.width / math.max(1, stems.slots);
    final width = (slot * .6).clamp(1.5, 6.0);
    double x(int i) => (i + .5) * slot;
    final range = stems.range;
    if (range != null) {
      final from = x(range.$1) - slot / 2, to = x(range.$2) + slot / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(from, 0, to, ground),
          const Radius.circular(FlowRadius.segment),
        ),
        Paint()..color = t.onTop.withValues(alpha: .13 + .05 * lift),
      );
    }
    for (final stem in stems.stems) {
      final inside =
          range == null || stem.slot >= range.$1 && stem.slot <= range.$2;
      final tall = math.max(4.0, stem.size.clamp(0, 1) * (ground - 8));
      final shape = RRect.fromRectAndRadius(
        Rect.fromLTWH(x(stem.slot) - width / 2, ground - tall, width, tall),
        Radius.circular(width / 2),
      );
      final bright = stem.strong && inside;
      if (bright && stems.hollow) {
        canvas.drawRRect(
          shape.inflate(1),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.5
            ..color = t.onTop,
        );
      } else {
        canvas.drawRRect(
          shape,
          Paint()..color = t.onTop.withValues(alpha: bright ? 1 : .34),
        );
      }
    }
    if (range != null) {
      for (final at in [x(range.$1) - slot / 2, x(range.$2) + slot / 2]) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset(at, ground / 2),
              width: 4,
              height: ground,
            ),
            const Radius.circular(2),
          ),
          Paint()..color = t.onTop,
        );
      }
    }
    paintTicks(canvas, size, stems.ticks, stems.slots, t, scaler);
  }

  @override
  bool shouldRepaint(_StemPainter old) =>
      old.stems != stems || old.t != t || old.lift != lift;
}
