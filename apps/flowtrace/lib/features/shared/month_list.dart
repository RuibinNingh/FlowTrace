import 'package:flutter/material.dart';

import '../../ui/ui.dart';
import 'bill_line.dart';

/// 按月列账：手机上一个月接一个月，宽屏上三个月并排。放进 `FtTopPage.slivers`。
///
/// [dates] 从新到旧，没有日期的写 `9999-12-31`；[line] 画第几笔。只有滚到的
/// 那几天才会画出来，几千笔也不卡。
List<Widget> monthSlivers(
  BuildContext context, {
  required List<String> dates,
  required Widget Function(int index, bool dense) line,
  required String today,
  String Function(int from, int to)? note,
  String undated = '未定日期',
}) {
  final wide = FlowLayout.isWide(context);
  // Runs of the same month; the bills are already in order.
  final months = <(String, int, int)>[];
  for (final (index, date) in dates.indexed) {
    final month = date == '9999-12-31' ? '' : date.substring(0, 7);
    if (months.isEmpty || months.last.$1 != month) {
      months.add((month, index, index + 1));
    } else {
      months.last = (month, months.last.$2, index + 1);
    }
  }
  String title(String month) => month.isEmpty
      ? undated
      : '${month.substring(0, 4) == today.substring(0, 4) ? '' : '${month.substring(0, 4)}年'}${int.parse(month.substring(5))}月';
  String said(int from, int to) => note?.call(from, to) ?? '${to - from} 笔';
  List<(String, int, int)> days(int from, int to) {
    final list = <(String, int, int)>[];
    for (var i = from; i < to; i++) {
      final day = dates[i];
      if (list.isEmpty || list.last.$1 != day) {
        list.add((day, i, i + 1));
      } else {
        list.last = (day, list.last.$2, i + 1);
      }
    }
    return list;
  }

  Widget block((String, int, int) day, bool last) => BillDays.block(
    day.$1,
    [for (var i = day.$2; i < day.$3; i++) line(i, wide)],
    today: today,
    dense: wide,
    divider: !last,
  );
  if (wide && months.every((month) => month.$3 - month.$2 <= 250)) {
    return [
      SliverList.builder(
        itemCount: (months.length / 3).ceil(),
        itemBuilder: (context, row) => FtSplit(
          columns: [
            for (var i = row * 3; i < row * 3 + 3; i++)
              [
                if (i < months.length)
                  FtBlock(
                    title(months[i].$1),
                    note: said(months[i].$2, months[i].$3),
                    children: [
                      for (final day in days(months[i].$2, months[i].$3))
                        block(day, day.$3 == months[i].$3),
                    ],
                  ),
              ],
          ],
        ),
      ),
    ];
  }
  return [
    for (final (month, from, to) in months) ...[
      SliverToBoxAdapter(
        child: FtSectionHeader(title(month), caption: said(from, to)),
      ),
      Builder(
        builder: (context) {
          final list = days(from, to);
          return SliverPadding(
            padding: ftPagePadding(context),
            sliver: SliverList.builder(
              itemCount: list.length,
              itemBuilder: (context, i) =>
                  FlowSide(0, child: block(list[i], i == list.length - 1)),
            ),
          );
        },
      ),
    ],
  ];
}
