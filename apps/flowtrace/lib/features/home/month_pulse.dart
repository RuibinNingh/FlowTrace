import '../../data/ledger/ledger_reporting.dart';
import '../../domain/ledger/calendar_rules.dart';

/// 一段时间里花了多少、走到哪儿了：流水页和记一笔顶部那条线的数据。
///
/// 金额全部来自报表（与统计同一口径），这里只按天或按月累加，不另算账。
final class MonthPulse {
  MonthPulse._({
    required this.starts,
    required this.upto,
    required this.spend,
    required this.before,
    required this.limit,
    required this.left,
    required this.running,
  });

  /// 每一格从哪天开始；按天看时一格一天，按年看时一格一个月。
  final List<String> starts;

  /// 已经走到第几格（从 1 数）。
  final int upto;

  /// 第 n 格花了多少，下标 0 不用；长度 [upto] + 1。
  final List<BigInt> spend;

  /// 上一段时间的累计，下标 0 是 0；没有资料时为 null。
  final List<BigInt>? before;

  /// 这段时间的预算和剩余。
  final BigInt? limit, left;

  /// 今天在这段时间里，还没走完。
  final bool running;

  late final List<BigInt> total = _run(spend);
  BigInt get sum => total.last;
  int get slots => starts.length;

  /// 上一段时间走到同一格时花了多少。
  BigInt? get beforeHere => before == null
      ? null
      : before![upto < before!.length ? upto : before!.length - 1];

  static List<BigInt> _run(List<BigInt> values) {
    var sum = BigInt.zero;
    return [for (final value in values) sum += value];
  }

  static List<String> _starts(String start, String end, bool monthly) {
    final result = <String>[];
    var day = businessDate(start);
    while (isoBusinessDate(day).compareTo(end) < 0) {
      result.add(isoBusinessDate(day));
      day = monthly
          ? DateTime.utc(day.year, day.month + 1, 1)
          : DateTime.utc(day.year, day.month, day.day + 1);
    }
    return result;
  }

  /// [day] 落在第几格；不在这段时间里时返回 0。
  int slotOf(String day) => _slot(starts, day);

  static int _slot(List<String> starts, String day) {
    var low = 0, high = starts.length;
    while (low < high) {
      final mid = (low + high) >> 1;
      starts[mid].compareTo(day) <= 0 ? low = mid + 1 : high = mid;
    }
    return low;
  }

  /// [income] 时画收入而不是支出。资料没核对完时返回 null。
  static MonthPulse? of(
    ReportResult report, {
    required ReportQuery query,
    required String today,
    ReportResult? previous,
    ReportQuery? previousQuery,
    Map<String, Object?>? budget,
    bool income = false,
    bool monthly = false,
  }) {
    final calendar = report.available ? report.calendar : null;
    if (calendar == null) return null;
    List<BigInt> fill(Map<String, ReportTotals> days, List<String> starts) {
      final values = List.filled(starts.length + 1, BigInt.zero);
      for (final MapEntry(:key, :value) in days.entries) {
        final slot = _slot(starts, key);
        if (slot > 0) {
          values[slot] += income ? value.income.minor : value.expense.minor;
        }
      }
      return values;
    }

    final starts = _starts(query.startDate, query.endDateExclusive, monthly);
    final all = fill(calendar, starts);
    final running =
        today.compareTo(query.startDate) >= 0 &&
        today.compareTo(query.endDateExclusive) < 0;
    var upto = starts.length;
    if (running) {
      // Bills entered ahead of time are part of the month's total as well.
      upto = _slot(starts, today);
      for (var i = starts.length; i > upto; i--) {
        if (all[i] != BigInt.zero) upto = i;
      }
    } else if (today.compareTo(query.startDate) < 0) {
      upto = 1;
      for (var i = starts.length; i > upto; i--) {
        if (all[i] != BigInt.zero) upto = i;
      }
    }
    List<BigInt>? before;
    final earlier = previous?.available == true ? previous!.calendar : null;
    if (earlier != null && earlier.isNotEmpty && previousQuery != null) {
      final sums = _run(
        fill(
          earlier,
          _starts(
            previousQuery.startDate,
            previousQuery.endDateExclusive,
            monthly,
          ),
        ),
      );
      if (sums.last > BigInt.zero) before = sums;
    }
    return MonthPulse._(
      starts: starts,
      upto: upto,
      spend: all.sublist(0, upto + 1),
      before: before,
      limit: budget == null
          ? null
          : BigInt.parse(budget['limit_minor']! as String),
      left: budget == null
          ? null
          : BigInt.parse(budget['remaining_minor']! as String),
      running: running,
    );
  }

  /// 把正在写的一笔也算进去，金额一按下去线就会动。
  MonthPulse withDraft(String day, BigInt spent, {BigInt? budget}) {
    final slot = slotOf(day);
    final counts = budget ?? spent;
    if (spent == BigInt.zero && counts == BigInt.zero) return this;
    final inside = slot > 0 && day.compareTo(_endOf()) <= 0;
    if (!inside) return this;
    final next = slot > upto ? slot : upto;
    final values = [
      for (var i = 0; i <= next; i++) i <= upto ? spend[i] : BigInt.zero,
    ];
    values[slot] += spent;
    return MonthPulse._(
      starts: starts,
      upto: next,
      spend: values,
      before: before,
      limit: limit,
      left: left == null ? null : left! - counts,
      running: running,
    );
  }

  /// 最后一格的最后一天。
  String _endOf() {
    final last = businessDate(starts.last);
    final monthly =
        starts.length > 1 &&
        businessDate(starts[1]).difference(businessDate(starts[0])).inDays > 1;
    return monthly
        ? isoBusinessDate(DateTime.utc(last.year, last.month + 1, 0))
        : starts.last;
  }

  /// 剩下的日子平均每天还能花多少；没有预算、已经超了或走完了时为 null。
  BigInt? get daily {
    final rest = slots - upto, money = left;
    if (!running || rest < 1 || money == null || money <= BigInt.zero) {
      return null;
    }
    return money ~/ BigInt.from(rest);
  }
}
