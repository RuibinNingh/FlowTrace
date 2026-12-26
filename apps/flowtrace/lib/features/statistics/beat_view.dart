import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import '../shared/bill_line.dart' show latestFirst;
import 'spending.dart';
import 'stats_scope.dart';

typedef _Row = ({String id, BigInt total, Map<int, BigInt> days, int bills});

/// 「节奏」：花一次落一个点，看得出哪些天天花、哪些只有一次。
///
/// [monthly] 是每月固定的那几笔，见 [monthlyBills]。
Widget buildBeat(BuildContext context, StatsScope s, Set<String> monthly) {
  final picks = s.picks, hidden = s.hidden;
  final rows = s.keep(('rows', hidden), () => _rows(s));
  final lit = rows.where((row) => row.id == picks.category).firstOrNull;
  // Bills can be dated ahead; the line then reaches the last of them.
  final upto = math.max(
    s.passed - 1,
    s.spends.isEmpty ? -1 : s.slotOf(s.spends.last.day),
  );
  final day = picks.day == null || s.slotOf(picks.day!) > upto
      ? null
      : picks.day;
  final all = s.keep(
    'bills',
    () => {for (final spend in s.spends) spend.bill}.length,
  );
  final here = [
    for (final spend in s.spends)
      if (spend.day == day) spend,
  ];
  final shown = lit == null
      ? s.spends
      : [
          for (final spend in s.spends)
            if (spend.root == lit.id) spend,
        ];
  final total = s.keep('total', () => sumOf(s.spends));

  final FtTopFigure figure;
  if (day != null) {
    final names = [
      for (final thing in (thingsOf(
        here,
      )..sort(hidden ? (a, b) => 0 : biggerThing)).take(3))
        statsShort(thing.name, 10),
    ];
    figure = FtTopFigure(
      valueKey: const Key('stats-beat'),
      lead: day != s.today && s.monthly && s.monthStart == 1
          ? '${businessDate(day).day}日'
          : s.dayName(day),
      value: s.money(sumOf(here)),
      text:
          '${statsWeekdays[businessDate(day).weekday - 1]}　'
          '${names.isEmpty ? '没有花钱' : names.join('，')}',
    );
  } else if (lit != null) {
    figure = FtTopFigure(
      valueKey: const Key('stats-beat'),
      lead: s.name(lit.id),
      value: '${lit.bills}',
      unit: '笔',
      text:
          '${s.passed} 天里有 ${lit.days.length} 天'
          '${hidden ? '' : '，每次 ${s.short(statsMean(lit.total, lit.bills))} 左右'}',
      turn: (s.query.startDate, lit.id),
    );
  } else {
    final lone = hidden
        ? null
        : (rows.where((row) => row.bills == 1).toList()
                ..sort((a, b) => b.total.compareTo(a.total)))
              .firstOrNull;
    final heavy = lone != null && lone.total * BigInt.from(5) > total;
    figure = FtTopFigure(
      valueKey: const Key('stats-beat'),
      lead: '记了',
      value: '$all',
      unit: '笔',
      text: rows.isEmpty
          ? '还没有花钱'
          : '${s.name(rows.first.id)}最勤，${s.passed} 天里有 ${rows.first.days.length} 天'
                '${heavy && lone.id != rows.first.id ? '；${s.name(lone.id)}只有 1 笔，占了 ${s.share(lone.total, total)}' : ''}',
      turn: s.query.startDate,
    );
  }

  final who = lit == null ? '' : '${s.name(lit.id)}，';
  final things = s.keep(('things', lit?.id), () => thingsOf(shown));
  return s.frame(
    figure: figure,
    picture: rows.isEmpty
        ? null
        : FtBeat(
            key: const Key('stats-beat-chart'),
            id: (s.query.startDate, s.query.endDateExclusive),
            rows: _drawn(context, s, rows, lit),
            slots: s.days,
            upto: upto,
            at: day == null ? null : s.slotOf(day),
            selected: lit?.id,
            ticks: _ticks(s, wide: FlowLayout.isWide(context)),
            label: '看哪一天，左右键按天看',
            describe: (at) {
              if (at == null) return '整段时间，记了 $all 笔';
              final on = s.dayAt(at);
              final spent = sumOf(s.spends.where((spend) => spend.day == on));
              return '${s.dayName(on)}，'
                  '${hidden
                      ? '金额已隐藏'
                      : spent == BigInt.zero
                      ? '没有花钱'
                      : '花了 ${s.money(spent)}'}';
            },
            onAt: (at) => s.update(() => picks.day = s.dayAt(at)),
            onRow: (id) => s.pick(id as String),
          ),
    children: [
      if (day != null) _day(s, day),
      FtSplit(
        columns: [
          [_often(context, s, who, things, upto)],
          [
            if (!hidden) _week(s, who, shown, monthly),
            if (!hidden) ?_once(s, who, things),
          ],
        ],
      ),
    ],
  );
}

/// 花得最勤的在最上面。
List<_Row> _rows(StatsScope s) {
  final all = <String, _Row>{};
  final bills = <String, Set<String>>{};
  for (final spend in s.spends) {
    final slot = s.slotOf(spend.day);
    final seen = (bills[spend.root] ??= {})..add(spend.bill);
    final row = all[spend.root];
    final days = row?.days ?? <int, BigInt>{};
    days[slot] = (days[slot] ?? BigInt.zero) + spend.minor;
    all[spend.root] = (
      id: spend.root,
      total: (row?.total ?? BigInt.zero) + spend.minor,
      days: days,
      bills: seen.length,
    );
  }
  return all.values.toList()..sort((a, b) {
    final often = b.days.length.compareTo(a.days.length);
    if (often != 0) return often;
    // The order must not tell what the amounts would.
    final more = s.hidden ? 0 : b.total.compareTo(a.total);
    return more != 0 ? more : s.name(a.id).compareTo(s.name(b.id));
  });
}

/// 类太多时，花得最少的合成一行；点中的那一类 [lit] 总有自己的一行。
List<FtBeatRow> _drawn(
  BuildContext context,
  StatsScope s,
  List<_Row> rows,
  _Row? lit,
) {
  Map<int, double> dots(Map<int, BigInt> days) => {
    for (final MapEntry(:key, :value) in days.entries)
      key: s.hidden ? .25 : FlowHeft.of(s.yuan(value)),
  };
  final most = FlowLayout.isWide(context) ? 14 : 11;
  final own = rows.length > most ? rows.take(most - 1).toList() : rows;
  if (lit != null && !own.contains(lit)) own.last = lit;
  final rest = [
    for (final row in rows)
      if (!own.contains(row)) row,
  ];
  final together = <int, BigInt>{};
  for (final row in rest) {
    for (final MapEntry(:key, :value) in row.days.entries) {
      together[key] = (together[key] ?? BigInt.zero) + value;
    }
  }
  return [
    for (final row in own) FtBeatRow(row.id, s.name(row.id), dots(row.days)),
    if (rest.isNotEmpty) FtBeatRow(null, '别的 ${rest.length} 类', dots(together)),
  ];
}

Map<int, String> _ticks(StatsScope s, {required bool wide}) {
  if (s.days <= 45) {
    return {
      for (var i = 0; i < s.days; i++)
        if (s.monthStart == 1 && s.monthly
            ? const {1, 10, 20}.contains(i + 1)
            : i % 10 == 0 && i < s.days - 5)
          i: s.monthly && s.monthStart == 1
              ? '${i + 1}日'
              : () {
                  final d = businessDate(s.dayAt(i));
                  return '${d.month}/${d.day}';
                }(),
    };
  }
  final years = s.days > 800;
  // Evenly spaced, whatever the room: every month, or every second one.
  final step = math.max(1, (s.days / 30.4 / (wide ? 12.5 : 6.5)).ceil());
  final ticks = <int, String>{};
  for (
    var at = DateTime.utc(s.start.year, years ? 1 : s.start.month);
    ;
    at = years
        ? DateTime.utc(at.year + 1)
        : DateTime.utc(at.year, at.month + step)
  ) {
    final slot = at.difference(s.start).inDays;
    if (slot >= s.days) return ticks;
    ticks[math.max(0, slot)] = years ? '${at.year}' : '${at.month}月';
  }
}

Widget _day(StatsScope s, String day) {
  final bills = [
    for (final bill in s.view.bills)
      if (bill.scopeId == s.bookId && bill.brief.day == day) bill,
  ]..sort(latestFirst);
  return FtBlock(
    '${s.dayName(day)}　${statsWeekdays[businessDate(day).weekday - 1]}',
    key: const Key('stats-beat-day'),
    action: FtTextAction(
      '看整段时间',
      key: const Key('stats-beat-all'),
      onPressed: () => s.update(() => s.picks.day = null),
    ),
    children: [
      if (bills.isEmpty) const StatsNone('这天没有记录'),
      for (final bill in bills) s.line(bill),
    ],
  );
}

Widget _often(
  BuildContext context,
  StatsScope s,
  String who,
  List<Thing> things,
  int upto,
) {
  final usual =
      [
        for (final thing in things)
          if (thing.times >= 3) thing,
      ]..sort((a, b) {
        final often = b.times.compareTo(a.times);
        if (often != 0) return often;
        return s.hidden ? a.name.compareTo(b.name) : biggerThing(a, b);
      });
  final t = context.ft;
  final wide = FlowLayout.isWide(context);
  final scale = FtBillLine.scaleOf(context);
  return FtBlock(
    '$who反复花的',
    note: usual.isEmpty ? null : '哪天花了，点就落在哪天',
    children: [
      if (usual.isEmpty) const StatsNone('没有花过三次以上的'),
      for (final thing in usual.take(7))
        Semantics(
          button: true,
          child: InkWell(
            key: ValueKey('often-${thing.root}-${thing.name}'),
            borderRadius: BorderRadius.circular(FlowRadius.segment),
            onTap: () => s.openThese(thing.bills, statsShort(thing.name)),
            child: SizedBox(
              height: FtLine.heightOf(context),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      thing.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FlowText.bill.copyWith(
                        color: t.ink,
                        fontWeight: FlowHeft.title(s.yuan(thing.minor)),
                      ),
                    ),
                  ),
                  const SizedBox(width: FlowSpace.x2),
                  Expanded(
                    flex: wide ? 5 : 4,
                    child: FtDotStrip(
                      at: {for (final day in thing.days) s.slotOf(day)},
                      slots: s.days,
                      upto: upto,
                    ),
                  ),
                  SizedBox(
                    width: (wide ? 56 : 46) * scale,
                    child: Text(
                      '${thing.times} 次',
                      textAlign: TextAlign.right,
                      maxLines: 1,
                      style: FlowText.caption.copyWith(
                        color: t.ink2,
                        fontFeatures: FlowText.tabular,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: (wide ? 96 : 78) * scale,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        s.money(thing.minor),
                        style: FlowText.figureRow.copyWith(
                          fontSize: FlowText.bill.fontSize,
                          color: t.ink,
                          fontWeight: FlowHeft.amount(s.yuan(thing.minor)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );
}

Widget _week(StatsScope s, String who, List<Spend> shown, Set<String> monthly) {
  final mean = s.keep(
    ('week', s.picks.category),
    () => meanByWeekday(
      shown.where((spend) => !monthly.contains(spend.bill)),
      s.query.startDate,
      s.passed,
    ),
  );
  final skipped = shown.any((spend) => monthly.contains(spend.bill));
  return FtBlock(
    '$who周几花得多',
    note: skipped ? '平均一天，没算每月固定的' : '平均一天',
    action: FtTextAction('按天看', onPressed: s.openChart),
    children: [
      if (mean.every((sum) => sum == BigInt.zero))
        const StatsNone('还没有花钱')
      else
        FtWeekBars(
          key: const Key('stats-week'),
          days: [
            for (var i = 0; i < 7; i++)
              () {
                final at = (i + (s.prefs.weekStartsMonday ? 0 : 6)) % 7;
                return (
                  name: statsWeekdays[at].substring(1),
                  text: mean[at] == BigInt.zero ? '' : s.short(mean[at]),
                  value: s.size(mean[at]),
                );
              }(),
          ],
        ),
    ],
  );
}

/// 一百块以上、只有一次的：账单里最容易忘的那几笔。
Widget? _once(StatsScope s, String who, List<Thing> things) {
  final once = [
    for (final thing in things)
      if (thing.times == 1 && s.size(thing.minor) >= 100) thing,
  ]..sort(biggerThing);
  if (once.isEmpty) return null;
  return FtBlock(
    '$who只花了一次',
    note: '一百以上的',
    children: [
      for (final thing in once.take(6))
        FtLine(
          key: ValueKey('once-${thing.root}-${thing.name}'),
          title: thing.name,
          note: s.dayName(thing.days.first),
          amount: s.money(thing.minor),
          yuan: s.yuan(thing.minor),
          onTap: () => s.openThese(thing.bills, statsShort(thing.name)),
        ),
    ],
  );
}
