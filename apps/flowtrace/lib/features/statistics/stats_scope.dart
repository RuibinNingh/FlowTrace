import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../data/ledger/ledger_lens.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../data/people/bill_people.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import '../budgets/budget_view.dart' show StatisticsFrame;
import '../home/pulse_view.dart';
import '../shared/category_sums.dart';
import 'report_widgets.dart';
import 'spending.dart';

const statsWeekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

/// 在统计里点了什么。分类在各页之间通用，换了时间也留着；其余换了时间就放下。
final class StatsPicks {
  String? category;

  /// 去向里点的那样东西，见 [Thing.key]。
  (String, String)? thing;

  /// 节奏里停在哪天。
  String? day;

  /// 字墙全部展开了。
  bool all = false;

  void moved() {
    thing = day = null;
    all = false;
  }
}

/// 去向、节奏、变化三页共用的：账本、这段时间、数怎么写、点了去哪儿。
final class StatsScope {
  const StatsScope({
    required this.view,
    required this.lens,
    required this.people,
    required this.prefs,
    required this.query,
    required this.report,
    required this.spends,
    required this.today,
    required this.monthStart,
    required this.monthly,
    required this.spanName,
    required this.picks,
    required this.memo,
    required this.update,
    required this.frame,
    required this.line,
    required this.openPeriod,
    required this.openCategory,
    required this.openThese,
    required this.onlyBook,
    required this.openChart,
  });
  final LedgerView view;
  final LedgerLens lens;
  final BillPeople people;
  final AppPreferences prefs;
  final ReportQuery query;
  final ReportResult report;

  /// 这段时间花掉的每一笔，加起来就是报表的支出。
  final List<Spend> spends;
  final String today;
  final int monthStart;

  /// 看的是一个月（不是一年或自选的一段）。
  final bool monthly;

  /// 句子里怎么称呼这段时间：“12月”“2026年”“这段时间”。
  final String spanName;
  final StatsPicks picks;

  /// 从 [spends] 算出来的东西，见 [keep]；换了账本或时间由统计页清空。
  final Map<Object, Object> memo;

  /// 改 [picks] 并重画。
  final void Function(VoidCallback change) update;
  final StatisticsFrame frame;

  /// 一笔账单的那一行。
  final Widget Function(LedgerEntity bill) line;

  /// 去看账单：这段时间的全部、某一类、或者指定的几笔。
  final VoidCallback openPeriod, openChart;
  final void Function(String category) openCategory;
  final void Function(Set<String> bills, String name) openThese;

  /// 改成只看这一本。
  final void Function(String book) onlyBook;

  /// 手指在图上拖时每一帧都会重画，一年的账不能每次从头数。
  /// [key] 要写全结果取决于什么。
  T keep<T extends Object>(Object key, T Function() make) =>
      (memo[key] ??= make()) as T;

  bool get hidden => prefs.hideAmounts;
  PulseWords get _words =>
      PulseWords(prefs, query.reportCurrency, query.reportScale);
  String money(BigInt minor) => _words.money(minor);

  /// 四舍五入到整数。
  String short(BigInt minor) => hidden ? '••••' : _words.short(minor);

  /// 决定笔画粗细；金额隐藏时是 0，不然粗细会泄露大小。
  double yuan(BigInt minor) => hidden ? 0 : _words.yuan(minor);

  /// 只给图用：金额隐藏时不画图，不要用它。
  double size(BigInt minor) => _words.yuan(minor);

  String share(BigInt value, BigInt total) {
    if (total <= BigInt.zero) return '0%';
    final whole = reportWholePercent(value, total);
    return whole == '0' && value > BigInt.zero ? '不到 1%' : '$whole%';
  }

  String name(String category) => view.categoryName(category);

  DateTime get start => businessDate(query.startDate);

  /// 这段时间一共多少天，过了多少天。
  int get days => businessDate(query.endDateExclusive).difference(start).inDays;
  int get passed => today.compareTo(query.startDate) < 0
      ? 0
      : today.compareTo(query.endDateExclusive) >= 0
      ? days
      : businessDate(today).difference(start).inDays + 1;

  int slotOf(String day) => businessDate(day).difference(start).inDays;
  String dayAt(int slot) => isoBusinessDate(start.add(Duration(days: slot)));

  String dayName(String day) {
    if (day == today) return '今天';
    final d = businessDate(day);
    return '${d.month}月${d.day}日';
  }

  /// 点了一类：再点一次放下。
  void pick(String? category) => update(() {
    picks
      ..category = category == picks.category ? null : category
      ..thing = null
      ..all = false;
  });
}

/// 写进标题里的名字，太长的截短，免得把数字挤小。
String statsShort(String text, [int most = 8]) => text.characters.length <= most
    ? text
    : '${text.characters.take(most - 1)}…';

/// 平均到 [parts] 份，四舍五入。
BigInt statsMean(BigInt sum, int parts) =>
    roundHalfUp(sum, BigInt.from(parts < 1 ? 1 : parts));

/// 一段里没有内容时的一句话。
class StatsNone extends StatelessWidget {
  const StatsNone(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(
      text,
      style: FlowText.bodySmall.copyWith(color: context.ft.ink2),
    ),
  );
}

/// 一句话，右边一个去看账单的操作，上面一条细线。
class StatsTold extends StatelessWidget {
  const StatsTold({
    required this.text,
    required this.action,
    required this.onPressed,
    this.actionKey,
    super.key,
  });
  final String text, action;
  final VoidCallback? onPressed;
  final Key? actionKey;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Container(
      margin: const EdgeInsets.only(top: 6),
      constraints: const BoxConstraints(minHeight: 44),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FlowText.bodySmall.copyWith(
                color: t.ink2,
                fontFeatures: FlowText.tabular,
              ),
            ),
          ),
          FtTextAction(action, key: actionKey, onPressed: onPressed),
        ],
      ),
    );
  }
}
