import 'package:flutter_test/flutter_test.dart';

import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/data/ledger/ledger_lens.dart';
import 'package:flowtrace/data/ledger/ledger_models.dart';
import 'package:flowtrace/data/ledger/ledger_reporting.dart';
import 'package:flowtrace/data/ledger/lens_controller.dart';
import 'package:flowtrace/data/sync/sync_store.dart';

import '../entry/entry_page_test.dart' show bookId, categoryId, setupApp;

String _id(int n) => 'cc000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';
final deco = _id(1), kyoto = _id(2);

Map<String, Object?> money(int minor, [String currency = 'CNY']) => {
  'currency': currency,
  'currency_scale': currency == 'JPY' ? 0 : 2,
  'amount_minor': '$minor',
};

/// 三本账：原来那本、同样有「餐饮」的装修、日元的京都。
Future<AppController> books() async {
  final app = await setupApp();
  addTearDown(() async {
    app.dispose();
    await app.database.close();
  });
  final space = app.space!;
  await SyncStore(app.repository).configure(
    space,
    'fa000000-0000-4000-8000-000000000070',
    'fa000000-0000-4000-8000-000000000071',
  );
  Future<void> save(
    String type,
    String id,
    String scope,
    Map<String, Object?> payload,
  ) => app.ledger.save(
    space,
    entityType: type,
    entityId: id,
    scopeId: scope,
    payload: payload,
  );
  for (final (id, name, currency) in [
    (deco, '装修', 'CNY'),
    (kyoto, '京都', 'JPY'),
  ]) {
    await save('book', id, space.userId, {
      'name': name,
      'currency': currency,
      'timezone': 'Asia/Shanghai',
      'month_start_day': 1,
    });
  }
  final food = (await app.ledger.read(space)).find('category', categoryId)!;
  for (final (id, scope, name, parent) in [
    (_id(11), deco, food.name, null),
    (_id(12), deco, '午餐', _id(11)),
    (_id(13), bookId, '午餐', categoryId),
    (_id(14), deco, '材料', null),
    (_id(15), kyoto, food.name, null),
  ]) {
    await save('category', id, scope, {
      'name': name,
      'kind': 'expense',
      'parent_id': parent,
      'icon': 'food',
      'sort_order': 1,
    });
  }
  Future<void> bill(
    int n,
    String book,
    String day,
    int minor,
    String? category, {
    String currency = 'CNY',
    String type = 'expense',
  }) => save('bill', _id(100 + n), book, {
    'bill_type': type,
    'book_id': book,
    'category_id': category,
    'money': money(minor, currency),
    'business_date': day,
    'business_timezone': 'Asia/Shanghai',
    'note': '第$n笔',
  });
  await bill(1, bookId, '2026-11-02', 1000, categoryId);
  await bill(2, bookId, '2026-11-03', 250, _id(13));
  await bill(3, bookId, '2026-11-03', 5000, null, type: 'income');
  await bill(4, deco, '2026-11-03', 700, _id(12));
  await bill(5, deco, '2026-11-20', 30000, _id(14));
  await bill(6, kyoto, '2026-11-04', 8600, _id(15), currency: 'JPY');
  for (final (n, book, limit) in [(1, bookId, 9000), (2, deco, 50000)]) {
    await save('budget', _id(200 + n), book, {
      'period_start': '2026-11-01',
      'period_end_exclusive': '2026-12-01',
      'total': money(limit),
      'categories': <Object?>[],
      'carry_forward': false,
    });
  }
  return app;
}

void main() {
  late AppController app;
  late LedgerView view;
  late LedgerReading reading;
  LedgerLens lens(
    List<String> ids, {
    String? currency,
    bool Function(LedgerEntity)? counts,
  }) => LedgerLens(
    view,
    books: [for (final id in ids) view.find('book', id)!],
    currency: currency,
    counts: counts,
  );
  ReportResult month(LedgerLens lens, [String? category]) =>
      LensReading(reading, lens).reports([
        (query: lens.query('2026-11-01', '2026-12-01'), category: category),
      ]).single;
  BigInt spent(ReportResult report) => report.totals!.expense.minor;

  setUp(() async {
    app = await books();
    view = await app.ledger.read(app.space!);
    reading = await LedgerReportingService(
      app.repository,
    ).watchReading(app.space!).first;
  });

  test('只看一本时，和那本账自己的报表一字不差', () {
    final one = lens([bookId]);
    final own = reading.reports([
      (query: one.query('2026-11-01', '2026-12-01'), category: null),
    ]).single;
    expect(month(one).toJson(), own.toJson());
    expect(month(one).budget, isNotNull);
  });

  test('看两本等于分别看再相加，去掉一本又回到原样', () {
    final both = lens([bookId, deco]), report = month(both);
    expect(
      spent(report),
      spent(month(lens([bookId]))) + spent(month(lens([deco]))),
    );
    expect(spent(report), BigInt.from(31950));
    expect(report.totals!.income.minor, BigInt.from(5000));
    expect(report.calendar!['2026-11-03']!.expense.minor, BigInt.from(950));
    expect(report.budget, isNull, reason: '预算是一本一本的');
    final parts = LensReading(
      reading,
      both,
    ).expenses(both.query('2026-11-01', '2026-12-01'))!;
    expect(
      parts.fold(BigInt.zero, (sum, part) => sum + part.minor),
      spent(report),
    );
    expect(month(lens([bookId])).toJson(), month(lens([bookId])).toJson());
  });

  test('同名分类合成一类，不同名的各是各的', () {
    final both = lens([bookId, deco]), report = month(both);
    final rollup = report.categoryExpenseRollupMinor!;
    expect(rollup[categoryId], '1950');
    expect(rollup[_id(14)], '30000');
    expect(rollup.containsKey(_id(11)), isFalse);
    expect(both.root(_id(12)), categoryId);
    expect(both.canonical(_id(12)), _id(13), reason: '下级也按上级名字对上');
    expect(both.alike(categoryId), {categoryId, _id(11)});
    expect(spent(month(both, categoryId)), BigInt.from(1950));
    expect(spent(month(both, _id(14))), BigInt.from(30000));
    expect(lens([deco]).root(_id(12)), _id(11), reason: '只看一本时不合');
  });

  test('不同的钱不相加，一次只看一种', () {
    final all = lens([kyoto, bookId, deco]);
    expect(all.currencies, ['CNY', 'JPY'], reason: '账本多的那种在前');
    expect(spent(month(all)), BigInt.from(31950));
    final yen = lens([kyoto, bookId, deco], currency: 'JPY');
    expect(spent(month(yen)), BigInt.from(8600));
    expect(yen.counted.single.id, kyoto);
    expect(yen.ids, hasLength(3), reason: '流水仍列出全部');
  });

  test('只算一部分账时，合计变，预算不变', () {
    bool mine(LedgerEntity bill) => bill.payload['note'] != '第1笔';
    final one = lens([bookId], counts: mine), report = month(one);
    expect(spent(report), BigInt.from(250));
    expect(report.budget!['spent_minor'], '1250');
    expect(
      spent(month(lens([bookId, deco], counts: mine))),
      BigInt.from(30950),
    );
  });

  test('每本账各剩多少', () {
    final all = lens([bookId, deco, kyoto]);
    final left = LensReading(reading, all).budgets('2026-11-20');
    expect(
      [for (final (book, r) in left) (book.id, r.budget!['remaining_minor'])],
      [(bookId, '7750'), (deco, '19300')],
    );
  });

  test('选择存的是没选上的，新账本自动算进来，最后一本去不掉', () async {
    final chooser = app.lens, space = app.space!;
    await chooser.load(space);
    expect(chooser.of(view)!.books, hasLength(3), reason: '默认全选');
    expect(await chooser.toggle(view, kyoto), isTrue);
    expect(chooser.of(view)!.ids, {bookId, deco});
    await app.ledger.save(
      space,
      entityType: 'book',
      entityId: _id(3),
      scopeId: space.userId,
      payload: {
        'name': '新账本',
        'currency': 'CNY',
        'timezone': 'Asia/Shanghai',
        'month_start_day': 15,
      },
    );
    view = await app.ledger.read(space);
    expect(chooser.of(view)!.ids, {bookId, deco, _id(3)});
    expect(chooser.of(view)!.monthStart, 1, reason: '起始日不一样就按自然月');
    await chooser.only(view, _id(3));
    expect(chooser.of(view)!.monthStart, 15);
    expect(await chooser.toggle(view, _id(3)), isFalse);

    final again = LensController(app.repository);
    await again.load(space);
    expect(again.of(view)!.ids, {_id(3)}, reason: '重新打开还是这样');
    await again.all();
    expect(again.of(view)!.books, hasLength(4));
  });
}
