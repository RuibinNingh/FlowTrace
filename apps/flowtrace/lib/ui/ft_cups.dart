import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_drop.dart';
import 'ft_glass.dart';
import 'ft_ledger.dart';
import 'slide.dart';

/// 一只杯子：杯口是上限，水面是用了多少。
@immutable
final class FtCup {
  const FtCup(
    this.value,
    this.name,
    this.part, {
    required this.text,
    this.says,
  });
  final Object value;
  final String name;

  /// 用掉的占上限多少；大于 1 就是满出来了。
  final double part;

  /// 写在杯子里的字，例如“54%”。
  final String text;
  final String? says;
}

/// 一排杯子，第一只通常是总数，宽一倍。放在 [FtTopArea] 里。
///
/// [due] 是按日子算今天该到的高度，一条虚线横过所有杯子；水面高过它就是花快了。
class FtCups extends StatelessWidget {
  const FtCups({
    required this.cups,
    required this.selected,
    required this.onSelected,
    this.due,
    this.dueText,
    this.lead = true,
    super.key,
  });
  final List<FtCup> cups;

  /// 第一只是总数，宽一倍；一本账一只时没有总数。
  final bool lead;
  final Object? selected;
  final ValueChanged<Object>? onSelected;
  final double? due;
  final String? dueText;

  static double heightOf(BuildContext context) =>
      FlowLayout.isWide(context) ? 184 : 158;
  double get _first => lead ? 1.9 : 1;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final height = heightOf(context);
    final small = FlowText.caption.copyWith(
      color: t.onTop2,
      height: 16 / 13,
      fontSize: wide ? 14 : 13,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 16 * FtBillLine.scaleOf(context),
          child: dueText == null
              ? null
              : Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    CustomPaint(
                      size: const Size(20, 2),
                      painter: _DuePainter(t.onTop),
                    ),
                    const SizedBox(width: 7),
                    Text(dueText!, style: small),
                  ],
                ),
        ),
        // Room for what has run over.
        SizedBox(height: cups.any((c) => c.part > 1) ? 30 : 18),
        LayoutBuilder(
          builder: (context, box) {
            final units = cups.length - 1 + _first;
            final gap = wide ? 12.0 : 10.0;
            final room = box.maxWidth - gap * (cups.length - 1);
            // Narrower than this a percentage no longer fits.
            final unit = math.max(39.0, wide ? 104.0 : room / units);
            final all = unit * units + gap * (cups.length - 1);
            final scrolls = all > box.maxWidth + .5;
            final space = scrolls || cups.length < 2
                ? gap
                : gap + math.min(44, (box.maxWidth - all) / (cups.length - 1));
            double width(int i) => i == 0 ? unit * _first : unit;
            final whole = unit * units + space * (cups.length - 1);
            final row = FtDrop(
              selected: selected,
              onSelected: onSelected,
              outset: 6,
              radius: 24,
              picture: true,
              child: SizedBox(
                width: whole,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: height,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Row(
                            children: [
                              for (final (i, cup) in cups.indexed) ...[
                                if (i > 0) SizedBox(width: space),
                                FtDropSpot(
                                  key: ValueKey(cup.value),
                                  value: cup.value,
                                  child: _cup(
                                    context,
                                    cup,
                                    width(i),
                                    height,
                                    t,
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (due != null)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: due!.clamp(0, 1) * height - 1,
                              child: IgnorePointer(
                                child: CustomPaint(
                                  size: const Size(double.infinity, 2),
                                  painter: _DuePainter(
                                    t.onTop,
                                    below: t.top,
                                    covered: [
                                      for (final (i, cup) in cups.indexed)
                                        if (cup.part >= due!)
                                          (
                                            i == 0
                                                ? 0.0
                                                : width(0) +
                                                      space +
                                                      (unit + space) * (i - 1),
                                            width(i),
                                          ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    ExcludeSemantics(
                      child: Row(
                        children: [
                          for (final (i, cup) in cups.indexed) ...[
                            if (i > 0) SizedBox(width: space),
                            SizedBox(
                              width: width(i),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  cup.name,
                                  maxLines: 1,
                                  style: cup.value == selected
                                      ? small.copyWith(
                                          color: t.onTop,
                                          fontWeight: FontWeight.w600,
                                        )
                                      : small,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
            if (!scrolls) {
              return Align(alignment: Alignment.centerLeft, child: row);
            }
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: row,
            );
          },
        ),
      ],
    );
  }

  Widget _cup(
    BuildContext context,
    FtCup cup,
    double width,
    double height,
    FlowTokens t,
  ) {
    void choose() => onSelected!(cup.value);
    return Semantics(
      button: true,
      selected: cup.value == selected,
      label: cup.says ?? '${cup.name} ${cup.text}',
      excludeSemantics: true,
      onTap: onSelected == null ? null : choose,
      child: InkWell(
        key: ValueKey('cup-${cup.value}'),
        overlayColor: FtDrop.overlay(context),
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(20),
        onTap: onSelected == null ? null : choose,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: cup.part.clamp(0, 3)),
          duration: FlowMotion.of(context, FlowMotion.turn),
          curve: FlowMotion.ease,
          builder: (context, part, child) =>
              CustomPaint(painter: _CupPainter(part, t), child: child),
          child: SizedBox(
            width: width,
            height: height,
            child: Align(
              // An almost empty cup has no water to write on.
              alignment: Alignment(0, cup.part < .16 ? .1 : 1),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    cup.text,
                    maxLines: 1,
                    style: FlowText.bodyStrong.copyWith(
                      color: cup.part < .16 ? t.onTop : t.top,
                      fontSize: FlowLayout.isWide(context) ? 17 : 14,
                      fontWeight: FontWeight.w600,
                      height: 1.2,
                      fontFeatures: FlowText.tabular,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CupPainter extends CustomPainter {
  _CupPainter(this.part, this.t);
  final double part;
  final FlowTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    const lip = Radius.circular(4), foot = Radius.circular(20);
    final cup = RRect.fromRectAndCorners(
      Offset.zero & size,
      topLeft: lip,
      topRight: lip,
      bottomLeft: foot,
      bottomRight: foot,
    );
    canvas.drawRRect(cup, Paint()..color = t.onTop.withValues(alpha: .18));
    if (part <= 0) return;
    // A little is still something.
    final water = math.max(2.0, math.min(1.0, part) * size.height);
    canvas
      ..save()
      ..clipRRect(cup)
      ..drawRect(
        Rect.fromLTRB(0, size.height - water, size.width, size.height),
        Paint()..color = t.onTop,
      )
      ..restore();
    if (part > 1) {
      final over = ((part - 1) * size.height).clamp(7.0, 26.0);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(0, -2 - over, size.width, over),
          topLeft: const Radius.circular(6),
          topRight: const Radius.circular(6),
          bottomLeft: const Radius.circular(3),
          bottomRight: const Radius.circular(3),
        ),
        Paint()..color = FlowTokens.overBand,
      );
    }
  }

  @override
  bool shouldRepaint(_CupPainter old) => old.part != part || old.t != t;
}

/// 一排小点；[covered] 那几段在水面下，换成实线才看得见。
class _DuePainter extends CustomPainter {
  _DuePainter(this.color, {this.below, this.covered = const []});
  final Color color;
  final Color? below;
  final List<(double, double)> covered;

  @override
  void paint(Canvas canvas, Size size) {
    final dot = Paint()..color = color;
    for (var x = 0.0; x < size.width; x += 7) {
      if (covered.any((c) => x + 2 > c.$1 && x < c.$1 + c.$2)) continue;
      canvas.drawRect(Rect.fromLTWH(x, 0, 2, size.height), dot);
    }
    for (final (left, width) in covered) {
      canvas.drawRect(
        Rect.fromLTWH(left, 0, width, size.height),
        Paint()..color = below ?? color,
      );
    }
  }

  @override
  bool shouldRepaint(_DuePainter old) =>
      old.color != color || old.below != below || old.covered != covered;
}

/// 上限的尺子：已经用掉的一段是实的，把手停在上限，左右拖着改，松手才算数。
/// 放在正文里。所有数值同一单位，[scale] 是整把尺有多长。
class FtLimit extends StatelessWidget {
  const FtLimit({
    required this.used,
    required this.limit,
    required this.scale,
    required this.label,
    required this.value,
    required this.usedText,
    this.step = 1,
    this.least = 0,
    this.most = double.infinity,
    this.onChanged,
    this.onDone,
    super.key,
  });
  final double used, limit, scale;
  final String label, value, usedText;

  /// 拖一格是多少，最少、最多拖到哪儿。
  final double step, least, most;

  /// 为 null 时只看不能拖。
  final ValueChanged<double>? onChanged;
  final VoidCallback? onDone;

  double get _least => math.max(least, step);
  double get _most => math.max(_least, math.min(scale, most));
  double _snap(double value) =>
      ((value / step).round() * step).clamp(_least, _most);

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    const height = 48.0;
    final mode = context.glass;
    final glass = mode != FtGlassMode.off, liquid = mode == FtGlassMode.liquid;
    final brightness = Theme.of(context).brightness;
    final ground = t.ground;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SlideControl(
          label: label,
          value: value,
          more: onChanged != null && limit < _most ? '多一点' : null,
          less: onChanged != null && limit > _least ? '少一点' : null,
          height: height,
          x: (width) => width * (limit / scale).clamp(0, 1),
          onSlide: onChanged == null
              ? null
              : (dx, width) => onChanged!(_snap(dx / width * scale)),
          onStep: onChanged == null
              ? null
              : (by) => onChanged!(_snap(limit + by * step)),
          onDone: onDone,
          builder: (context, size, x, lift, picture) {
            final up = glass ? lift : 0.0;
            final knob = Rect.fromCenter(
              center: Offset(x, height / 2),
              width: 30 + 18 * up,
              height: 34 + 12 * up,
            );
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: -20,
                  right: -20,
                  top: 0,
                  bottom: 0,
                  child: FtGlassSource(
                    link: picture,
                    child: ColoredBox(
                      color: ground,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: CustomPaint(
                          painter: _LimitPainter(
                            used: (used / scale).clamp(0, 1),
                            over: used > limit,
                            at: x,
                            t: t,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (onChanged != null) ...[
                  Positioned.fromRect(
                    rect: knob,
                    child: CustomPaint(
                      painter: FtDropFace(
                        tokens: t,
                        top: false,
                        glass: glass,
                        lift: liquid ? up : 0,
                        radius: 14,
                        brightness: brightness,
                      ),
                    ),
                  ),
                  if (liquid && up > .02)
                    Positioned.fromRect(
                      rect: knob,
                      child: FtGlass(
                        style: FlowGlass.slide,
                        radius: 14 + 6 * up,
                        lift: up,
                        ground: ground,
                        sources: [picture],
                      ),
                    ),
                ],
              ],
            );
          },
        ),
        Text(
          usedText,
          style: FlowText.caption.copyWith(
            color: t.ink2,
            fontFeatures: FlowText.tabular,
          ),
        ),
        const SizedBox(height: FlowSpace.x2),
      ],
    );
  }
}

class _LimitPainter extends CustomPainter {
  _LimitPainter({
    required this.used,
    required this.over,
    required this.at,
    required this.t,
  });
  final double used, at;
  final bool over;
  final FlowTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    RRect bar(double to) =>
        RRect.fromLTRBR(0, y - 3, to, y + 3, const Radius.circular(3));
    canvas.drawRRect(bar(size.width), Paint()..color = t.surface2);
    if (used > 0) {
      canvas.drawRRect(
        bar(math.max(6, used * size.width)),
        Paint()..color = over ? t.danger : t.accent,
      );
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(at, y),
          width: 3,
          height: size.height - 16,
        ),
        const Radius.circular(2),
      ),
      Paint()..color = t.ink,
    );
  }

  @override
  bool shouldRepaint(_LimitPainter old) =>
      old.used != used || old.over != over || old.at != at || old.t != t;
}
