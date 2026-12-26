import 'package:flutter/material.dart';

import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';

/// 月历里的一天。
typedef DayMark = ({double yuan, bool income, String amount, String says});

/// 月历：花得越多的日子，数字越大越重；有收入的日子带一个小加号。
///
/// 放在顶部的蓝里或白底上都行。按住可以滑着看，松开才选那一天。
class HeftCalendar extends StatelessWidget {
  const HeftCalendar({
    required this.days,
    required this.mark,
    required this.selected,
    required this.onSelected,
    required this.today,
    required this.weekStartsMonday,
    this.keyPrefix = 'calendar',
    super.key,
  });

  /// 这段时间的每一天（yyyy-MM-dd），可以跨两个月。
  final List<String> days;

  /// 金额隐藏时 `yuan` 传 0、`amount` 传空。
  final DayMark Function(String day) mark;
  final String? selected;
  final ValueChanged<String> onSelected;
  final String today;
  final bool weekStartsMonday;
  final String keyPrefix;

  static const _names = ['日', '一', '二', '三', '四', '五', '六'];

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final top = FtTopArea.covers(context);
    final wide = FlowLayout.isWide(context);
    final ink = top ? t.onTop : t.ink, soft = top ? t.onTop2 : t.ink2;
    final weekday = businessDate(days.first).weekday; // 1 = Monday
    final lead = weekStartsMonday ? weekday - 1 : weekday % 7;
    final height = (wide ? 46 : 44) * FtBillLine.scaleOf(context);
    Widget cell(String day) {
      final date = businessDate(day);
      final (:yuan, :income, :amount, :says) = mark(day);
      final heft = FlowHeft.of(yuan);
      final future = day.compareTo(today) > 0;
      final quiet = amount.isEmpty && !income;
      final number = TextSpan(
        text: '${date.day}',
        style: FlowText.day.copyWith(
          fontSize: (wide ? 17 : 15) + heft * (wide ? 17 : 13),
          fontWeight: FlowHeft.amount(yuan),
          color: future
              ? ink.withValues(alpha: .45)
              : quiet && day != selected
              ? soft.withValues(alpha: .85)
              : ink,
        ),
      );
      return Semantics(
        button: true,
        selected: day == selected,
        label: '${date.month}月${date.day}日，$says',
        excludeSemantics: true,
        onTap: () => onSelected(day),
        child: InkWell(
          key: ValueKey('$keyPrefix-$day'),
          overlayColor: FtDrop.overlay(context),
          splashFactory: NoSplash.splashFactory,
          borderRadius: BorderRadius.circular(height / 2),
          onTap: () => onSelected(day),
          child: Center(
            child: FtDropSpot(
              value: day,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: height),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: wide ? 8 : 0),
                  child: Center(
                    widthFactor: 1,
                    child: Text.rich(
                      TextSpan(
                        children: [
                          number,
                          if (income)
                            WidgetSpan(
                              alignment: PlaceholderAlignment.top,
                              child: Text(
                                '+',
                                style: FlowText.caption.copyWith(
                                  color: ink,
                                  height: 1,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          if (wide && amount.isNotEmpty)
                            TextSpan(
                              text: ' $amount',
                              style: FlowText.caption.copyWith(
                                color: soft,
                                fontFeatures: FlowText.tabular,
                              ),
                            ),
                        ],
                      ),
                      maxLines: 1,
                      softWrap: false,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final cells = [for (var i = 0; i < lead; i++) null, ...days];
    final rows = (cells.length / 7).ceil();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(
          child: Row(
            key: Key('$keyPrefix-weekday-labels'),
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Text(
                    _names[(i + (weekStartsMonday ? 1 : 0)) % 7],
                    textAlign: TextAlign.center,
                    style: FlowText.captionSmall.copyWith(
                      color: soft,
                      height: 1.7,
                    ),
                  ),
                ),
            ],
          ),
        ),
        FtDrop(
          selected: selected,
          onSelected: (day) => onSelected(day as String),
          child: Column(
            children: [
              for (var row = 0; row < rows; row++)
                SizedBox(
                  height: height,
                  child: Row(
                    children: [
                      for (var i = row * 7; i < row * 7 + 7; i++)
                        Expanded(
                          child: i < cells.length && cells[i] != null
                              ? cell(cells[i]!)
                              : const SizedBox.shrink(),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 一年十二个月，或者一段跨月的时间：花得多的月份字更大。
class HeftMonths extends StatelessWidget {
  const HeftMonths({
    required this.months,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// (这个月的第一天, 名字, 金额, 多大)；没有记录的 `yuan` 为 0。
  final List<({String start, String name, String amount, double yuan})> months;
  final String? selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final across = wide ? 12 : 4;
    final height = 68 * FtBillLine.scaleOf(context);
    final most = months.fold(0.0, (m, e) => e.yuan > m ? e.yuan : m);
    Widget cell(({String start, String name, String amount, double yuan}) m) {
      final on = m.yuan > 0;
      final share = most <= 0 ? 0.0 : m.yuan / most;
      return Semantics(
        button: on,
        selected: m.start == selected,
        label: '${m.name}月 ${on ? m.amount : '没有记录'}',
        excludeSemantics: true,
        child: InkWell(
          key: ValueKey('month-${m.start}'),
          overlayColor: FtDrop.overlay(context),
          splashFactory: NoSplash.splashFactory,
          onTap: () => onSelected(m.start),
          child: Center(
            child: FtDropSpot(
              value: m.start,
              child: SizedBox(
                width: 64,
                height: height - 6,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        m.name,
                        style: FlowText.day.copyWith(
                          fontSize: on ? 20 + 10 * share : 18,
                          fontWeight: on
                              ? share > .5
                                    ? FontWeight.w700
                                    : FontWeight.w600
                              : FontWeight.w400,
                          color: on ? t.onTop : t.onTop2.withValues(alpha: .6),
                        ),
                      ),
                      if (on)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Text(
                            m.amount,
                            style: FlowText.captionSmall.copyWith(
                              color: t.onTop2,
                              height: 1,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return FtDrop(
      selected: selected,
      onSelected: (start) => onSelected(start as String),
      child: Column(
        children: [
          for (var row = 0; row < (months.length / across).ceil(); row++)
            SizedBox(
              height: height,
              child: Row(
                children: [
                  for (var i = row * across; i < (row + 1) * across; i++)
                    Expanded(
                      child: i < months.length
                          ? cell(months[i])
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
