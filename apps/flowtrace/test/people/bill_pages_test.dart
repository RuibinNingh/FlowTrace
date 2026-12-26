import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/data/ledger/ledger_query.dart';
import 'package:flowtrace/data/people/bill_people.dart';
import 'package:flowtrace/data/people/people_source.dart';
import 'package:flowtrace/domain/search/bill_search.dart';
import 'package:flowtrace/features/search/search_page.dart';
import 'package:flowtrace/features/search/search_words.dart';
import 'package:flowtrace/features/statistics/statistics_page.dart';
import 'package:flowtrace/features/transactions/bill_batch_page.dart';
import 'package:flowtrace/features/transactions/bill_book_move_page.dart';
import 'package:flowtrace/features/transactions/bill_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/made_up_world.dart';
import 'people_support.dart';

final _now = DateTime.utc(2026, 12, 26, 4);

void main() {
  Future<PeopleBench> open(
    WidgetTester tester,
    Widget Function(PeopleBench) page, {
    Set<String>? features,
  }) async {
    tester.view
      ..physicalSize = const Size(390, 2600)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bench = (await tester.runAsync(
      () => PeopleBench.open(features: features),
    ))!;
    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: page(bench)),
    );
    await settle(tester);
    return bench;
  }

  Widget detail(PeopleBench bench, String note) => BillDetailPage(
    app: bench.app,
    space: bench.space,
    entityId: MadeUpWorld.bill(note),
  );

  test('“阿宁付、阿宁记、没写谁付”是查找条件，没有人员信息时只是普通的字', () async {
    final bench = await PeopleBench.open();
    addTearDown(bench.close);
    final view = await bench.view(), people = await bench.people();
    final words = searchVocabulary(view, null, now: _now, people: people);
    Set<String> found(String word) => {
      for (final bill in queryBills(
        view,
        filter: BillFilter(conditions: [recognizeSearchWord(word, words)!]),
        people: people,
      ).bills)
        bill.id,
    };
    Set<String> want(bool Function(BillPeople p, String id) test) => {
      for (final bill in view.bills)
        if (test(people, bill.id)) bill.id,
    };
    expect(recognizeSearchWord('阿宁付', words)!.kind, SearchConditionKind.payer);
    expect(
      recognizeSearchWord('阿宁记的', words)!.kind,
      SearchConditionKind.recorder,
    );
    expect(
      found('阿宁付'),
      want((p, id) => p.payer(view.find('bill', id)!)?.id == MadeUp.ning),
    );
    expect(found('阿宁付'), contains(MadeUpWorld.bill('餐桌')));
    expect(
      found('阿宁记'),
      want((p, id) => p.of(view.find('bill', id)!)?.recordedBy == MadeUp.ning),
    );
    expect(found('没写谁付'), contains(MadeUpWorld.bill('开关面板')));
    expect(found('没写谁付'), isNot(contains(MadeUpWorld.bill('餐桌'))));
    expect(found('妈妈付'), contains(MadeUpWorld.bill('洗碗机')));
    expect(recognizeSearchWord('陌生人付', words), isNull);
    expect(
      recognizeSearchWord('阿宁付', searchVocabulary(view, null, now: _now)),
      isNull,
    );
  });

  testWidgets('搜索页输入“阿宁付”，下面只剩阿宁付的', (tester) async {
    final bench = await open(
      tester,
      (bench) =>
          SearchPage(app: bench.app, space: bench.space, clock: () => _now),
    );
    expect(find.textContaining('谁付的'), findsWidgets);
    await tester.enterText(
      find.byKey(const Key('bill-search-keyword')),
      '阿宁付 ',
    );
    await settle(tester);
    expect(
      find.byKey(ValueKey('search-bill-${MadeUpWorld.bill('餐桌')}')),
      findsOneWidget,
    );
    expect(
      find.byKey(ValueKey('search-bill-${MadeUpWorld.bill('开关面板')}')),
      findsNothing,
    );
    await close(tester, bench);
  });

  testWidgets('别人管的账：写明谁付谁记，没有删除，也写明归谁管', (tester) async {
    final bench = await open(tester, (bench) => detail(bench, '餐桌'));
    expect(find.text('谁付的'), findsOneWidget);
    expect(find.text('谁记的'), findsOneWidget);
    expect(find.textContaining('这笔归阿宁管'), findsOneWidget);
    expect(find.byKey(const Key('bill-detail-edit')), findsNothing);
    expect(find.byKey(const Key('bill-detail-delete')), findsNothing);
    expect(find.byKey(const Key('bill-detail-metadata')), findsNothing);
    await close(tester, bench);
  });

  testWidgets('记成我付的，在详情里点“不是我付的”后就写成没写', (tester) async {
    final bench = await open(tester, (bench) => detail(bench, '窗帘'));
    await tester.tap(find.byKey(const Key('bill-detail-wrong')));
    await settle(tester);
    final people = (await tester.runAsync(bench.people))!;
    expect(
      people.of(PeopleBench.bill(people.view, '窗帘'))!.payer?.member,
      isNull,
    );
    expect(find.text('没写'), findsOneWidget);
    expect(find.byKey(const Key('bill-detail-wrong')), findsNothing);
    await close(tester, bench);
  });

  testWidgets('只有自己的账本，详情和以前一样', (tester) async {
    final bench = await open(tester, (bench) => detail(bench, '房租'));
    expect(find.text('谁付的'), findsNothing);
    expect(find.byKey(const Key('bill-detail-edit')), findsOneWidget);
    await close(tester, bench);
  });

  testWidgets('批量和移动都写明跳过几笔，全归别人管时不能按', (tester) async {
    final mixed = {
      MadeUpWorld.bill('餐桌'),
      MadeUpWorld.bill('木工'),
      MadeUpWorld.bill('灯具'),
    };
    final bench = await open(
      tester,
      (bench) => BillBatchPage(app: bench.app, space: bench.space, ids: mixed),
    );
    expect(find.text('有 2 笔归别人管，会跳过。'), findsOneWidget);
    Future<void> show(Widget page) async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: page));
      await settle(tester);
    }

    await show(
      BillBatchPage(
        app: bench.app,
        space: bench.space,
        ids: {MadeUpWorld.bill('餐桌')},
      ),
    );
    expect(find.text('这些都归别人管，不能这样改。'), findsOneWidget);
    await show(
      BillBookMovePage(app: bench.app, space: bench.space, ids: mixed),
    );
    expect(find.text('有 2 笔归别人管，会跳过。'), findsOneWidget);
    await show(
      BillBookMovePage(
        app: bench.app,
        space: bench.space,
        ids: {MadeUpWorld.bill('餐桌')},
      ),
    );
    expect(find.text('这些账都归别人管，不能移走。'), findsOneWidget);
    await close(tester, bench);
  });

  testWidgets('统计里单独列出别人替我付的，服务器不记谁付的时没有', (tester) async {
    Widget page(PeopleBench bench) =>
        StatisticsPage(app: bench.app, space: bench.space, clock: () => _now);
    final bench = await open(tester, page);
    expect(find.byKey(const Key('stats-given')), findsOneWidget);
    expect(find.textContaining('羽绒服', findRichText: true), findsOneWidget);
    await close(tester, bench);
    final without = await open(tester, page, features: {PeopleFeature.people});
    expect(find.byKey(const Key('stats-given')), findsNothing);
    await close(tester, without);
  });
}
