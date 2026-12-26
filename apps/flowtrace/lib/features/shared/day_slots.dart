import 'dart:math' as math;

import '../../core/money/money.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';

/// 一段日子排成一行格子，每笔账落在自己那一格。日子很长时几天合一格。
///
/// 搜索、导入、导出顶上的柱线都从这里来。
final class DaySlots {
  const DaySlots._(
    this._first,
    this._last,
    this._width,
    this.slots,
    this.ticks,
  );

  /// 还没有账。
  static final none = DaySlots._(
    DateTime.utc(2000),
    DateTime.utc(2000),
    1,
    1,
    const {},
  );

  /// [first]、[last] 写作 `2026-10-01`，两头都含。
  factory DaySlots(String first, String last) {
    final from = businessDate(first), to = businessDate(last);
    final span = to.difference(from).inDays + 1;
    final width = (span / 240).ceil();
    final slots = math.max(2, (span / width).ceil());
    final ticks = <int, String>{0: _name(from, span)};
    final step = span > 1100
        ? 12
        : span > 420
        ? 6
        : span > 200
        ? 3
        : 1;
    var month = DateTime.utc(from.year, from.month + 1);
    while (!month.isAfter(to)) {
      if (step == 1 || (month.month - 1) % step == 0) {
        ticks[month.difference(from).inDays ~/ width] = _name(month, span);
      }
      month = DateTime.utc(month.year, month.month + 1);
    }
    return DaySlots._(from, to, width, slots, ticks);
  }

  static String _name(DateTime month, int span) =>
      span > 420 && month.month == 1 || span > 1100
      ? '${month.year}年'
      : '${month.month}月';

  final DateTime _first, _last;

  /// How many days one slot holds.
  final int _width;
  final int slots;
  final Map<int, String> ticks;

  int of(String day) => (businessDate(day).difference(_first).inDays ~/ _width)
      .clamp(0, slots - 1);

  /// 这一格的头一天和最后一天。
  String from(int slot) => _day(_first.add(Duration(days: slot * _width)));
  String to(int slot) {
    final end = _first.add(Duration(days: (slot + 1) * _width - 1));
    return _day(end.isAfter(_last) ? _last : end);
  }

  static String _day(DateTime date) => date.toIso8601String().substring(0, 10);

  /// 隐藏金额时所有柱子一样高。
  static double sizeOf(double yuan, {required bool flat}) =>
      flat ? .4 : math.max(.06, FlowHeft.of(yuan));
}

/// 换成主单位的数，只用来决定笔画粗细和柱子高矮，不参与计算。
double yuanOf(Money money) =>
    money.minor.toDouble().abs() /
    BigInt.from(10).pow(money.currencyScale).toDouble();
