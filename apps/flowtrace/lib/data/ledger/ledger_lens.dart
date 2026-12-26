import 'dart:convert';

import '../../core/money/currency_catalog.dart';
import '../../domain/reporting/reporting.dart' show uncategorizedReportCategory;
import '../../domain/ledger/calendar_rules.dart';
import 'ledger_models.dart';
import 'ledger_reporting.dart';

/// 看账的方式：看哪几本、哪一种钱、算谁付的。
///
/// 它不是账本，也不存数据；每本账仍各自算报表，这里只把结果合起来。
/// 只看一本、又算所有人时，得到的就是那本账自己的报表，一个字都不改。
final class LedgerLens {
  LedgerLens(
    this.view, {
    required Iterable<LedgerEntity> books,
    String? currency,
    this.counts,
    this.who,
    this.basis,
    this.mixed = false,
  }) : books = List.unmodifiable(books),
       _wanted = currency {
    assert(this.books.isNotEmpty, 'A lens always looks at some book.');
  }

  /// 只看这一本。
  LedgerLens.single(LedgerView view, LedgerEntity book)
    : this(view, books: [book]);

  final LedgerView view;

  /// 选中的账本，包括别的币种的。
  final List<LedgerEntity> books;
  final String? _wanted;

  /// 这笔账算不算到要看的人名下；为 null 时都算。
  final bool Function(LedgerEntity bill)? counts;

  /// 只算这个人付的；为 null 时算所有人。[counts] 为 null 而这里有人，说明选中的
  /// 账全是其付的，两种算法结果一样。
  final String? who;

  /// [counts] 根据什么判断，换了就要重新算。
  final Object? basis;

  /// 选中的账本里有别人付的账，页面上才需要“我付的、所有人”。
  final bool mixed;

  late final _settings = {for (final book in books) book.id: book.payload};
  String currencyOf(LedgerEntity book) =>
      (_settings[book.id] ?? book.payload)['currency']! as String;
  int startOf(LedgerEntity book) =>
      (_settings[book.id] ?? book.payload)['month_start_day'] as int? ?? 1;

  /// 有哪几种钱，账本多的在前；一样多时按账本的顺序。
  late final List<String> currencies = () {
    final count = <String, int>{};
    for (final book in books) {
      count.update(currencyOf(book), (n) => n + 1, ifAbsent: () => 1);
    }
    final order = count.keys.toList();
    return List<String>.unmodifiable(
      [...order]..sort((a, b) {
        final more = count[b]!.compareTo(count[a]!);
        return more != 0 ? more : order.indexOf(a).compareTo(order.indexOf(b));
      }),
    );
  }();

  /// 合计用哪种钱。不同的钱不能直接相加，一次只看一种。
  late final String currency = currencies.contains(_wanted)
      ? _wanted!
      : currencies.first;
  int get scale => currencyScales[currency]!;

  /// 算进合计的账本。
  late final List<LedgerEntity> counted = List.unmodifiable([
    for (final book in books)
      if (currencyOf(book) == currency) book,
  ]);
  late final Set<String> ids = {for (final book in books) book.id};

  /// 算进合计的账本的编号。
  late final Set<String> adding = {for (final book in counted) book.id};

  /// 只看一本时就是它。
  LedgerEntity? get one => books.length == 1 ? books.single : null;

  /// 所有的账本都在看。
  bool get full => books.length == view.books.length;

  /// 只看一本，又不管是谁付的：预算可以直接和这个合计比。
  bool get plain => one != null && counts == null;

  /// 左上角怎么写：全选是“全部账本”，一两本写名字，更多写有几本。
  String get title => full && books.length > 1
      ? '全部账本'
      : books.length > 2
      ? '${books.length} 本账'
      : books.map((book) => book.name).join('、');

  /// 时区、报表的编号这些只能有一份的东西，取第一本的。
  LedgerEntity get first => counted.first;
  String get timezone => _settings[first.id]!['timezone']! as String;

  /// 每月从几号算起：都一样就用它，不一样就按自然月。
  late final int monthStart =
      {for (final book in counted) startOf(book)}.length == 1
      ? startOf(first)
      : 1;
  bool get mixedStarts =>
      {for (final book in counted) startOf(book)}.length > 1;
  String get displayMode => one == null
      ? 'month'
      : _settings[first.id]!['display_mode'] as String? ?? 'month';

  /// 这笔账在选中的账本里。
  bool covers(LedgerEntity bill) => ids.contains(bill.scopeId);

  /// 这笔账算进上面那个数。转账这些本来就不算收支的不归它管。
  bool adds(LedgerEntity bill) =>
      adding.contains(bill.scopeId) && (counts?.call(bill) ?? true);

  /// 该写淡的一笔：本来算收支，却没算进上面那个数。
  bool faint(LedgerEntity bill) =>
      const {'income', 'expense', ..._receipts}.contains(bill.brief.billType) &&
      (!adds(bill) ||
          (bill.payload['flags'] as Map?)?['exclude_from_statistics'] == true);
  static const _receipts = {'refund', 'reimbursement'};

  /// 平时记的那本：账最多的，一样多时排在前面的。
  late final String _usual = () {
    final count = <String, int>{for (final book in books) book.id: 0};
    for (final bill in view.bills) {
      count.update(bill.scopeId, (n) => n + 1, ifAbsent: () => 1);
    }
    return books.reduce((a, b) => count[b.id]! > count[a.id]! ? b : a).id;
  }();

  /// 看几本账时，这一笔要不要写上是哪一本的；平时记的那本不写。
  String? place(LedgerEntity bill) => one != null || bill.scopeId == _usual
      ? null
      : view.find('book', bill.scopeId)?.name;

  // ---------------------------------------------------------------- 分类

  /// 类型、名字和上级名字都一样的分类合成一类，用第一本里的那个编号代表。
  late final Map<String, String> _same = () {
    if (counted.length < 2) return const <String, String>{};
    final all = {for (final c in view.allCategories) c.id: c};
    String? path(LedgerEntity category) {
      final names = <String>[];
      final seen = <String>{};
      for (LedgerEntity? at = category; at != null;) {
        if (!seen.add(at.id)) return null;
        names.add(at.name);
        final parent = at.brief.parent;
        if (parent == null) break;
        at = all[parent];
        if (at == null) return null;
      }
      return jsonEncode([category.payload['kind'], ...names.reversed]);
    }

    final first = <String, String>{}, same = <String, String>{};
    for (final book in counted) {
      for (final category in all.values) {
        if (category.scopeId != book.id) continue;
        final key = path(category);
        if (key == null) continue;
        same[category.id] = first.putIfAbsent(key, () => category.id);
      }
    }
    return same;
  }();

  /// 合起来以后，这个分类由哪个编号代表。
  String canonical(String category) => _same[category] ?? category;

  /// 一笔支出算在哪个顶层分类下。
  String root(String? category) {
    var at = category;
    for (var i = 0; at != null && i < 100; i++) {
      final parent = view.find('category', at)?.brief.parent;
      if (parent == null) return canonical(at);
      at = parent;
    }
    return at ?? uncategorizedReportCategory;
  }

  /// 合成 [category] 的那几个分类，各本账里的都在内。
  Set<String> alike(String category) => {
    category,
    for (final MapEntry(:key, :value) in _same.entries)
      if (value == category) key,
  };

  /// 从 [from] 换过来以后，原来挑的 [category] 现在是哪一类；没有了是 null。
  String? carry(String category, LedgerLens from) {
    if (category == uncategorizedReportCategory) return category;
    for (final id in from.alike(category)) {
      if (adding.contains(view.find('category', id)?.scopeId)) {
        return canonical(id);
      }
    }
    return null;
  }

  // ---------------------------------------------------------------- 时间

  ReportQuery query(String start, String endExclusive, {LedgerEntity? book}) =>
      ReportQuery(
        bookId: (book ?? first).id,
        reportCurrency: currency,
        reportScale: scale,
        startDate: start,
        endDateExclusive: endExclusive,
      );

  /// [book] 自己的那个月。
  ReportQuery monthOf(LedgerEntity book, String day) {
    final (start, end) = periodBounds(day, startOf(book));
    return query(start, end, book: book);
  }

  /// 看的是不是同样几本账、同一种钱、同一个人。记一笔或同步以后它不变，
  /// 所以点着的东西留着，曲线也不重走。
  late final Object look = (
    who,
    books.map((book) => book.id).join(' '),
    currency,
    monthStart,
    displayMode,
  );

  /// 要不要重新算。
  late final Object key = (
    look,
    counts == null ? null : basis,
    // Several books are put together by the names of their categories.
    one == null || counts != null ? view : null,
  );
}

/// 按 [LedgerLens] 读一次账本。页面只从这里取数，不自己把几本账加起来。
final class LensReading {
  LensReading(this.reading, this.lens);
  final LedgerReading reading;
  final LedgerLens lens;

  ReportQuery _of(LedgerEntity book, ReportQuery query) =>
      lens.query(query.startDate, query.endDateExclusive, book: book);

  /// 按顺序给出要的报表。请求里的分类是合起来以后的编号。
  ///
  /// 有的账本还没核对完时，先把其余的加起来，哪几本没算进来见 [missing]；
  /// 一本都算不出来才是不可用。
  List<ReportResult> reports(List<ReportRequest> requests) => [
    for (final (:query, :category) in requests) _report(query, category),
  ];

  ReportResult _report(ReportQuery query, String? category) {
    final counts = lens.counts;
    ReportResult read(LedgerEntity book) => reading.report(
      _of(book, query),
      categories: category == null ? null : lens.alike(category),
      counts: counts,
    );
    if (lens.counted.length == 1) {
      final report = read(lens.first);
      if (counts == null || category != null || !report.available) {
        return report;
      }
      return ReportResult.merged(query, [report], budget: _budget(query));
    }
    final parts = lens.counted.map(read).toList();
    final ready = [
      for (final part in parts)
        if (part.available) part,
    ];
    return ready.isEmpty
        ? ReportResult.unavailable(query, {
            for (final part in parts) ...part.issues,
          })
        : ReportResult.merged(query, ready, category: lens.canonical);
  }

  Map<String, Object?>? _budget(ReportQuery query) =>
      reading.report(_of(lens.first, query)).budget;

  /// 花销由哪几笔组成，加起来等于同一段时间的报表。分类已经换成合起来的编号。
  List<ReportExpense>? expenses(ReportQuery query) {
    final parts = <ReportExpense>[];
    var ready = false;
    for (final book in lens.counted) {
      final some = reading.expenses(_of(book, query), counts: lens.counts);
      if (some == null) continue;
      ready = true;
      parts.addAll(
        lens.counted.length == 1
            ? some
            : [
                for (final part in some)
                  (
                    bill: part.bill,
                    day: part.day,
                    category: lens.canonical(part.category),
                    minor: part.minor,
                    fee: part.fee,
                  ),
              ],
      );
    }
    return ready ? parts : null;
  }

  /// 哪几本还没核对完，合计里没有它们。
  List<LedgerEntity> missing(ReportQuery query) => [
    if (lens.counted.length > 1)
      for (final book in lens.counted)
        if (!reading.report(_of(book, query)).available) book,
  ];

  /// [day] 那个月每本账的预算，按各自的起始日算；没设预算或暂时算不出来的不在
  /// 里面。预算算整本账的花销，不管是谁付的。
  List<(LedgerEntity, ReportResult)> budgets(String day) => [
    for (final book in lens.counted)
      if (reading.report(lens.monthOf(book, day)) case final report
          when report.available && report.budget != null)
        (book, report),
  ];
}
