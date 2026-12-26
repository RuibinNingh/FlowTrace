import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_drop.dart';
import 'ft_glass.dart';
import 'slide.dart';
import 'text_width.dart';

/// 带子上的一段。
@immutable
final class FtBandPart {
  const FtBandPart(this.value, this.name, this.weight, {this.says});
  final Object value;
  final String name;
  final double weight;

  /// 读屏念什么，例如“餐饮 1,038.30，19%”。
  final String? says;
}

/// 一条带子切成几段，谁占得多一眼看出来。放在 [FtTopArea] 里。
///
/// 点一段选中，其余的退后；再点一次取消。按住可以沿着带子滑，松开才选。
class FtBand extends StatelessWidget {
  const FtBand({
    required this.parts,
    required this.selected,
    required this.onSelected,
    super.key,
  });
  final List<FtBandPart> parts;
  final Object? selected;
  final ValueChanged<Object?>? onSelected;

  static double heightOf(BuildContext context) =>
      FlowLayout.isWide(context) ? 60 : 46;
  static const _gap = 2.0, _least = 4.0;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final height = heightOf(context);
    final duration = FlowMotion.of(context, FlowMotion.turn);
    const end = Radius.circular(FlowRadius.band), inner = Radius.circular(3);
    if (parts.isEmpty) {
      return Container(
        height: height,
        margin: const EdgeInsets.only(bottom: 28),
        decoration: BoxDecoration(
          color: t.onTop.withValues(alpha: .13),
          borderRadius: const BorderRadius.all(end),
        ),
      );
    }
    final total = parts.fold(0.0, (sum, part) => sum + part.weight);
    void choose(Object value) =>
        onSelected?.call(value == selected ? null : value);
    return LayoutBuilder(
      builder: (context, box) {
        final room = math.max(
          0.0,
          box.maxWidth - (parts.length - 1) * _gap - parts.length * _least,
        );
        double width(FtBandPart part) =>
            _least + (total <= 0 ? 0 : room * part.weight / total);
        final style = FlowText.caption.copyWith(height: 16 / 13);
        // A name is written where its part has room for it.
        final names = <Widget>[];
        var x = 0.0;
        for (final part in parts) {
          final on = part.value == selected;
          final look = style.copyWith(
            color: on ? t.onTop : t.onTop2,
            fontWeight: on ? FontWeight.w600 : FontWeight.w400,
          );
          final wide = textWidth(context, TextSpan(text: part.name), look);
          if (wide + 6 <= width(part)) {
            names.add(
              AnimatedPositioned(
                key: ValueKey(part.value),
                duration: duration,
                curve: FlowMotion.ease,
                left: x,
                top: 0,
                child: Text(part.name, maxLines: 1, style: look),
              ),
            );
          }
          x += width(part) + _gap;
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            FtDrop(
              selected: selected,
              onSelected: onSelected == null ? null : choose,
              outset: 5,
              radius: FlowRadius.band + 4,
              child: SizedBox(
                height: height,
                child: Row(
                  children: [
                    for (final (i, part) in parts.indexed) ...[
                      if (i > 0) const SizedBox(width: _gap),
                      FtDropSpot(
                        key: ValueKey(part.value),
                        value: part.value,
                        child: Semantics(
                          button: true,
                          selected: part.value == selected,
                          label: part.says ?? part.name,
                          child: InkWell(
                            overlayColor: FtDrop.overlay(context),
                            splashFactory: NoSplash.splashFactory,
                            onTap: onSelected == null
                                ? null
                                : () => choose(part.value),
                            child: AnimatedOpacity(
                              opacity:
                                  selected == null || part.value == selected
                                  ? 1
                                  : .38,
                              duration: FlowMotion.of(context, FlowMotion.fast),
                              child: AnimatedContainer(
                                duration: duration,
                                curve: FlowMotion.ease,
                                width: width(part),
                                height: height,
                                decoration: BoxDecoration(
                                  color: t.onTop,
                                  borderRadius: BorderRadius.horizontal(
                                    left: i == 0 ? end : inner,
                                    right: i == parts.length - 1 ? end : inner,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: FlowSpace.x3),
            ExcludeSemantics(
              child: SizedBox(
                height: 16 * MediaQuery.textScalerOf(context).scale(1),
                child: Stack(clipBehavior: Clip.none, children: names),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 一条细带子的颜色。
enum FtBandTone { plain, over, kept }

/// 正文里的细带子：每个月一条，或者预算用了多少。[parts] 是占全长的比例。
class FtMiniBand extends StatelessWidget {
  const FtMiniBand({
    required this.parts,
    this.mark,
    this.height = 14,
    this.track = false,
    super.key,
  });
  final List<({double part, FtBandTone tone, bool faded})> parts;

  /// 竖线在哪儿：预算。
  final double? mark;
  final double height;

  /// 是否垫一条浅底，表示总共这么长。
  final bool track;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size(double.infinity, height),
        painter: _MiniPainter(this, context.ft),
      ),
    ),
  );
}

class _MiniPainter extends CustomPainter {
  _MiniPainter(this.band, this.t);
  final FtMiniBand band;
  final FlowTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    if (band.track) canvas.drawRRect(whole, Paint()..color = t.cell);
    var x = 0.0;
    final end = Radius.circular(size.height / 2);
    const inner = Radius.circular(2);
    final shown = [
      for (final part in band.parts)
        if (part.part > 0) part,
    ];
    for (final (i, part) in shown.indexed) {
      final width = math.max(2.0, part.part * size.width - (i > 0 ? 1.5 : 0));
      final left = i == 0 ? 0.0 : x + 1.5;
      final right = math.min(left + width, size.width);
      final color = switch (part.tone) {
        FtBandTone.plain => t.accent,
        FtBandTone.over => t.danger,
        FtBandTone.kept => t.income.withValues(alpha: .55),
      };
      canvas.drawRRect(
        RRect.fromLTRBAndCorners(
          left,
          0,
          right,
          size.height,
          topLeft: i == 0 ? end : inner,
          bottomLeft: i == 0 ? end : inner,
          topRight: band.track || part.tone == FtBandTone.kept ? end : inner,
          bottomRight: band.track || part.tone == FtBandTone.kept ? end : inner,
        ),
        Paint()..color = part.faded ? color.withValues(alpha: .2) : color,
      );
      x = right;
    }
    if (band.mark case final mark?) {
      canvas.drawRect(
        Rect.fromLTWH(
          (mark * size.width).clamp(0, size.width - 1.5),
          -5,
          1.5,
          size.height + 10,
        ),
        Paint()..color = t.ink,
      );
    }
  }

  @override
  bool shouldRepaint(_MiniPainter old) => old.band != band || old.t != t;
}

/// 预算那条带子：尽头就是预算，按住尽头可以拖。放在 [FtTopArea] 里。
///
/// 所有数值同一单位，[scale] 是整条带子有多长。
class FtPlanBand extends StatelessWidget {
  const FtPlanBand({
    required this.used,
    required this.limit,
    required this.scale,
    required this.label,
    required this.value,
    required this.usedText,
    required this.limitText,
    this.due,
    this.step = 1,
    this.least = 0,
    this.onChanged,
    this.onDone,
    super.key,
  });
  final double used, limit, scale;

  /// 按日子算今天该花到哪儿；为 null 时不画。
  final double? due;
  final String label, value, usedText, limitText;

  /// 拖一格是多少，最少拖到哪儿。
  final double step, least;

  /// 为 null 时只看不能拖。
  final ValueChanged<double>? onChanged;
  final VoidCallback? onDone;

  double _snap(double value) =>
      ((value / step).round() * step).clamp(math.max(least, step), scale);

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final height = FtBand.heightOf(context);
    final liquid = context.glass == FtGlassMode.liquid;
    final glass = context.glass != FtGlassMode.off;
    final brightness = Theme.of(context).brightness;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SlideControl(
          label: label,
          value: value,
          more: onChanged != null && limit < scale ? '多一点' : null,
          less: onChanged != null && limit > math.max(least, step)
              ? '少一点'
              : null,
          height: height,
          x: (width) => width * limit / scale,
          onSlide: onChanged == null
              ? null
              : (dx, width) => onChanged!(_snap(dx / width * scale)),
          onStep: onChanged == null
              ? null
              : (by) => onChanged!(_snap(limit + by * step)),
          onDone: onDone,
          builder: (context, size, x, lift, picture) {
            final up = glass ? lift : 0.0;
            final w = 22 + 26 * up, h = height + 10 + 12 * up;
            final rect = Rect.fromCenter(
              center: Offset(x, height / 2),
              width: w,
              height: h,
            );
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: -20,
                  right: -20,
                  top: -14,
                  bottom: -14,
                  child: FtGlassSource(
                    link: picture,
                    child: ColoredBox(
                      color: t.top,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        child: CustomPaint(
                          painter: _PlanPainter(this, t, x / size.width),
                        ),
                      ),
                    ),
                  ),
                ),
                if (onChanged != null) ...[
                  Positioned.fromRect(
                    rect: rect,
                    child: CustomPaint(
                      painter: FtDropFace(
                        tokens: t,
                        top: true,
                        glass: glass,
                        lift: liquid ? up : 0,
                        radius: FlowRadius.band,
                        brightness: brightness,
                      ),
                    ),
                  ),
                  if (liquid && up > .02)
                    Positioned.fromRect(
                      rect: rect,
                      child: FtGlass(
                        style: FlowGlass.slide,
                        radius: math.min(FlowRadius.band, w / 2),
                        lift: up,
                        ground: t.top,
                        sources: [picture],
                      ),
                    ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: FlowSpace.x3),
        _marks(context, t),
      ],
    );
  }

  /// 两个说明各在自己的位置下面，挤到一起时左边的让开。
  Widget _marks(BuildContext context, FlowTokens t) => ExcludeSemantics(
    child: LayoutBuilder(
      builder: (context, box) {
        final style = FlowText.caption.copyWith(
          color: t.onTop2,
          height: 16 / 13,
          fontFeatures: FlowText.tabular,
        );
        final strong = style.copyWith(
          color: t.onTop,
          fontWeight: FontWeight.w600,
        );
        final width = box.maxWidth;
        final a = textWidth(context, TextSpan(text: usedText), style);
        final b = textWidth(context, TextSpan(text: limitText), strong);
        final right = (width * limit / scale - b / 2)
            .clamp(0.0, math.max(0.0, width - b))
            .toDouble();
        final at = width * (due ?? used) / scale - (due == null ? 0 : a);
        var left = math.min(at, right - a - 10);
        if (due == null) left = math.min(0.0, right - a - 10);
        // No room before the limit: it stands behind it.
        final behind = left < 0 && right < a + 10;
        return SizedBox(
          height: 16 * MediaQuery.textScalerOf(context).scale(1),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: behind ? right + b + 10 : math.max<double>(0, left),
                child: Text(usedText, maxLines: 1, style: style),
              ),
              Positioned(
                left: right,
                child: Text(limitText, maxLines: 1, style: strong),
              ),
            ],
          ),
        );
      },
    ),
  );
}

class _PlanPainter extends CustomPainter {
  _PlanPainter(this.band, this.t, this.at);
  final FtPlanBand band;
  final FlowTokens t;

  /// 把手现在在哪儿，拖动时比预算晚一点到。
  final double at;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(FlowRadius.band),
    );
    double x(double v) => (v / band.scale).clamp(0, 1) * size.width;
    final end = at.clamp(0.0, 1.0) * size.width, used = x(band.used);
    canvas
      ..save()
      ..clipRRect(whole)
      ..drawRect(
        Offset.zero & size,
        Paint()..color = t.onTop.withValues(alpha: .13),
      )
      ..drawRect(
        Rect.fromLTRB(0, 0, end, size.height),
        Paint()..color = t.onTop.withValues(alpha: .42),
      )
      ..drawRect(
        Rect.fromLTRB(0, 0, math.min(used, end), size.height),
        Paint()..color = t.onTop,
      );
    if (used > end) {
      final over = Rect.fromLTRB(end, 0, used, size.height);
      canvas
        ..save()
        ..clipRect(over)
        ..drawRect(over, Paint()..color = FlowTokens.overBand);
      final pen = Paint()
        ..color = FlowTokens.overBandDeep
        ..strokeWidth = 5;
      for (var i = end - size.height; i < used + size.height; i += 11) {
        canvas.drawLine(
          Offset(i, size.height),
          Offset(i + size.height * .5, 0),
          pen,
        );
      }
      canvas.restore();
    }
    if (band.due case final due?) {
      canvas.drawRect(
        Rect.fromLTWH(x(due) - 1, 0, 2, size.height),
        Paint()..color = x(due) < used ? t.top : t.onTop2,
      );
    }
    canvas
      ..drawRect(
        Rect.fromLTWH(end - 1, 0, 2, size.height),
        Paint()..color = t.onTop,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_PlanPainter old) =>
      old.at != at || old.band != band || old.t != t;
}
