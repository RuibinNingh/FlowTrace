import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/reporting/reporting.dart' show uncategorizedReportCategory;
import '../../domain/search/note_text.dart';
import '../shared/category_sums.dart';

/// 花掉的一笔，退款和报销已经减掉。加起来和报表的支出一分不差。
final class Spend {
  const Spend({
    required this.bill,
    required this.day,
    required this.category,
    required this.root,
    required this.name,
    required this.minor,
  });
  final String bill, day;

  /// 记在哪个分类下，和它最顶上那一类。
  final String category, root;

  /// 备注的第一行；没写备注的是分类名。
  final String name;
  final BigInt minor;
}

/// 同一类里同名的几笔合成一样东西：午饭八次就是一个“午饭”。
final class Thing {
  Thing._(this.name, this.root);
  final String name, root;
  BigInt minor = BigInt.zero;

  /// 哪些账单、哪些日子，都按时间排。
  final bills = <String>{};
  final days = <String>{};
  int get times => bills.length;

  /// 换了时间或重新读账本后，靠它认出同一样东西。
  (String, String) get key => (root, name);
}

/// 一类在两段时间之间差多少。
typedef Gap = ({String id, BigInt was, BigInt now, BigInt by});

/// 把报表里算进花销的每一份配上名字和大类，按日子排好。
List<Spend> readSpending(LedgerView view, List<ReportExpense>? parts) {
  final roots = <String, String>{}, notes = <String, String>{};
  String nameOf(ReportExpense part) {
    if (part.fee) return '手续费';
    final note = notes[part.bill] ??= switch (view
        .find('bill', part.bill)
        ?.payload['note']) {
      final String note => firstNoteLine(note),
      _ => '',
    };
    return note.isEmpty ? view.categoryName(part.category) : note;
  }

  return [
    for (final part in parts ?? const <ReportExpense>[])
      Spend(
        bill: part.bill,
        day: part.day,
        category: part.category,
        root: roots[part.category] ??=
            part.category == uncategorizedReportCategory
            ? uncategorizedReportCategory
            : view.rootCategory(part.category),
        name: nameOf(part),
        minor: part.minor,
      ),
  ]..sort((a, b) {
    final day = a.day.compareTo(b.day);
    return day != 0 ? day : a.bill.compareTo(b.bill);
  });
}

BigInt sumOf(Iterable<Spend> spends) =>
    spends.fold(BigInt.zero, (sum, spend) => sum + spend.minor);

/// 先花的在前。
List<Thing> thingsOf(Iterable<Spend> spends) {
  final all = <(String, String), Thing>{};
  for (final spend in spends) {
    final thing = all.putIfAbsent((
      spend.root,
      spend.name,
    ), () => Thing._(spend.name, spend.root));
    thing
      ..minor += spend.minor
      ..bills.add(spend.bill)
      ..days.add(spend.day);
  }
  return all.values.toList();
}

/// 多的在前；一样多时按名字，免得每次顺序不同。
int biggerThing(Thing a, Thing b) {
  final order = b.minor.compareTo(a.minor);
  return order != 0 ? order : a.name.compareTo(b.name);
}

Map<String, BigInt> sumsByRoot(Iterable<Spend> spends) {
  final sums = <String, BigInt>{};
  for (final spend in spends) {
    sums[spend.root] = (sums[spend.root] ?? BigInt.zero) + spend.minor;
  }
  return sums;
}

/// 每一类多了还是少了，多得最多的在前。
List<Gap> gapsOf(Iterable<Spend> was, Iterable<Spend> now) {
  final a = sumsByRoot(was), b = sumsByRoot(now);
  return [
    for (final id in {...b.keys, ...a.keys})
      (
        id: id,
        was: a[id] ?? BigInt.zero,
        now: b[id] ?? BigInt.zero,
        by: (b[id] ?? BigInt.zero) - (a[id] ?? BigInt.zero),
      ),
  ]..sort((x, y) {
    final order = y.by.compareTo(x.by);
    return order != 0 ? order : x.id.compareTo(y.id);
  });
}

/// 这一类主要是哪几样造成的：同一个方向上差得最多的两样。
List<String> causesOf(Gap gap, Iterable<Spend> was, Iterable<Spend> now) {
  List<Thing> of(Iterable<Spend> spends) =>
      thingsOf(spends.where((spend) => spend.root == gap.id));
  final more = gap.by > BigInt.zero;
  final here = of(more ? now : was);
  final there = {for (final t in of(more ? was : now)) t.name: t.minor};
  final moved = [
    for (final thing in here)
      if (thing.minor - (there[thing.name] ?? BigInt.zero) case final by
          when by > BigInt.zero)
        (thing.name, by),
  ]..sort((a, b) => b.$2.compareTo(a.$2));
  return [for (final (name, _) in moved.take(2)) name];
}

/// 每月固定的一笔（房租、会员）：同名同价，每个月只有一次，而且不止一个月有。
/// 它们落在周几只是凑巧，不算进“周几花得多”。
///
/// 只看 [around] 前后一百天，够看到相邻的几个月。
Set<String> monthlyBills(
  LedgerView view,
  String bookId,
  ReportQuery around, {
  int least = 50,
}) {
  String shift(String day, int by) =>
      isoBusinessDate(businessDate(day).add(Duration(days: by)));
  final from = around.startDate.compareTo('1901') < 0
      ? around.startDate
      : shift(around.startDate, -100);
  final to = shift(around.endDateExclusive, 100);
  final same = <(String, String, BigInt), List<(String, String)>>{};
  for (final bill in view.bills) {
    final (:day, :billType, :category, book: _, parent: _) = bill.brief;
    if (bill.scopeId != bookId ||
        billType != 'expense' ||
        day == null ||
        day.compareTo(from) < 0 ||
        day.compareTo(to) >= 0) {
      continue;
    }
    final payload = bill.payload;
    final money = Money.fromJson(payload['money']);
    if (money.minor <
        BigInt.from(least) * BigInt.from(10).pow(money.currencyScale)) {
      continue;
    }
    final note = firstNoteLine(payload['note'] as String? ?? '');
    same
        .putIfAbsent((
          note.isEmpty ? category ?? '' : note,
          money.currency,
          money.minor,
        ), () => [])
        .add((bill.id, day.substring(0, 7)));
  }
  return {
    for (final found in same.values)
      if (found.length > 1 &&
          {for (final (_, month) in found) month}.length == found.length)
        for (final (id, _) in found) id,
  };
}

/// 从 [from] 起的 [days] 天里，每个周几平均一天花多少；下标 0 是周一。
List<BigInt> meanByWeekday(Iterable<Spend> spends, String from, int days) {
  final sums = List.filled(7, BigInt.zero), counts = List.filled(7, 0);
  final first = businessDate(from).weekday - 1;
  for (var i = 0; i < days; i++) {
    counts[(first + i) % 7]++;
  }
  final last = isoBusinessDate(businessDate(from).add(Duration(days: days)));
  for (final spend in spends) {
    if (spend.day.compareTo(last) >= 0) continue;
    final weekday = businessDate(spend.day).weekday - 1;
    sums[weekday] += spend.minor;
  }
  return [
    for (var i = 0; i < 7; i++)
      counts[i] == 0
          ? BigInt.zero
          : roundHalfUp(sums[i], BigInt.from(counts[i])),
  ];
}
