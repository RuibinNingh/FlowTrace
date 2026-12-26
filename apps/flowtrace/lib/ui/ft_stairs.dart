import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_drop.dart';
import 'ft_ledger.dart';
import 'text_width.dart';

/// 楼梯的一级：[gap] 为正往上走，为负往下走。
@immutable
final class FtStair {
  const FtStair(
    this.value,
    this.name,
    this.gap, {
    required this.text,
    this.says,
  });

  /// 为 null 时不能点：很多小的合成的一级。
  final Object? value;
  final String name;
  final double gap;

  /// 写在这一级上的数，例如“+320”。
  final String text;
  final String? says;
}

/// 从一个总数出发，一级一级走到另一个：哪一级高，就是哪一类造成的。
/// 放在 [FtTopArea] 里。
class FtStairs extends StatelessWidget {
  const FtStairs({
    required this.from,
    required this.steps,
    required this.fromText,
    required this.toText,
    required this.fromName,
    required this.toName,
    this.id,
    this.selected,
    this.onSelected,
    super.key,
  });

  /// 出发时的数；走完 [steps] 就是现在的数。
  final double from;
  final List<FtStair> steps;
  final String fromText, toText, fromName, toName;

  /// 换了就重新走一遍。
  final Object? id;
  final Object? selected;
  final ValueChanged<Object?>? onSelected;

  /// 一屏最多走几级，再多就看不清了；多出来的由页面合成一级。
  static int most(BuildContext context) => FlowLayout.isWide(context) ? 14 : 9;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final scale = math.min(1.3, FtBillLine.scaleOf(context));
    final small = (wide ? FlowText.caption : FlowText.captionSmall).copyWith(
      color: t.onTop,
      fontSize: wide ? 13 : 12,
      height: 16 / 13,
    );
    final figure = FlowText.bodySmall.copyWith(
      color: t.onTop,
      fontWeight: FontWeight.w600,
      height: 18 / 14,
      fontFeatures: FlowText.tabular,
    );
    void choose(Object value) =>
        onSelected?.call(value == selected ? null : value);
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Builder(
        builder: (context) => LayoutBuilder(
          builder: (context, box) {
            double wideOf(String text, TextStyle style) =>
                textWidth(context, TextSpan(text: text), style);
            final width = box.maxWidth;
            final least = [
              wide ? 130.0 : 52.0,
              wideOf(fromText, figure) + 8,
              wideOf(toText, figure) + 8,
            ].reduce(math.max);
            final step = math.min(
              (width - least * 2) / math.max(1, steps.length),
              wide ? 150.0 : 92.0,
            );
            final end = (width - step * steps.length) / 2;
            // Names of more than two characters go on two lines.
            final lines = steps.any((s) => wideOf(s.name, small) > step + 6)
                ? 2
                : 1;
            final foot = (30 + 16.0 * lines) * scale, top = 26 * scale;
            final height =
                (wide ? 196.0 : 176.0) * scale + (lines - 1) * 16 * scale;
            final levels = <double>[from];
            for (final s in steps) {
              levels.add(levels.last + s.gap);
            }
            final low = levels.reduce(math.min), high = levels.reduce(math.max);
            double y(double v) =>
                top +
                (high - low < 1e-9 ? .5 : 1 - (v - low) / (high - low)) *
                    (height - top - foot);
            final up = steps.isEmpty || steps.last.gap > 0;
            return SizedBox(
              height: height,
              child: FtDrop(
                selected: selected,
                onSelected: onSelected == null ? null : choose,
                radius: 14,
                picture: true,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned.fill(
                      child: ExcludeSemantics(
                        child: _Walk(
                          id: id,
                          levels: [for (final v in levels) y(v)],
                          end: end,
                          step: step,
                          chosen: selected == null
                              ? null
                              : steps.indexWhere((s) => s.value == selected),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: y(levels.first) - 24 * scale,
                      child: Text(fromText, style: figure),
                    ),
                    Positioned(
                      right: 0,
                      top:
                          y(levels.last) +
                          (up || steps.isEmpty ? -24 * scale : 6),
                      child: Text(toText, style: figure),
                    ),
                    for (final (left, name) in [
                      (true, fromName),
                      (false, toName),
                    ])
                      Positioned(
                        left: left ? 0 : null,
                        right: left ? null : 0,
                        bottom: FlowSpace.x2,
                        child: Text(
                          name,
                          style: small.copyWith(color: t.onTop2),
                        ),
                      ),
                    for (final (i, s) in steps.indexed)
                      Positioned(
                        left: end + i * step,
                        width: step,
                        top: 0,
                        bottom: 0,
                        child: _step(
                          context,
                          s,
                          step,
                          s.gap > 0
                              ? y(levels[i + 1]) - 24 * scale
                              : y(levels[i + 1]) + 6,
                          small,
                          lines,
                          choose,
                          wideOf(s.text, small) <= step + 14,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _step(
    BuildContext context,
    FtStair s,
    double width,
    double top,
    TextStyle style,
    int lines,
    ValueChanged<Object> choose,
    bool fits,
  ) {
    final value = s.value;
    final on = value != null && value == selected;
    final look = style.copyWith(
      fontWeight: on ? FontWeight.w600 : FontWeight.w400,
    );
    final body = AnimatedOpacity(
      opacity: selected == null || on ? 1 : .62,
      duration: FlowMotion.of(context, FlowMotion.fast),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (fits || on)
            Positioned(
              left: -20,
              right: -20,
              top: top,
              child: Text(
                s.text,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                textAlign: TextAlign.center,
                style: look.copyWith(
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                  fontFeatures: FlowText.tabular,
                ),
              ),
            ),
          Positioned(
            left: -3,
            right: -3,
            bottom: FlowSpace.x2,
            child: Text(
              s.name,
              maxLines: lines,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: look,
            ),
          ),
        ],
      ),
    );
    if (value == null) return Semantics(label: s.says, child: body);
    return FtDropSpot(
      value: value,
      child: Semantics(
        button: true,
        selected: on,
        label: s.says ?? '${s.name} ${s.text}',
        excludeSemantics: true,
        onTap: onSelected == null ? null : () => choose(value),
        child: InkWell(
          key: ValueKey('stair-$value'),
          overlayColor: FtDrop.overlay(context),
          splashFactory: NoSplash.splashFactory,
          borderRadius: BorderRadius.circular(14),
          onTap: onSelected == null ? null : () => choose(value),
          child: body,
        ),
      ),
    );
  }
}

/// The line itself. It is walked once from left to right.
class _Walk extends StatelessWidget {
  const _Walk({
    required this.id,
    required this.levels,
    required this.end,
    required this.step,
    required this.chosen,
  });
  final Object? id;

  /// Heights on the screen: where it starts and after every step.
  final List<double> levels;
  final double end, step;
  final int? chosen;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    key: ValueKey(id),
    tween: Tween(begin: 0, end: 1),
    duration: FlowMotion.of(context, FlowMotion.grow),
    curve: Curves.easeInOutCubic,
    builder: (context, walked, _) => RepaintBoundary(
      child: CustomPaint(painter: _WalkPainter(this, walked, context.ft)),
    ),
  );
}

class _WalkPainter extends CustomPainter {
  _WalkPainter(this.walk, this.walked, this.t);
  final _Walk walk;
  final double walked;
  final FlowTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final levels = walk.levels;
    double left(int i) => walk.end + i * walk.step;
    Paint pen(Color color, double width) => Paint()
      ..color = color
      ..strokeWidth = width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // Where it started, to see every step against.
    final start = pen(t.topFaint, 1.5);
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(
        Offset(x, levels.first),
        Offset(x + 1, levels.first),
        start,
      );
    }
    final path = Path()
      ..moveTo(0, levels.first)
      ..lineTo(walk.end, levels.first);
    for (var i = 1; i < levels.length; i++) {
      path
        ..lineTo(left(i - 1), levels[i])
        ..lineTo(left(i), levels[i]);
    }
    path.lineTo(size.width, levels.last);
    final chosen = walk.chosen;
    final lit = chosen != null && chosen >= 0;
    final line = pen(t.onTop.withValues(alpha: lit ? .42 : 1), 3.5);
    if (walked >= 1) {
      canvas.drawPath(path, line);
    } else {
      for (final metric in path.computeMetrics()) {
        canvas.drawPath(metric.extractPath(0, metric.length * walked), line);
      }
    }
    if (lit) {
      canvas.drawPath(
        Path()
          ..moveTo(left(chosen), levels[chosen])
          ..lineTo(left(chosen), levels[chosen + 1])
          ..lineTo(left(chosen + 1), levels[chosen + 1]),
        pen(t.onTop, 7),
      );
    }
  }

  @override
  bool shouldRepaint(_WalkPainter old) =>
      old.walk != walk || old.walked != walked || old.t != t;
}

/// 几个月并排：一行一类，一列一个月，花得多的数字更大更重。放在正文里。
class FtMonthTable extends StatelessWidget {
  const FtMonthTable({
    required this.months,
    required this.rows,
    required this.total,
    this.selected,
    this.onMonth,
    this.onRow,
    super.key,
  });
  final List<({Object value, String name, bool here})> months;
  final List<({Object value, String name, List<FtTableCell> cells})> rows;

  /// 最后一行“一共”。
  final List<FtTableCell> total;
  final Object? selected;
  final ValueChanged<Object>? onMonth, onRow;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final scale = FtBillLine.scaleOf(context);
    Widget cell(FtTableCell cell) => Expanded(
      child: Padding(
        padding: const EdgeInsets.only(left: 6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            cell.text,
            maxLines: 1,
            style: FlowText.figureRow.copyWith(
              color: t.ink,
              fontSize: 13 + FlowHeft.of(cell.yuan) * 6,
              fontWeight: FlowHeft.amount(cell.yuan),
            ),
          ),
        ),
      ),
    );
    Widget row(String name, List<FtTableCell> cells, {bool on = false}) =>
        SizedBox(
          height: 36 * scale,
          child: Row(
            children: [
              SizedBox(
                width: 64 * scale,
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FlowText.body.copyWith(
                    color: t.ink,
                    fontWeight: on ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
              for (final value in cells) cell(value),
            ],
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(left: 64 * scale, top: 4),
          child: Row(
            children: [
              for (final month in months)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: month.here,
                    child: InkWell(
                      key: ValueKey('table-${month.value}'),
                      borderRadius: BorderRadius.circular(FlowRadius.segment),
                      onTap: onMonth == null
                          ? null
                          : () => onMonth!(month.value),
                      child: SizedBox(
                        height: 34 * scale,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            month.name,
                            maxLines: 1,
                            style: FlowText.caption.copyWith(
                              color: month.here ? t.ink : t.ink2,
                              fontWeight: month.here
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        for (final line in rows)
          Semantics(
            button: onRow != null,
            selected: line.value == selected,
            child: InkWell(
              key: ValueKey('table-${line.value}'),
              borderRadius: BorderRadius.circular(FlowRadius.segment),
              onTap: onRow == null ? null : () => onRow!(line.value),
              child: AnimatedOpacity(
                opacity: selected == null || line.value == selected ? 1 : .4,
                duration: FlowMotion.of(context, FlowMotion.fast),
                child: row(line.name, line.cells, on: line.value == selected),
              ),
            ),
          ),
        const SizedBox(height: FlowSpace.x1),
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.line)),
          ),
          child: Padding(
            padding: const EdgeInsets.only(top: FlowSpace.x1),
            child: row('一共', total),
          ),
        ),
      ],
    );
  }
}

/// [FtMonthTable] 的一格；隐藏金额时 [yuan] 传 0。
typedef FtTableCell = ({String text, double yuan});
