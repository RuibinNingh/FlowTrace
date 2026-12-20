import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'flow_tokens.dart';

/// 柱状图的一根柱子。
final class FtBar {
  const FtBar({
    required this.value,
    required this.label,
    required this.valueText,
    this.axisLabel,
    this.highlight = false,
    this.future = false,
  });

  /// 只用于计算高度（可以是元或分，同一组内一致即可）。负数按 0 画。
  final double value;

  /// 提示里的日期，例如“12月14日 周一”。
  final String label;

  /// 提示里的金额，例如“¥217.00”。
  final String valueText;

  /// 横轴刻度文字；为 null 时不画。
  final String? axisLabel;

  /// 今天 / 当前期间：用强调色。
  final bool highlight;

  /// 尚未到来的日子：不画占位线，不能选。
  final bool future;
}

/// 单一系列柱状图（每日支出、每月支出）。
///
/// 规范：柱宽 ≤ 24、顶部 4px 圆角、底部方角；纵轴 3 个整数刻度；
/// 悬停 / 点按 / 方向键显示提示；单根柱子超过第二名 2.2 倍时截断并标出实际金额。
class FtBarChart extends StatefulWidget {
  const FtBarChart({
    required this.bars,
    this.height = 150,
    this.tickFormat,
    this.semanticLabel,
    this.onSelect,
    super.key,
  });
  final List<FtBar> bars;
  final double height;

  /// 纵轴刻度格式化（传入与 [FtBar.value] 同单位的数值）。
  final String Function(double value)? tickFormat;
  final String? semanticLabel;
  final ValueChanged<int>? onSelect;

  @override
  State<FtBarChart> createState() => _FtBarChartState();
}

class _FtBarChartState extends State<FtBarChart> {
  int? _active;
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _pick(int? index) {
    if (index == _active) return;
    setState(() => _active = index);
    if (index != null) widget.onSelect?.call(index);
  }

  int? _indexAt(double dx, double width) {
    final n = widget.bars.length;
    if (n == 0) return null;
    final left = _ChartGeometry.leftGutter;
    final slot = (width - left) / n;
    final i = ((dx - left) / slot).floor();
    if (i < 0 || i >= n || widget.bars[i].future) return null;
    return i;
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final geometry = _ChartGeometry.of(widget.bars);
    final format = widget.tickFormat ?? (v) => v.round().toString();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final active = _active;
        final chart = CustomPaint(
          size: Size(width, widget.height + 22),
          painter: _BarPainter(
            bars: widget.bars,
            geometry: geometry,
            active: active,
            tokens: t,
            chartHeight: widget.height,
            tickFormat: format,
            textScaler: MediaQuery.textScalerOf(context),
          ),
        );
        Widget? tip;
        if (active != null && active < widget.bars.length) {
          final bar = widget.bars[active];
          final slot = (width - _ChartGeometry.leftGutter) / widget.bars.length;
          final x = _ChartGeometry.leftGutter + slot * active + slot / 2;
          final top = geometry.barTop(bar.value, widget.height);
          tip = Positioned(
            left: (x - 80).clamp(0, math.max(0, width - 160)).toDouble(),
            width: 160,
            top: math.max(0, top - 36),
            child: IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: t.ink,
                    borderRadius: BorderRadius.circular(FlowRadius.segment),
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: bar.value > 0 ? bar.valueText : '没有支出',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        TextSpan(text: '  ${bar.label}'),
                      ],
                    ),
                    maxLines: 1,
                    style: FlowText.captionSmall.copyWith(
                      color: t.ground,
                      fontSize: 12,
                      fontFeatures: FlowText.tabular,
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        return Semantics(
          label: widget.semanticLabel,
          child: Focus(
            focusNode: _focus,
            onKeyEvent: (node, event) {
              if (event is! KeyDownEvent) return KeyEventResult.ignored;
              final n = widget.bars.length;
              final current = _active ?? -1;
              int? next;
              if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
                next = current + 1;
              } else if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
                next = current < 0 ? n - 1 : current - 1;
              }
              if (next == null) return KeyEventResult.ignored;
              while (next! >= 0 && next < n && widget.bars[next].future) {
                next += next > current ? 1 : -1;
              }
              if (next < 0 || next >= n) return KeyEventResult.handled;
              _pick(next);
              return KeyEventResult.handled;
            },
            child: MouseRegion(
              onHover: (e) => _pick(_indexAt(e.localPosition.dx, width)),
              onExit: (_) => _pick(null),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (e) {
                  _focus.requestFocus();
                  _pick(_indexAt(e.localPosition.dx, width));
                },
                child: Stack(clipBehavior: Clip.none, children: [chart, ?tip]),
              ),
            ),
          ),
        );
      },
    );
  }
}

final class _ChartGeometry {
  _ChartGeometry(this.cap, this.clipped);
  static const leftGutter = 38.0;
  static const top = 18.0;
  final double cap;
  final bool clipped;

  factory _ChartGeometry.of(List<FtBar> bars) {
    final sorted = bars.map((b) => b.value).where((v) => v > 0).toList()
      ..sort((a, b) => b.compareTo(a));
    final max = sorted.firstOrNull ?? 0;
    final second = sorted.length > 1 ? sorted[1] : max;
    final clipped = sorted.length > 2 && max > second * 2.2;
    return _ChartGeometry(niceCeil(clipped ? second * 1.1 : max), clipped);
  }

  static double niceCeil(double v) {
    if (v <= 0) return 100;
    final p = math.pow(10, (math.log(v) / math.ln10).floor()).toDouble();
    for (final m in const [1, 1.5, 2, 2.5, 3, 4, 5, 6, 8, 10]) {
      if (m * p >= v - 1e-9) return m * p;
    }
    return 10 * p;
  }

  double y(double value, double height) =>
      top + height - (math.min(value, cap) / cap) * height;

  double barTop(double value, double height) =>
      math.min(y(value, height), top + height - 1.5);
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.bars,
    required this.geometry,
    required this.active,
    required this.tokens,
    required this.chartHeight,
    required this.tickFormat,
    required this.textScaler,
  });
  final List<FtBar> bars;
  final _ChartGeometry geometry;
  final int? active;
  final FlowTokens tokens;
  final double chartHeight;
  final String Function(double) tickFormat;
  final TextScaler textScaler;

  void _text(
    Canvas canvas,
    String text,
    Offset at, {
    TextAlign align = TextAlign.center,
    Color? color,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: FlowText.captionSmall.copyWith(
          fontSize: 10,
          color: color ?? tokens.ink2,
          fontFeatures: FlowText.tabular,
        ),
      ),
      textDirection: TextDirection.ltr,
      textScaler: textScaler,
    )..layout();
    final dx = switch (align) {
      TextAlign.right || TextAlign.end => at.dx - painter.width,
      TextAlign.left || TextAlign.start => at.dx,
      _ => at.dx - painter.width / 2,
    };
    painter.paint(canvas, Offset(dx, at.dy - painter.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final left = _ChartGeometry.leftGutter;
    final base = _ChartGeometry.top + chartHeight;
    final grid = Paint()
      ..color = tokens.line
      ..strokeWidth = 1;
    for (final tick in [0.0, geometry.cap / 2, geometry.cap]) {
      final y = geometry.y(tick, chartHeight);
      canvas.drawLine(Offset(left, y), Offset(size.width, y), grid);
      _text(
        canvas,
        tickFormat(tick),
        Offset(left - 8, y),
        align: TextAlign.right,
      );
    }
    final n = bars.length;
    if (n == 0) return;
    final slot = (size.width - left) / n;
    final width = math.min(24.0, math.max(3.0, slot * .56));
    for (var i = 0; i < n; i++) {
      final bar = bars[i];
      final x = left + i * slot + (slot - width) / 2;
      final color = i == active || bar.highlight
          ? tokens.accent
          : Color.lerp(tokens.ink, tokens.ground, .18)!;
      if (bar.value > 0) {
        final top = geometry.barTop(bar.value, chartHeight);
        final r = math.min(math.min(4.0, width / 2), (base - top) / 2);
        final rect = RRect.fromRectAndCorners(
          Rect.fromLTRB(x, top, x + width, base),
          topLeft: Radius.circular(r),
          topRight: Radius.circular(r),
        );
        canvas.drawRRect(rect, Paint()..color = color);
        if (bar.value > geometry.cap) {
          final by = top + 10;
          final cut = Paint()
            ..color = tokens.ground
            ..strokeWidth = 2;
          canvas.drawLine(
            Offset(x - 2, by + 3),
            Offset(x + width + 2, by - 1),
            cut,
          );
          canvas.drawLine(
            Offset(x - 2, by + 7),
            Offset(x + width + 2, by + 3),
            cut,
          );
          _text(
            canvas,
            bar.valueText,
            Offset(x + width + 5, top + 6),
            align: TextAlign.left,
          );
        }
      } else if (!bar.future) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, base - 1.5, width, 1.5),
            const Radius.circular(.75),
          ),
          Paint()..color = tokens.lineStrong,
        );
      }
      if (bar.axisLabel != null) {
        _text(canvas, bar.axisLabel!, Offset(x + width / 2, base + 14));
      }
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.bars != bars ||
      old.active != active ||
      old.tokens != tokens ||
      old.chartHeight != chartHeight;
}
