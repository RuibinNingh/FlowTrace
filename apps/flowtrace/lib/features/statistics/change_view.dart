import 'package:flutter/material.dart';

import '../../data/ledger/ledger_reporting.dart';
import '../../ui/ui.dart';
import '../shared/category_sums.dart';
import 'spending.dart';
import 'stats_scope.dart';

/// 一个月和它的报表。
typedef StatsMonth = ({
  String start,
  String end,
  String name,
  ReportResult report,
});

/// 两段可以直接比的时间。这个月没过完时，上个月也只算到同一天。
final class StatsChange {
  const StatsChange({
    required this.now,
    required this.was,
    required this.than,
    required this.months,
    this.reason,
  });
  final List<Spend> now, was;

  /// 和什么比：“11月同期”。
  final String than;

  /// 比不了的原因；为 null 时可以比。
  final String? reason;

  /// 新的在前。
  final List<StatsMonth> months;
}

/// 「变化」：从上个月的总数出发，一级一级走到这个月，
/// 哪一级高，就是哪一类多花了。
Widget buildChange(
  BuildContext context,
  StatsScope s,
  StatsChange change,
  ValueChanged<String> openMonth,
) {
  final here = s.monthStart == 1 ? '${s.start.month}月' : '这个月';
  if (s.hidden) {
    return s.frame(
      figure: FtTopFigure(
        valueKey: const Key('stats-change'),
        lead: '花了',
        value: s.money(BigInt.zero),
        text: '金额已隐藏',
      ),
      children: const [
        FtEmpty(title: '变化已隐藏', message: '关闭“隐藏金额”后，可以看到哪一类多了、哪一类少了。'),
      ],
    );
  }
  final than = change.than;
  final gaps = gapsOf(change.was, change.now);
  final moved = [
    for (final gap in gaps)
      if (gap.by != BigInt.zero) gap,
  ];
  final ups = [
    for (final gap in moved)
      if (gap.by > BigInt.zero) gap,
  ];
  final downs = [
    for (final gap in moved.reversed)
      if (gap.by < BigInt.zero) gap,
  ];
  final was = sumOf(change.was), now = sumOf(change.now), by = now - was;
  final picked = s.picks.category;
  final can = change.reason == null;
  final Gap? one = picked == null || !can
      ? null
      : gaps.where((gap) => gap.id == picked).firstOrNull ??
            (s.view.find('category', picked) == null
                ? null
                : (
                    id: picked,
                    was: BigInt.zero,
                    now: BigInt.zero,
                    by: BigInt.zero,
                  ));
  String signed(BigInt gap) =>
      '${gap > BigInt.zero
          ? '+'
          : gap.isNegative
          ? '−'
          : ''}${s.short(gap.abs())}';

  final String lead, value, text;
  if (!can) {
    lead = '$here花了';
    value = s.money(now);
    text = change.reason!;
  } else if (one != null) {
    final way = one.by > BigInt.zero
        ? '多花'
        : one.by.isNegative
        ? '少花'
        : '没变';
    lead = '${s.name(one.id)}$way';
    value = s.money(one.by == BigInt.zero ? one.now : one.by.abs());
    text = one.by == BigInt.zero
        ? '和$than一样'
        : '$than ${s.money(one.was)}，现在 ${s.money(one.now)}';
  } else {
    final most = (by.isNegative ? downs : ups)
        .take(2)
        .map((gap) => s.name(gap.id))
        .join('和');
    lead = by > BigInt.zero
        ? '多花'
        : by.isNegative
        ? '少花'
        : '没变';
    value = s.money(by == BigInt.zero ? now : by.abs());
    text = by == BigInt.zero
        ? '和$than一样'
        : '$than花了 ${s.money(was)}，主要${by.isNegative ? '少' : '多'}在$most';
  }

  Widget side(String title, List<Gap> list) => FtBlock(
    title,
    note: signed(list.fold(BigInt.zero, (sum, gap) => sum + gap.by)),
    children: [
      for (final gap in list)
        Builder(
          builder: (context) => FtLine(
            key: ValueKey('gap-${gap.id}'),
            title: s.name(gap.id),
            note: causesOf(gap, change.was, change.now).join('、'),
            amount: signed(gap.by),
            yuan: s.yuan(gap.by.abs()),
            onTap: () {
              s.pick(gap.id);
              FtTopPage.toTop(context);
            },
          ),
        ),
    ],
  );
  final same = [
    for (final gap in gaps)
      if (gap.by == BigInt.zero) s.name(gap.id),
  ];
  return s.frame(
    figure: FtTopFigure(
      valueKey: const Key('stats-change'),
      lead: lead,
      value: value,
      text: text,
      turn: (s.query.startDate, one?.id),
    ),
    picture: !can
        ? null
        : FtStairs(
            key: const Key('stats-stairs'),
            id: s.query.startDate,
            from: s.size(was),
            fromText: s.short(was),
            toText: s.short(now),
            fromName: than,
            toName: here,
            selected: moved.any((gap) => gap.id == one?.id) ? one!.id : null,
            onSelected: (id) => s.pick(id as String?),
            steps: _steps(context, s, moved, one?.id, signed),
          ),
    children: [
      FtSplit(
        columns: [
          [
            if (!can)
              const FtBlock(
                '多了还是少了',
                children: [StatsNone('有了前一个月的账，这里就会说哪一类多了、哪一类少了。')],
              )
            else ...[
              if (ups.isNotEmpty) side('多在哪儿', ups),
              if (downs.isNotEmpty) side('少在哪儿', downs),
              if (moved.isEmpty)
                FtBlock('多了还是少了', children: [StatsNone('每一类都和$than一样')])
              else if (same.isNotEmpty)
                FtPad(child: StatsNone('${same.join('、')}和$than一样')),
            ],
          ],
          [_together(context, s, change.months, openMonth)],
        ],
      ),
    ],
  );
}

/// 太多级时把差得最少的合成一级，仍旧按多到少排；点中的那一类 [picked]
/// 总有自己的一级。
List<FtStair> _steps(
  BuildContext context,
  StatsScope s,
  List<Gap> moved,
  String? picked,
  String Function(BigInt gap) signed,
) {
  final most = FtStairs.most(context);
  final byWeight = [...moved]
    ..sort(
      (a, b) => a.id == picked
          ? -1
          : b.id == picked
          ? 1
          : b.by.abs().compareTo(a.by.abs()),
    );
  final small = byWeight.length > most
      ? {for (final gap in byWeight.skip(most - 1)) gap.id}
      : const <String>{};
  final rest = moved
      .where((gap) => small.contains(gap.id))
      .fold(BigInt.zero, (sum, gap) => sum + gap.by);
  final steps = <(BigInt, FtStair)>[
    for (final gap in moved)
      if (!small.contains(gap.id))
        (
          gap.by,
          FtStair(
            gap.id,
            s.name(gap.id),
            s.size(gap.by),
            text: signed(gap.by),
            says:
                '${s.name(gap.id)}${gap.by.isNegative ? '少花' : '多花'} '
                '${s.money(gap.by.abs())}',
          ),
        ),
    if (rest != BigInt.zero)
      (
        rest,
        FtStair(
          null,
          '别的',
          s.size(rest),
          text: signed(rest),
          says: '另外 ${small.length} 类 ${signed(rest)}',
        ),
      ),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  return [for (final (_, step) in steps) step];
}

Widget _together(
  BuildContext context,
  StatsScope s,
  List<StatsMonth> months,
  ValueChanged<String> openMonth,
) {
  final shown = months
      .take(FlowLayout.isWide(context) ? 6 : 3)
      .toList()
      .reversed
      .toList();
  final sums = [
    for (final month in shown)
      {for (final (id, sum) in s.view.rootExpenses(month.report)) id: sum},
  ];
  final totals = <String, BigInt>{};
  for (final month in sums) {
    for (final MapEntry(:key, :value) in month.entries) {
      totals[key] = (totals[key] ?? BigInt.zero) + value;
    }
  }
  final ids = totals.keys.toList()
    ..sort((a, b) {
      final order = totals[b]!.compareTo(totals[a]!);
      return order != 0 ? order : a.compareTo(b);
    });
  FtTableCell cell(int month, BigInt? sum) => (
    text: !shown[month].report.available
        ? '—'
        : sum == null
        ? ''
        : s.short(sum),
    yuan: sum == null ? 0 : s.yuan(sum),
  );
  final last = shown.lastOrNull;
  final running =
      last != null &&
      s.today.compareTo(last.start) >= 0 &&
      s.today.compareTo(last.end) < 0;
  return FtBlock(
    '几个月放在一起',
    note: shown.any((month) => !month.report.available)
        ? '“—”的月份还没核对完'
        : running
        ? '${last.name}还没过完'
        : null,
    children: [
      if (ids.isEmpty)
        const StatsNone('这几个月都没有花钱')
      else
        FtMonthTable(
          key: const Key('stats-table'),
          selected: totals.containsKey(s.picks.category)
              ? s.picks.category
              : null,
          onMonth: (start) => openMonth(start as String),
          onRow: (id) => s.pick(id as String),
          months: [
            for (final month in shown)
              (
                value: month.start,
                name: month.name,
                here: month.start == s.query.startDate,
              ),
          ],
          rows: [
            for (final id in ids)
              (
                value: id,
                name: s.name(id),
                cells: [
                  for (var i = 0; i < shown.length; i++) cell(i, sums[i][id]),
                ],
              ),
          ],
          total: [
            for (var i = 0; i < shown.length; i++)
              cell(i, shown[i].report.totals?.expense.minor),
          ],
        ),
    ],
  );
}
