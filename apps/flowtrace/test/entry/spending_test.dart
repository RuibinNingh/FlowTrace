import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/data/ledger/ledger_lens.dart';
import 'package:flowtrace/data/ledger/ledger_reporting.dart';
import 'package:flowtrace/data/sync/sync_store.dart';
import 'package:flowtrace/features/statistics/spending.dart';
import 'package:flutter_test/flutter_test.dart';

import 'entry_page_test.dart' show setupApp, bookId, categoryId;

Spend _spend(
  String name,
  int minor, {
  String root = 'food',
  String day = '2026-12-01',
  String? bill,
}) => Spend(
  bill: bill ?? '$root-$name-$day-$minor',
  day: day,
  category: root,
  root: root,
  name: name,
  minor: BigInt.from(minor),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('同名的几笔是一样东西；不同类里的同名不是', () {
    final things = thingsOf([
      _spend('午饭', 2600, day: '2026-12-02'),
      _spend('午饭', 2400, day: '2026-12-08'),
      _spend('午饭', 9900, root: 'gift', day: '2026-12-08'),
    ]);
    expect(things, hasLength(2));
    expect((things.first.times, things.first.minor), (2, BigInt.from(5000)));
    expect(things.first.days, {'2026-12-02', '2026-12-08'});
    expect(things.last.key, ('gift', '午饭'));
  });

  test('每一类的差加起来等于总数的差', () {
    final was = [
      _spend('午饭', 2600),
      _spend('外套', 38900, root: 'buy'),
      _spend('牙科', 12000, root: 'health'),
    ];
    final now = [
      _spend('午饭', 2700),
      _spend('火锅', 18600),
      _spend('外套', 38900, root: 'buy', day: '2026-12-09'),
    ];
    final gaps = gapsOf(was, now);
    expect(
      gaps.fold(BigInt.zero, (sum, gap) => sum + gap.by),
      sumOf(now) - sumOf(was),
    );
    expect([for (final gap in gaps) gap.id], ['food', 'buy', 'health']);
    // The larger cause first, and only those that go the same way.
    expect(causesOf(gaps.first, was, now), ['火锅', '午饭']);
    expect(causesOf(gaps.last, was, now), ['牙科']);
  });

  test('周几的平均按这段时间里有几个那一天来除', () {
    // Ten days from a Tuesday: two of Tue, Wed and Thu, one of the others.
    final mean = meanByWeekday(
      [
        _spend('a', 1000, day: '2026-12-01'),
        _spend('b', 500, day: '2026-12-08'),
        _spend('c', 900, day: '2026-12-05'),
        // Dated ahead: that day has not been counted either.
        _spend('d', 7000, day: '2026-12-15'),
      ],
      '2026-12-01',
      10,
    );
    expect(mean[1], BigInt.from(750));
    expect(mean[5], BigInt.from(900));
    expect(mean[0], BigInt.zero);
    expect(
      meanByWeekday([_spend('d', 7000)], '2026-12-01', 0),
      everyElement(BigInt.zero),
    );
  });

  test('读出来的名字、大类和总数都和报表一致，每月固定的认得出', () async {
    final AppController app = await setupApp();
    addTearDown(app.database.close);
    await SyncStore(app.repository).configure(
      app.space!,
      'fa000000-0000-4000-8000-000000000090',
      'fa000000-0000-4000-8000-000000000091',
    );
    const sub = 'fa000000-0000-4000-8000-0000000000c1';
    await app.ledger.save(
      app.space!,
      entityType: 'category',
      scopeId: bookId,
      entityId: sub,
      payload: {
        'name': '咖啡',
        'kind': 'expense',
        'parent_id': categoryId,
        'icon': 'food',
        'sort_order': 1,
      },
    );
    var n = 0;
    Future<String> add(
      String day,
      String minor, {
      String note = '',
      String? category = categoryId,
    }) async {
      final id =
          'bb000000-0000-4000-8000-0000000002${(n++).toString().padLeft(2, '0')}';
      await app.ledger.save(
        app.space!,
        entityType: 'bill',
        entityId: id,
        scopeId: bookId,
        payload: {
          'book_id': bookId,
          'bill_type': 'expense',
          'money': {
            'currency': 'CNY',
            'currency_scale': 2,
            'amount_minor': minor,
          },
          'business_date': day,
          'business_timezone': 'Asia/Shanghai',
          'category_id': category,
          'note': note,
        },
      );
      return id;
    }

    final rent = [
      await add('2026-10-01', '280000', note: '房租'),
      await add('2026-11-01', '280000', note: '房租'),
    ];
    // The same price twice in one month is a habit, not a monthly bill.
    await add('2026-11-03', '6000', note: '健身');
    await add('2026-11-10', '6000', note: '健身');
    await add('2026-11-05', '1800', category: sub);
    await add('2026-11-06', '4200', note: '\n火锅\n和同事', category: sub);
    await add('2026-11-07', '900', category: null);

    final query = ReportQuery(
      bookId: bookId,
      reportCurrency: 'CNY',
      reportScale: 2,
      startDate: '2026-11-01',
      endDateExclusive: '2026-12-01',
    );
    final reading = await LedgerReportingService(
      app.repository,
    ).watchReading(app.space!).first;
    final view = await app.ledger.read(app.space!);
    final lens = LedgerLens.single(view, view.find('book', bookId)!);
    final spends = readSpending(lens, reading.expenses(query));
    final report = reading.reports([(query: query, category: null)]).single;
    expect(sumOf(spends), report.totals!.expense.minor);
    expect(
      [for (final spend in spends) spend.name],
      ['房租', '健身', '咖啡', '火锅', '未分类', '健身'],
    );
    expect({for (final spend in spends) spend.root}, hasLength(2));
    expect(monthlyBills(lens, query), rent.toSet());
  });
}
