import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_drop.dart';
import 'ft_glass.dart';
import 'ft_ledger.dart';
import 'slide.dart';
import 'text_width.dart';

/// 节奏图的一行：一类花销都落在哪些日子。
@immutable
final class FtBeatRow {
  const FtBeatRow(this.value, this.name, this.dots);

  /// 为 null 时不能点：很多小类合成的一行。
  final Object? value;
  final String name;

  /// 第几天 → 这天有多重（0–1，来自 [FlowHeft.of]）。
  final Map<int, double> dots;
}

/// 花一次落一个点，点越大花得越多。放在 [FtTopArea] 里。
///
/// 左右拖着看某一天，点左边的名字只看那一类。
class FtBeat extends StatefulWidget {
  const FtBeat({
    required this.rows,
    required this.slots,
    required this.upto,
    required this.label,
    required this.describe,
    this.id,
    this.at,
    this.selected,
    this.ticks = const {},
    this.onAt,
    this.onRow,
    super.key,
  });
  final List<FtBeatRow> rows;

  /// 一共多少天，今天是第几天（从 0 数）；线画到今天。还没开始时 [upto] 是 -1。
  final int slots, upto;

  /// 选中的那天；为 null 时看整段时间，把手停在最后一天。
  final int? at;
  final Object? selected;

  /// 换了就把点重新落一遍。
  final Object? id;
  final Map<int, String> ticks;
  final String label;

  /// 读屏念第几天；null 是整段时间。
  final String Function(int? at) describe;
  final ValueChanged<int>? onAt;
  final ValueChanged<Object>? onRow;

  @override
  State<FtBeat> createState() => _FtBeatState();
}

class _FtBeatState extends State<FtBeat> with SingleTickerProviderStateMixin {
  late final _fall = AnimationController(
    vsync: this,
    duration: FlowMotion.grow,
  );
  bool _started = false;

  void _start() {
    if (MediaQuery.disableAnimationsOf(context)) {
      _fall.value = 1;
    } else {
      _fall.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) _start();
    _started = true;
  }

  @override
  void didUpdateWidget(FtBeat old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _start();
  }

  @override
  void dispose() {
    _fall.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final scale = math.min(1.5, FtBillLine.scaleOf(context));
    final step = (wide ? 24.0 : 22.0) * scale;
    final rows = widget.rows, last = math.max(0, widget.upto);
    final height = math.max(rows.length, 4) * step;
    final style = (wide ? FlowText.bodySmall : FlowText.caption).copyWith(
      color: t.onTop,
      height: 1.2,
    );
    final strong = style.copyWith(fontWeight: FontWeight.w600);
    final names = rows.fold(
      0.0,
      (most, row) =>
          math.max(most, textWidth(context, TextSpan(text: row.name), strong)),
    );
    // Two characters is what most names have.
    final column = names.clamp(26.0 * scale, wide ? 120.0 : 78.0) + 16;
    final int here = math.min(widget.at ?? last, math.max(0, widget.slots - 1));
    final can = widget.onAt != null && widget.upto > 0;
    final liquid = context.glass == FtGlassMode.liquid;
    final glass = context.glass != FtGlassMode.off;
    final brightness = Theme.of(context).brightness;
    final staff = SlideControl(
      label: widget.label,
      value: widget.describe(widget.at),
      more: can && here < last ? widget.describe(here + 1) : null,
      less: can && here > 0 ? widget.describe(here - 1) : null,
      height: height,
      x: (width) => (here + .5) / widget.slots * width,
      onSlide: !can
          ? null
          : (dx, width) => widget.onAt!(
              (dx / width * widget.slots).floor().clamp(0, last).toInt(),
            ),
      onStep: !can
          ? null
          : (by) => widget.onAt!((here + by).clamp(0, last).toInt()),
      builder: (context, size, x, lift, picture) {
        final up = glass ? lift : 0.0;
        final bar = Rect.fromCenter(
          center: Offset(x, height / 2),
          width: 20 + 20 * up,
          height: height + 6 + 10 * up,
        );
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: -20,
              right: -20,
              top: -12,
              bottom: -12,
              child: FtGlassSource(
                link: picture,
                child: ColoredBox(
                  color: t.top,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    child: CustomPaint(
                      painter: _BeatPainter(
                        rows: rows,
                        slots: widget.slots,
                        upto: widget.upto,
                        at: widget.at,
                        selected: widget.selected,
                        step: step,
                        most: wide ? 13 : 10.5,
                        dense: wide ? 22 : 10,
                        fall: _fall,
                        tokens: t,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (can) ...[
              Positioned.fromRect(
                rect: bar,
                child: CustomPaint(
                  painter: FtDropFace(
                    tokens: t,
                    top: true,
                    glass: glass,
                    lift: liquid ? up : 0,
                    brightness: brightness,
                  ),
                  child: Center(
                    child: SizedBox(
                      width: 1.5,
                      child: ColoredBox(
                        color: t.onTop.withValues(alpha: .55 * (1 - up)),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
              ),
              if (liquid && up > .02)
                Positioned.fromRect(
                  rect: bar,
                  child: FtGlass(
                    style: FlowGlass.lens,
                    radius: bar.width / 2,
                    lift: up,
                    ground: t.top,
                    sources: [picture],
                  ),
                ),
            ],
          ],
        );
      },
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        // The names are painted over the picture, whose margin reaches below.
        Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: EdgeInsets.only(left: column),
              child: staff,
            ),
            Positioned(
              left: 0,
              top: 0,
              width: column - 6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final row in rows)
                    _name(
                      row,
                      step,
                      row.value == widget.selected ? strong : style,
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: FlowSpace.x2),
        ExcludeSemantics(
          child: Padding(
            padding: EdgeInsets.only(left: column),
            child: CustomPaint(
              size: Size(
                double.infinity,
                16 * MediaQuery.textScalerOf(context).scale(1),
              ),
              painter: _AxisPainter(
                widget.ticks,
                widget.slots,
                t.onTop2,
                MediaQuery.textScalerOf(context),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _name(FtBeatRow row, double step, TextStyle style) {
    final value = row.value;
    final tap = value == null || widget.onRow == null
        ? null
        : () => widget.onRow!(value);
    final dim = widget.selected != null && value != widget.selected;
    return Semantics(
      button: tap != null,
      selected: value != null && value == widget.selected,
      child: InkWell(
        key: value == null ? null : ValueKey('beat-$value'),
        borderRadius: BorderRadius.circular(FlowRadius.segment),
        onTap: tap,
        child: SizedBox(
          height: step,
          child: Align(
            alignment: Alignment.centerLeft,
            child: AnimatedOpacity(
              opacity: dim ? .5 : 1,
              duration: FlowMotion.of(context, FlowMotion.fast),
              child: Text(
                row.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BeatPainter extends CustomPainter {
  _BeatPainter({
    required this.rows,
    required this.slots,
    required this.upto,
    required this.at,
    required this.selected,
    required this.step,
    required this.most,
    required this.dense,
    required this.fall,
    required this.tokens,
  }) : super(repaint: fall);
  final List<FtBeatRow> rows;
  final int slots, upto;
  final int? at;
  final Object? selected;
  final double step, most, dense;
  final Animation<double> fall;
  final FlowTokens tokens;

  @override
  void paint(Canvas canvas, Size size) {
    final slot = size.width / math.max(1, slots);
    // A year has little room for a day, so its dots are smaller.
    final unit = math.min(1.0, slot / dense + .35) * math.min(1.25, step / 22);
    double x(int i) => (i + .5) * slot;
    final line = Paint()
      ..color = tokens.topLine
      ..strokeWidth = 1;
    final bright = Paint()..color = tokens.onTop;
    final dim = Paint()..color = tokens.onTop.withValues(alpha: .3);
    for (final (i, row) in rows.indexed) {
      final y = (i + .5) * step;
      if (upto >= 0) {
        canvas.drawLine(Offset(0, y), Offset(x(upto), y), line);
      }
      for (final MapEntry(:key, :value) in row.dots.entries) {
        final start = key / math.max(1, slots) * .55;
        final grown = Curves.easeOutBack.transform(
          ((fall.value - start) / .45).clamp(0, 1),
        );
        if (grown <= 0) continue;
        final faded =
            at != null && key != at ||
            selected != null && row.value != selected;
        canvas.drawCircle(
          Offset(x(key), y),
          (1.8 + value * most) * unit * grown,
          faded ? dim : bright,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BeatPainter old) =>
      old.rows != rows ||
      old.at != at ||
      old.upto != upto ||
      old.slots != slots ||
      old.selected != selected ||
      old.step != step ||
      old.tokens != tokens;
}

/// 图下面的日子，写在那一天的正下方；挤不下的不写。
class _AxisPainter extends CustomPainter {
  _AxisPainter(this.ticks, this.slots, this.color, this.scaler);
  final Map<int, String> ticks;
  final int slots;
  final Color color;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    var free = double.negativeInfinity;
    for (final MapEntry(:key, :value) in ticks.entries) {
      final painter = TextPainter(
        text: TextSpan(
          text: value,
          style: FlowText.captionSmall.copyWith(
            fontSize: 12,
            height: 16 / 12,
            color: color,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final middle = (key + .5) / math.max(1, slots) * size.width;
      final x = (middle - painter.width / 2)
          .clamp(0.0, math.max(0.0, size.width - painter.width))
          .toDouble();
      if (x >= free) {
        painter.paint(canvas, Offset(x, 0));
        free = x + painter.width + 8;
      }
      painter.dispose();
    }
  }

  @override
  bool shouldRepaint(_AxisPainter old) =>
      old.ticks != ticks ||
      old.slots != slots ||
      old.color != color ||
      old.scaler != scaler;
}

/// 一样东西都在哪些日子花的：一条细线上的几个点，放在正文的一行里。
class FtDotStrip extends StatelessWidget {
  const FtDotStrip({
    required this.at,
    required this.slots,
    required this.upto,
    super.key,
  });
  final Set<int> at;
  final int slots, upto;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: const Size(double.infinity, 12),
      painter: _StripPainter(this, context.ft),
    ),
  );
}

class _StripPainter extends CustomPainter {
  _StripPainter(this.strip, this.t);
  final FtDotStrip strip;
  final FlowTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final whole = math.max(1, strip.slots), y = size.height / 2;
    double x(int i) => 3 + i / whole * (size.width - 6);
    canvas.drawLine(
      Offset(3, y),
      Offset(x(math.max(0, strip.upto)), y),
      Paint()
        ..color = t.lineStrong
        ..strokeWidth = 1,
    );
    final dot = Paint()..color = t.accent;
    for (final i in strip.at) {
      canvas.drawCircle(Offset(x(i), y), whole > 62 ? 2 : 2.8, dot);
    }
  }

  @override
  bool shouldRepaint(_StripPainter old) => old.strip != strip || old.t != t;
}

/// 七根柱子：一周里哪天花得多。最高的那根实心，其余的浅。
class FtWeekBars extends StatelessWidget {
  const FtWeekBars({required this.days, super.key});

  /// 从左到右：名字、柱子上面写的数、高度（不必归一）。
  final List<({String name, String text, double value})> days;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final most = days.fold(0.0, (m, day) => math.max(m, day.value));
    final scale = FtBillLine.scaleOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: FlowSpace.x3, bottom: 6),
      child: SizedBox(
        height: 72 + 52 * scale,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final (i, day) in days.indexed) ...[
              if (i > 0) const SizedBox(width: FlowSpace.x2),
              Expanded(
                child: () {
                  final top = most > 0 && day.value == most;
                  final style = FlowText.caption.copyWith(
                    color: top ? t.ink : t.ink2,
                    fontWeight: top ? FontWeight.w600 : FontWeight.w400,
                    fontFeatures: FlowText.tabular,
                  );
                  return MergeSemantics(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(day.text, maxLines: 1, style: style),
                        ),
                        const SizedBox(height: 4),
                        AnimatedContainer(
                          duration: FlowMotion.of(context, FlowMotion.turn),
                          curve: FlowMotion.ease,
                          width: 36,
                          height: math.max(
                            2,
                            most <= 0 ? 0 : day.value / most * 72,
                          ),
                          decoration: BoxDecoration(
                            color: t.accent.withValues(alpha: top ? 1 : .38),
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(6),
                              bottom: Radius.circular(2),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(day.name, maxLines: 1, style: style),
                      ],
                    ),
                  );
                }(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
