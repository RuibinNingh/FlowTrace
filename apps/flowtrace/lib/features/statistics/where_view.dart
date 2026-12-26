import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../domain/reporting/reporting.dart' show uncategorizedReportCategory;
import '../../ui/ui.dart';
import '../shared/bill_line.dart';
import '../shared/category_sums.dart';
import 'report_widgets.dart';
import 'spending.dart';
import 'stats_scope.dart';

/// 「去向」：钱像一股水分成几股。点一股，它再往下分成买了哪些东西；
/// 下面用同一批东西排一面字墙，花得越多字越大。
Widget buildWhere(BuildContext context, StatsScope s) {
  final view = s.view, picks = s.picks, hidden = s.hidden;
  final total = s.report.totals!.expense.minor;
  final sums = view.rootExpenses(s.report);
  // Without the river there would be no way back from one category.
  final mine = hidden
      ? null
      : sums.where((e) => e.$1 == picks.category).firstOrNull;
  final spends = mine == null
      ? s.spends
      : [
          for (final spend in s.spends)
            if (spend.root == mine.$1) spend,
        ];
  final things = thingsOf(spends);
  final one = things.where((thing) => thing.key == picks.thing).firstOrNull;
  final bills = {for (final spend in spends) spend.bill};

  final String lead, value, text;
  if (one != null) {
    lead = statsShort(one.name);
    value = s.money(one.minor);
    text = hidden
        ? '金额已隐藏'
        : one.times > 1
        ? '${one.times} 次，每次 ${s.short(statsMean(one.minor, one.times))} 左右，'
              '最近一次${s.dayName(one.days.last)}'
        : '${s.dayName(one.days.last)}，就这一次';
  } else if (mine != null) {
    lead = s.name(mine.$1);
    value = s.money(mine.$2);
    text = '占${s.spanName}的 ${s.share(mine.$2, total)}，记了 ${bills.length} 笔';
  } else {
    lead = '花了';
    value = s.money(total);
    text = hidden
        ? '金额已隐藏'
        : sums.isEmpty
        ? '还没有花钱'
        : '${s.name(sums.first.$1)}占了 ${s.share(sums.first.$2, total)}，'
              '平均每天 ${s.money(statsMean(total, s.passed == 0 ? s.days : s.passed))}';
  }

  return s.frame(
    figure: FtTopFigure(
      valueKey: const Key('stats-expense'),
      lead: lead,
      value: value,
      text: text,
      turn: (s.query.startDate, s.query.endDateExclusive, mine?.$1, one?.key),
    ),
    picture: hidden ? null : _river(s, sums, mine, things, one),
    children: [
      FtSplit(
        columns: [
          [_bought(context, s, mine, things, one, bills)],
          [
            ?_books(s, mine, spends),
            _income(context, s),
            if (mine == null) ?_given(s),
          ],
        ],
      ),
    ],
  );
}

const _rest = 'rest';

Widget _river(
  StatsScope s,
  List<(String, BigInt)> sums,
  (String, BigInt)? mine,
  List<Thing> things,
  Thing? one,
) {
  final all = s.report.totals!.expense.minor;
  if (mine == null) {
    // More streams than this are only lines.
    const most = 11;
    final rest = sums.length > most
        ? sums.skip(most - 1).toList()
        : const <(String, BigInt)>[];
    final sum = rest.fold(BigInt.zero, (sum, e) => sum + e.$2);
    return FtRiver(
      key: const Key('stats-river'),
      selected: one?.root == null
          ? null
          : rest.any((e) => e.$1 == one!.root)
          ? _rest
          : one!.root,
      onTap: (id) => s.pick(id as String),
      parts: [
        for (final (id, sum) in sums.take(sums.length - rest.length))
          FtRiverPart(
            id,
            s.name(id),
            s.size(sum),
            amount: s.short(sum),
            yuan: s.yuan(sum),
            says: '${s.name(id)} ${s.money(sum)}，${s.share(sum, all)}',
          ),
        if (rest.isNotEmpty)
          FtRiverPart(
            _rest,
            '别的 ${rest.length} 类',
            s.size(sum),
            amount: s.short(sum),
            yuan: s.yuan(sum),
            rest: true,
          ),
      ],
    );
  }
  const most = 8;
  final sorted = [...things]..sort(biggerThing);
  final rest = sorted.length > most + 1
      ? sorted.skip(most).toList()
      : const <Thing>[];
  final left = rest.fold(BigInt.zero, (sum, thing) => sum + thing.minor);
  return FtRiver(
    key: const Key('stats-river'),
    selected: one == null
        ? null
        : rest.contains(one)
        ? _rest
        : one.key,
    onBack: () => s.pick(null),
    backKey: const Key('stats-river-back'),
    onTap: (key) => _choose(s, key as (String, String)),
    parts: [
      for (final thing in sorted.take(sorted.length - rest.length))
        FtRiverPart(
          thing.key,
          thing.name,
          s.size(thing.minor),
          amount: s.short(thing.minor),
          yuan: s.yuan(thing.minor),
          says:
              '${thing.name} ${s.money(thing.minor)}，'
              '${s.share(thing.minor, mine.$2)}',
        ),
      if (rest.isNotEmpty)
        FtRiverPart(
          _rest,
          '别的 ${rest.length} 样',
          s.size(left),
          amount: s.short(left),
          yuan: s.yuan(left),
          rest: true,
        ),
    ],
  );
}

void _choose(StatsScope s, (String, String)? key) =>
    s.update(() => s.picks.thing = key == s.picks.thing ? null : key);

Widget _bought(
  BuildContext context,
  StatsScope s,
  (String, BigInt)? mine,
  List<Thing> things,
  Thing? one,
  Set<String> bills,
) {
  // Everything of a year would be a page of its own; the largest come first,
  // but they stay in the order they were bought.
  const most = 48;
  var shown = things;
  if (!s.picks.all && things.length > most) {
    final large = {
      ...(s.hidden ? things : ([...things]..sort(biggerThing)))
          .take(most)
          .map((thing) => thing.key),
      ?one?.key,
    };
    shown = [
      for (final thing in things)
        if (large.contains(thing.key)) thing,
    ];
  }
  final count = [
    for (final bill in s.view.bills)
      if (s.lens.covers(bill) &&
          bill.brief.day!.compareTo(s.query.startDate) >= 0 &&
          bill.brief.day!.compareTo(s.query.endDateExclusive) < 0)
        bill,
  ].length;
  final subs = mine == null || s.hidden ? '' : _smaller(s, mine.$1);
  return FtBlock(
    mine == null ? '买了什么' : '${s.name(mine.$1)}，买了什么',
    note: things.isEmpty || s.hidden ? null : '字越大，花得越多',
    children: [
      if (things.isEmpty)
        const StatsNone('这段时间没有支出')
      else
        FtWords(
          key: const Key('stats-words'),
          flat: s.hidden,
          selected: one?.key,
          onTap: (key) => _choose(s, key as (String, String)),
          words: [
            for (final thing in shown)
              FtWord(
                thing.key,
                thing.name,
                yuan: s.yuan(thing.minor),
                count: thing.times,
                says:
                    '${thing.name}'
                    '${thing.times > 1 ? '，${thing.times} 次' : ''}'
                    '，${s.hidden ? '金额已隐藏' : s.money(thing.minor)}',
              ),
          ],
        ),
      if (shown.length < things.length)
        Align(
          alignment: Alignment.centerLeft,
          child: FtTextAction(
            key: const Key('stats-more-words'),
            '再看 ${things.length - shown.length} 样小的',
            onPressed: () => s.update(() => s.picks.all = true),
          ),
        ),
      if (subs.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: FlowSpace.x1),
          child: Text(
            subs,
            key: const Key('stats-smaller'),
            style: FlowText.caption.copyWith(
              color: context.ft.ink2,
              fontFeatures: FlowText.tabular,
            ),
          ),
        ),
      if (one != null)
        StatsTold(
          text: '${one.name}　${one.times} 次，共 ${s.money(one.minor)}',
          action: '看这几笔',
          actionKey: const Key('stats-look'),
          onPressed: () => s.openThese(one.bills, statsShort(one.name)),
        )
      else if (mine != null)
        StatsTold(
          text: '一共 ${bills.length} 笔',
          action: '看这些账',
          actionKey: const Key('stats-look'),
          // A search by category would bring other people's bills along.
          onPressed: () =>
              mine.$1 == uncategorizedReportCategory || s.lens.counts != null
              ? s.openThese(bills, s.name(mine.$1))
              : s.openCategory(mine.$1),
        )
      else if (count > 0)
        StatsTold(
          text: things.isEmpty ? '有记录，但没有花钱' : '一共 ${things.length} 样',
          action: '看全部 $count 笔',
          actionKey: const Key('stats-count'),
          onPressed: s.openPeriod,
        ),
    ],
  );
}

/// 这一类下面分了哪些小类：“午餐 320　咖啡 96”。
String _smaller(StatsScope s, String root) {
  final subs = <(String, BigInt)>[
    for (final MapEntry(:key, :value)
        in (s.report.categoryExpenseMinor ?? const {}).entries)
      if (key != uncategorizedReportCategory &&
          s.lens.root(key) == root &&
          parseMinor(value) > BigInt.zero)
        (key == root ? '其他' : s.name(key), parseMinor(value)),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  return subs.length < 2
      ? ''
      : [for (final (name, sum) in subs) '$name ${s.short(sum)}'].join('　');
}

/// 几本账合成一类时，各本里有多少；点一本就只看它。
Widget? _books(StatsScope s, (String, BigInt)? mine, List<Spend> spends) {
  if (mine == null || s.lens.one != null) return null;
  final sums = <String, BigInt>{};
  for (final spend in spends) {
    final book = s.view.find('bill', spend.bill)?.scopeId;
    if (book == null) continue;
    sums.update(book, (n) => n + spend.minor, ifAbsent: () => spend.minor);
  }
  if (sums.length < 2) return null;
  final rows = sums.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  return FtBlock(
    '在哪几本账里',
    children: [
      for (final MapEntry(:key, :value) in rows)
        FtLine(
          key: ValueKey('stats-in-$key'),
          title: s.view.find('book', key)?.name ?? '',
          amount: s.money(value),
          yuan: s.yuan(value),
          onTap: () => s.onlyBook(key),
        ),
    ],
  );
}

/// 自己的账里别人替我付的，不算我花的，单独列出来。
Widget? _given(StatsScope s) {
  if (!s.people.on) return null;
  final bills = [
    for (final bill in s.view.bills)
      if (bill.brief.billType == 'expense' &&
          s.lens.adding.contains(bill.scopeId) &&
          !s.people.shared(bill.scopeId) &&
          (bill.payload['flags'] as Map?)?['exclude_from_statistics'] == true &&
          bill.brief.day!.compareTo(s.query.startDate) >= 0 &&
          bill.brief.day!.compareTo(s.query.endDateExclusive) < 0 &&
          s.people.payer(bill)?.person != null)
        bill,
  ]..sort(latestFirst);
  return bills.isEmpty
      ? null
      : FtBlock(
          '别人替你付的',
          key: const Key('stats-given'),
          note: '不算你花的',
          children: [for (final bill in bills) s.line(bill)],
        );
}

Widget _income(BuildContext context, StatsScope s) {
  final t = context.ft;
  final totals = s.report.totals!;
  final income = totals.income.minor, spent = totals.expense.minor;
  final left = totals.net.minor;
  final whole = income > spent ? income : spent;
  final kinds = <(String, BigInt)>[
    for (final MapEntry(:key, :value)
        in (s.report.categoryIncomeMinor ?? const {}).entries)
      if (parseMinor(value) > BigInt.zero) (s.name(key), parseMinor(value)),
    // The order must not tell what the amounts would.
  ]..sort((a, b) => s.hidden ? a.$1.compareTo(b.$1) : b.$2.compareTo(a.$2));
  Widget back(String key, String name, Money? value) =>
      value == null || value.minor == BigInt.zero
      ? const SizedBox.shrink()
      : FtLine(
          key: Key(key),
          title: name,
          note: '已从花销里减掉',
          amount: s.money(value.minor),
        );
  return FtBlock(
    '收入',
    note: s.money(income),
    children: [
      if (income == BigInt.zero)
        const StatsNone('这段时间没有收入')
      else ...[
        if (!s.hidden)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: FlowSpace.x3),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FtMiniBand(
                  parts: [
                    (
                      part: reportRatio(spent, whole),
                      tone: FtBandTone.plain,
                      faded: false,
                    ),
                    (
                      part: 1 - reportRatio(spent, whole),
                      tone: FtBandTone.kept,
                      faded: false,
                    ),
                  ],
                ),
                const SizedBox(height: FlowSpace.x2),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '花掉 ${s.share(spent, income)}',
                        style: FlowText.bodySmall.copyWith(color: t.ink2),
                      ),
                    ),
                    Text(
                      '${left.isNegative ? '多花了' : '留下'} ${s.money(left.abs())}',
                      key: const Key('stats-net'),
                      style: FlowText.bodySmall.copyWith(
                        color: left.isNegative ? t.danger : t.income,
                        fontWeight: FontWeight.w600,
                        fontFeatures: FlowText.tabular,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (kinds.length > 1)
          for (final (name, sum) in kinds)
            FtLine(title: name, amount: s.money(sum), yuan: s.yuan(sum)),
      ],
      back('stats-refund', '退款', totals.refund),
      back('stats-reimbursement', '报销', totals.reimbursement),
      if (!s.report.allocationBreakdownAvailable)
        const StatsNone('有些退款或报销的原账单你看不到，这里按能确认的部分计算。'),
    ],
  );
}
