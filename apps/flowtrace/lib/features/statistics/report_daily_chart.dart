import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/money/money.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../data/preferences/app_preferences.dart';
import '../../data/preferences/preferences_scope.dart';
import '../../domain/ledger/calendar_rules.dart';
import 'report_widgets.dart';

/// Every period fits the initial viewport. Only drawing ratios use doubles.
class ReportDailyChart extends StatefulWidget {
  const ReportDailyChart({
    required this.report,
    required this.query,
    this.preferences,
    super.key,
  });
  final ReportResult report;
  final ReportQuery query;
  final AppPreferences? preferences;

  @override
  State<ReportDailyChart> createState() => _ReportDailyChartState();
}

class _ReportDailyChartState extends State<ReportDailyChart> {
  bool _line = false;
  bool _showIncome = false, _showExpense = true;
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final preferences = widget.preferences ?? AppPreferencesScope.of(context);
    if (preferences.hideAmounts) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Text('金额已隐藏，数值趋势图暂不展示。'),
      );
    }
    final points = _chartPoints(widget.report, widget.query);
    if (!widget.report.available || points.isEmpty) {
      return const Text('趋势资料待核对。');
    }
    final colors = Theme.of(context).colorScheme;
    final maximum = points.fold(BigInt.zero, (max, point) {
      final income = _showIncome ? point.income.abs() : BigInt.zero;
      final expense = _showExpense ? point.expense.abs() : BigInt.zero;
      final value = income > expense ? income : expense;
      return value > max ? value : max;
    });
    final selected = points.indexWhere((point) => point.start == _selected);
    final lastNonzero = points.lastIndexWhere(
      (point) =>
          (_showIncome && point.income != BigInt.zero) ||
          (_showExpense && point.expense != BigInt.zero),
    );
    final index = selected >= 0 ? selected : math.max(0, lastNonzero);
    final active = points[index];
    final hasNegative = points.any(
      (point) =>
          (_showIncome && point.income.isNegative) ||
          (_showExpense && point.expense.isNegative),
    );
    String amount(BigInt value) => preferences.formatMoney(
      Money(widget.query.reportCurrency, widget.query.reportScale, value),
    );
    void select(int next) => setState(() => _selected = points[next].start);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _seriesFilter(context, '收入', preferences.incomeColor, _showIncome, (
              selected,
            ) {
              if (selected || _showExpense) {
                setState(() => _showIncome = selected);
              }
            }),
            _seriesFilter(
              context,
              '支出',
              preferences.expenseColor,
              _showExpense,
              (selected) {
                if (selected || _showIncome) {
                  setState(() => _showExpense = selected);
                }
              },
            ),
            Text(
              widget.query.reportCurrency,
              style: Theme.of(context).textTheme.labelMedium,
            ),
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                padding: WidgetStatePropertyAll(
                  EdgeInsets.symmetric(horizontal: 8),
                ),
              ),
              segments: const [
                ButtonSegment(value: false, label: Text('柱状图')),
                ButtonSegment(value: true, label: Text('折线图')),
              ],
              selected: {_line},
              onSelectionChanged: (values) =>
                  setState(() => _line = values.single),
            ),
          ],
        ),
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, constraints) {
            final height = constraints.maxWidth < 400 ? 144.0 : 168.0;
            final plotWidth = math.max(1.0, constraints.maxWidth - 48);
            final step = plotWidth / points.length;
            final textStyle = Theme.of(
              context,
            ).textTheme.labelSmall?.copyWith(color: colors.onSurfaceVariant);
            final labelWidth = math.min(64.0, plotWidth);
            final stride = math.max(1, (labelWidth / step).ceil());
            final ticks = <int>[0];
            for (var i = stride; i < points.length - stride / 2; i += stride) {
              ticks.add(i);
            }
            if (points.length > 1) {
              if (ticks.length > 1 &&
                  (points.length - 1 - ticks.last) * step < labelWidth) {
                ticks.removeLast();
              }
              ticks.add(points.length - 1);
            }
            final zero = hasNegative ? height / 2 : height;
            final scaleHeight = hasNegative ? height / 2 : height;
            double y(BigInt value) =>
                zero -
                (value == BigInt.zero
                        ? 0
                        : math.max(.0001, reportRatio(value.abs(), maximum))) *
                    scaleHeight *
                    (value.isNegative ? -1 : 1);

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 48,
                  height: height,
                  child: Stack(
                    children: [
                      for (final fraction in [0, 1, 2])
                        Positioned(
                          top: fraction == 2
                              ? height - 16
                              : (height - 16) * fraction / 2,
                          left: 0,
                          right: 6,
                          child: Text(
                            _axisAmount(
                              hasNegative
                                  ? maximum * BigInt.from(1 - fraction)
                                  : maximum *
                                        BigInt.from(2 - fraction) ~/
                                        BigInt.two,
                              widget.query.reportScale,
                            ),
                            maxLines: 1,
                            textAlign: TextAlign.right,
                            style: textStyle,
                          ),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      CallbackShortcuts(
                        bindings: {
                          const SingleActivator(
                            LogicalKeyboardKey.arrowLeft,
                          ): () =>
                              select(math.max(0, index - 1)),
                          const SingleActivator(
                            LogicalKeyboardKey.arrowRight,
                          ): () =>
                              select(math.min(points.length - 1, index + 1)),
                        },
                        child: Focus(
                          child: SizedBox(
                            key: const Key('report-chart-plot'),
                            height: height,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: CustomPaint(
                                    painter: _TrendPainter(
                                      values: [
                                        for (final point in points)
                                          (y(point.income), y(point.expense)),
                                      ],
                                      incomeColor: preferences.incomeColor,
                                      expenseColor: preferences.expenseColor,
                                      gridColor: colors.outlineVariant
                                          .withValues(alpha: .55),
                                      line: _line,
                                      showIncome: _showIncome,
                                      showExpense: _showExpense,
                                      zero: zero,
                                      selected: index,
                                    ),
                                  ),
                                ),
                                Row(
                                  children: [
                                    for (var i = 0; i < points.length; i++)
                                      Expanded(
                                        child: Tooltip(
                                          message:
                                              '${points[i].label}\n收入 ${amount(points[i].income)}\n支出 ${amount(points[i].expense)}',
                                          child: Semantics(
                                            label:
                                                '${points[i].label}，收入 ${amount(points[i].income)}，支出 ${amount(points[i].expense)}',
                                            button: true,
                                            selected: i == index,
                                            child: InkWell(
                                              key: ValueKey(
                                                'report-point-${points[i].start}',
                                              ),
                                              onTap: () => select(i),
                                              onHover: (hovering) {
                                                if (hovering) select(i);
                                              },
                                              child: SizedBox(height: height),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 30,
                        child: Stack(
                          children: [
                            for (final i in ticks)
                              Positioned(
                                left: ((i + .5) * step - labelWidth / 2).clamp(
                                  0.0,
                                  math.max(0.0, plotWidth - labelWidth),
                                ),
                                width: labelWidth,
                                child: Text(
                                  points[i].tick,
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  style: textStyle,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Container(
          key: const Key('report-chart-selection'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(active.label, style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 6),
              Wrap(
                spacing: 20,
                runSpacing: 4,
                children: [
                  Text(
                    '收入 ${amount(active.income)}',
                    style: TextStyle(color: preferences.incomeColor),
                  ),
                  Text(
                    '支出 ${amount(active.expense)}',
                    style: TextStyle(color: preferences.expenseColor),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(
          maximum == BigInt.zero
              ? (points.every(
                      (point) =>
                          point.income == BigInt.zero &&
                          point.expense == BigInt.zero,
                    )
                    ? '本期暂无可统计的收支。'
                    : '当前选择的收支类型暂无数据。')
              : '${points.first.unit == '日' ? '点选日期' : '按${points.first.unit}汇总，点选期间'}查看金额 · 已展示完整期间',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
      ],
    );
  }
}

Widget _seriesFilter(
  BuildContext context,
  String label,
  Color color,
  bool selected,
  ValueChanged<bool> onSelected,
) => FilterChip(
  padding: const EdgeInsets.symmetric(horizontal: 4),
  labelPadding: const EdgeInsets.symmetric(horizontal: 2),
  selected: selected,
  showCheckmark: false,
  onSelected: onSelected,
  avatar: Container(
    width: 8,
    height: 8,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  ),
  label: Text(label, style: Theme.of(context).textTheme.labelMedium),
);

String _axisAmount(BigInt value, int scale) {
  final base = BigInt.from(10).pow(scale);
  final units = value.abs() ~/ base;
  final divisor = units >= BigInt.from(100000000)
      ? 100000000
      : units >= BigInt.from(10000)
      ? 10000
      : 1;
  final suffix = divisor == 100000000
      ? '亿'
      : divisor == 10000
      ? '万'
      : '';
  if (divisor == 1) return '${value.isNegative ? '-' : ''}$units';
  final tenths = roundHalfUp(
    value.abs() * BigInt.from(10),
    base * BigInt.from(divisor),
  );
  return '${value.isNegative ? '-' : ''}${tenths ~/ BigInt.from(10)}.${tenths % BigInt.from(10)}$suffix';
}

class _ChartPoint {
  _ChartPoint(this.start, this.end, this.unit, this.tick);
  final String start, end, unit, tick;
  BigInt income = BigInt.zero, expense = BigInt.zero;
  String get label => unit == '日'
      ? start
      : '$start 至 ${isoBusinessDate(businessDate(end).subtract(const Duration(days: 1)))}';
}

List<_ChartPoint> _chartPoints(ReportResult report, ReportQuery query) {
  final start = businessDate(query.startDate),
      end = businessDate(query.endDateExclusive);
  final daily = end.difference(start).inDays <= 62;
  final monthCount =
      (end.year - start.year) * 12 +
      end.month -
      start.month +
      (end.day > 1 ? 1 : 0);
  final monthly = !daily && monthCount <= 36;
  final yearStep = math.max(1, ((end.year - start.year + 1) / 24).ceil());
  final points = <_ChartPoint>[];
  for (var date = start; date.isBefore(end);) {
    var next = daily
        ? date.add(const Duration(days: 1))
        : monthly
        ? DateTime.utc(date.year, date.month + 1)
        : DateTime.utc(date.year + yearStep, 1, 1);
    if (next.isAfter(end)) next = end;
    final tick = daily
        ? '${date.month}/${date.day}'
        : monthly
        ? (start.year == end.subtract(const Duration(days: 1)).year
              ? '${date.month}月'
              : '${date.year.toString().substring(2)}/${date.month}')
        : '${date.year}';
    points.add(
      _ChartPoint(
        isoBusinessDate(date),
        isoBusinessDate(next),
        daily
            ? '日'
            : monthly
            ? '月'
            : '年',
        tick,
      ),
    );
    date = next;
  }
  for (final entry in (report.calendar ?? {}).entries) {
    final index = points.indexWhere(
      (point) =>
          entry.key.compareTo(point.start) >= 0 &&
          entry.key.compareTo(point.end) < 0,
    );
    if (index >= 0) {
      points[index].income += entry.value.income.minor;
      points[index].expense += entry.value.expense.minor;
    }
  }
  return points;
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.values,
    required this.incomeColor,
    required this.expenseColor,
    required this.gridColor,
    required this.line,
    required this.showIncome,
    required this.showExpense,
    required this.zero,
    required this.selected,
  });
  final List<(double, double)> values;
  final Color incomeColor, expenseColor, gridColor;
  final bool line, showIncome, showExpense;
  final double zero;
  final int selected;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final step = size.width / values.length;
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final y in [0.0, size.height / 2, size.height]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(selected * step, 0, step, size.height),
        const Radius.circular(4),
      ),
      Paint()..color = gridColor.withValues(alpha: .15),
    );
    final width = (step * .3).clamp(1.0, 16.0);
    for (final income in [true, false]) {
      if (income ? !showIncome : !showExpense) continue;
      final color = income ? incomeColor : expenseColor;
      final path = Path();
      for (var i = 0; i < values.length; i++) {
        var y = income ? values[i].$1 : values[i].$2;
        final x = (i + .5) * step;
        if (line) {
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
          if (y != zero) {
            canvas.drawCircle(Offset(x, y), 2.5, Paint()..color = color);
          }
        } else if (y != zero) {
          // Keep small nonzero amounts visible alongside a much larger amount.
          if ((y - zero).abs() < 2) y = zero + (y < zero ? -2 : 2);
          final left = x + (income ? -width - .5 : .5);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTRB(
                left,
                math.min(y, zero),
                left + width,
                math.max(y, zero),
              ),
              const Radius.circular(3),
            ),
            Paint()..color = color,
          );
        }
      }
      if (line) {
        canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..strokeWidth = 2
            ..style = PaintingStyle.stroke,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TrendPainter oldDelegate) => true;
}
