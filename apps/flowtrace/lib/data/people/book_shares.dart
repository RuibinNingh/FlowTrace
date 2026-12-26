import '../ledger/ledger_lens.dart';
import '../ledger/ledger_models.dart';
import '../../domain/reporting/reporting.dart';
import 'bill_people.dart';

/// 一段时间里一个人花了多少，由哪几笔组成。
final class BookShare {
  BookShare._(this.id, {required this.person});

  /// 谁付的；没写谁付的那一份是 null。
  final String? id;

  /// 是人物，不是一起记的人。
  final bool person;
  final bills = <LedgerEntity>[];

  /// 花在哪些顶层分类。
  final kinds = <String, BigInt>{};
  BigInt _minor = BigInt.zero;
  BigInt get minor => _minor;

  /// 花得多的在前。
  List<(String, BigInt)> get top =>
      [for (final MapEntry(:key, :value) in kinds.entries) (key, value)]
        ..sort((a, b) => b.$2.compareTo(a.$2));
}

/// 把一本账的花销按谁付的分开。各份加起来正好是同一段时间的合计：两边用的是
/// 同一次计算里的同几笔，退款也已经从原来那笔里减掉。算不出来时为 null。
///
/// 还在一起记的人就算没付过也有一份；最前面是我，没写谁付的在最后。
List<BookShare>? bookShares(
  LensReading reading,
  BillPeople people,
  ReportQuery query,
) {
  final parts = reading.expenses(query);
  if (parts == null) return null;
  final view = reading.lens.view, book = reading.lens.first.id;
  final shares = <String?, BookShare>{
    for (final member in [
      ...people.inside(book).where((member) => member.userId == people.me),
      ...people.inside(book).where((member) => member.userId != people.me),
    ])
      member.userId: BookShare._(member.userId, person: false),
  };
  final seen = <String>{};
  for (final part in parts) {
    final bill = view.find('bill', part.bill);
    final payer = bill == null ? null : people.spender(bill);
    final share = shares.putIfAbsent(
      payer?.id,
      () => BookShare._(payer?.id, person: payer?.person != null),
    );
    share._minor += part.minor;
    share.kinds.update(
      reading.lens.root(part.category),
      (sum) => sum + part.minor,
      ifAbsent: () => part.minor,
    );
    if (bill != null && seen.add(bill.id)) share.bills.add(bill);
  }
  final unsaid = shares.remove(null);
  return [...shares.values, ?unsaid];
}
