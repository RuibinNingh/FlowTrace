import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/data/ledger/ledger_lens.dart';
import 'package:flowtrace/data/ledger/ledger_reporting.dart';
import 'package:flowtrace/features/home/home_page.dart';
import 'package:flowtrace/features/transactions/bill_batch_page.dart';
import 'package:flowtrace/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/made_up_world.dart';
import 'people_support.dart';

/// [count] 笔账，照着假数据里已有的几笔复制，五本账都分到。
Future<void> _fill(PeopleBench bench, int count) async {
  final db = bench.app.database;
  Future<void> copy(String table, String columns) => db.customStatement(
    '''
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < ?1),
  some AS (
    SELECT row_number() OVER (ORDER BY entity_id) - 1 AS k, count(*) OVER () AS c, *
    FROM $table WHERE entity_type = 'bill' AND scope_id <> ?2
      AND entity_id NOT IN (
        SELECT entity_id FROM server_shadows WHERE scope_id = ?2)
  )
INSERT INTO $table (entity_id, $columns)
SELECT printf('dddddddd-0000-4000-8000-%012d', i), $columns
FROM n JOIN some ON k = i % c''',
    [count, bench.space.userId],
  );
  await copy(
    'local_entities',
    'space_id, scope_id, entity_type, data_json, server_revision, deleted, updated_at',
  );
  await copy(
    'server_shadows',
    'space_id, scope_id, entity_type, revision, data_json, deleted',
  );
}

void main() {
  testWidgets('流水上去掉一本账，合计立刻变；加回来又是原样', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bench = (await tester.runAsync(PeopleBench.open))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: HomePage(
          app: bench.app,
          space: bench.space,
          clock: () => DateTime.utc(2026, 12, 26, 4),
        ),
      ),
    );
    await settle(tester);
    String figure() =>
        tester.widget<Text>(find.byKey(const Key('home-expense'))).data!;
    final all = figure();
    await tester.tap(find.byKey(const Key('shell-book')));
    await settle(tester);
    final deco = find.byKey(ValueKey('book-tick-${MadeUp.books['deco']}'));
    await tester.tap(deco);
    await settle(tester);
    expect(bench.app.lens.shows(MadeUp.books['deco']!), isFalse);
    expect(figure(), isNot(all));
    await tester.tap(deco);
    await settle(tester);
    expect(figure(), all);
    await close(tester, bench);
  });

  testWidgets('只能改备注的账：能批量改备注，没有日期，也删不掉', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bench = (await tester.runAsync(PeopleBench.open))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: BillBatchPage(
          app: bench.app,
          space: bench.space,
          ids: {MadeUpWorld.bill('水管电线')},
        ),
      ),
    );
    await settle(tester);
    bool can() =>
        tester
            .widget<FtButton>(find.byKey(const Key('preview-bill-batch')))
            .onPressed !=
        null;
    expect(find.text('备注'), findsOneWidget);
    expect(find.text('日期与时间'), findsNothing);
    expect(find.byKey(const Key('batch-skipped')), findsNothing);
    expect(can(), isTrue);
    await tester.tap(find.text('删除'));
    await settle(tester);
    expect(find.text('这些都归别人管，不能这样改。'), findsOneWidget);
    expect(can(), isFalse);
    await close(tester, bench);
  });

  /// 只防止退回到每次切换都重读一遍，不是发布目标。
  test('五本账五万笔，换看哪几本不用等', () async {
    final bench = await PeopleBench.open();
    addTearDown(bench.close);
    await _fill(bench, 50000);
    final watch = Stopwatch()..start();
    int lap() {
      final now = watch.elapsedMilliseconds;
      watch.reset();
      return now;
    }

    final view = await bench.view();
    final read = lap();
    final reading = await LedgerReportingService(
      bench.app.repository,
    ).watchReading(bench.space).first;
    final books = lap();
    expect(view.bills.length, greaterThan(50000));
    final times = <int>[];
    final sums = <BigInt>[];
    for (final book in [null, ...MadeUp.books.values]) {
      if (book != null && !view.books.any((one) => one.id == book)) continue;
      if (book != null) await bench.app.lens.toggle(view, book);
      final lens = bench.app.lens.of(view)!;
      final reports = LensReading(reading, lens).reports([
        for (final (from, to) in const [
          ('2026-12-01', '2027-01-01'),
          ('2026-11-01', '2026-12-01'),
        ])
          (query: lens.query(from, to), category: null),
      ]);
      times.add(lap());
      sums.add(reports.first.totals!.expense.minor);
      if (book != null) await bench.app.lens.toggle(view, book);
      lap();
    }
    // ignore: avoid_print
    print(
      '读账 $read ms，读报表 $books ms，第一次 ${times.first} ms，之后每次 ${times.skip(1).toList()} ms',
    );
    expect(sums.toSet().length, greaterThan(1));
    // Compared with each other, so that a busy computer does not matter.
    final later = times.skip(1).toList()..sort();
    expect(later[later.length ~/ 2], lessThan(times.first ~/ 2));
  }, timeout: const Timeout(Duration(minutes: 3)));
}
