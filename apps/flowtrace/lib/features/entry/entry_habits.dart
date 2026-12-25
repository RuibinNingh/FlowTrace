import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../domain/search/bill_search.dart';
import '../../domain/search/note_text.dart';

/// 一笔常记的账。
typedef UsualBill = ({
  String note,
  int times,
  Money money,
  String? category,
  String? account,
});

/// 从记过的账里看出来的习惯：常记哪几笔、这样的一笔通常算在哪个分类。
///
/// 只看本机已经有的账单，不联网，也不保存任何东西。
final class EntryHabits {
  EntryHabits(this.view, this.type, {required String today})
    : _since = _threeMonths(today) {
    for (final bill in view.bills) {
      final p = bill.payload;
      if (p['bill_type'] != type) continue;
      _bills.add((
        day: p['business_date'] as String,
        note: foldSearchText(firstNoteLine(p['note'] as String? ?? '').trim()),
        category: p['category_id'] as String?,
        money: Money.fromJson(p['money']),
        bill: bill,
      ));
    }
    _bills.sort((a, b) => b.day.compareTo(a.day));
  }
  final LedgerView view;
  final String type;
  final String _since;
  final _bills =
      <
        ({
          String day,
          String note,
          String? category,
          Money money,
          LedgerEntity bill,
        })
      >[];

  static String _threeMonths(String today) {
    final year = int.parse(today.substring(0, 4));
    final month = int.parse(today.substring(5, 7)) - 3;
    final at = DateTime.utc(year, month);
    return '${'${at.year}'.padLeft(4, '0')}-${'${at.month}'.padLeft(2, '0')}'
        '${today.substring(7)}';
  }

  /// 每个分类最近三个月用过几次；小类也算在它的上级里。
  late final Map<String, int> uses = () {
    final counts = <String, int>{};
    for (final item in _bills) {
      if (item.day.compareTo(_since) < 0) break;
      final id = item.category;
      if (id == null) continue;
      counts.update(id, (n) => n + 1, ifAbsent: () => 1);
      final parent = view.find('category', id)?.brief.parent;
      if (parent != null) {
        counts.update(parent, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    return counts;
  }();

  /// 最近三个月同样的备注记过三次以上，多的排前面；金额、分类用最近一次的。
  late final List<UsualBill> usual = () {
    final seen = <String, UsualBill>{};
    for (final (:day, :note, :category, :money, :bill) in _bills) {
      if (day.compareTo(_since) < 0) break;
      if (note.isEmpty) continue;
      final before = seen[note];
      seen[note] = before != null
          ? (
              note: before.note,
              times: before.times + 1,
              money: before.money,
              category: before.category,
              account: before.account,
            )
          : (
              note: firstNoteLine(bill.payload['note']! as String).trim(),
              times: 1,
              money: money,
              category: _usable(category),
              // The public copy leaves the user's own accounts out.
              account: bill.editablePayload?['account_id'] as String?,
            );
    }
    return seen.values.where((u) => u.times >= 3).toList()
      ..sort((a, b) => b.times.compareTo(a.times));
  }();

  /// 这样的一笔多半是哪个分类：先看备注，再看分类的名字，最后看同样的金额。
  String? guess(String note, Money? money) {
    final text = foldSearchText(firstNoteLine(note).trim());
    if (text.isEmpty) {
      if (money == null || money.minor <= BigInt.zero) return null;
      for (final item in _bills) {
        final other = item.money;
        if (other.minor == money.minor && other.currency == money.currency) {
          final id = _usable(item.category);
          if (id != null) return id;
        }
      }
      return null;
    }
    for (final near in [false, true]) {
      for (final item in _bills) {
        if (item.note.isEmpty) continue;
        final same = near
            // One character says too little to match half of a longer note.
            ? text.length > 1 &&
                  item.note.length > 1 &&
                  (text.contains(item.note) || item.note.contains(text))
            : item.note == text;
        if (!same) continue;
        final id = _usable(item.category);
        if (id != null) return id;
      }
    }
    LedgerEntity? root;
    for (final category in view.categories) {
      if (category.payload['kind'] != type || category.effectiveArchived) {
        continue;
      }
      if (!text.contains(foldSearchText(category.name))) continue;
      if (category.payload['parent_id'] is String) return category.id;
      root ??= category;
    }
    return root?.id;
  }

  String? _usable(String? id) {
    if (id == null) return null;
    final category = view.find('category', id);
    return category == null ||
            category.effectiveArchived ||
            category.payload['kind'] != type
        ? null
        : id;
  }
}
