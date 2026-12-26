import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/data/people/people_models.dart';
import 'package:flowtrace/data/people/people_source.dart';
import 'package:flowtrace/features/people/news_page.dart';
import 'package:flowtrace/features/people/people_page.dart';
import 'package:flowtrace/features/transactions/bill_detail_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/made_up_world.dart';
import 'people_support.dart';

DateTime _now() => DateTime.utc(2026, 12, 26, 4);

void main() {
  Future<PeopleBench> open(
    WidgetTester tester,
    Widget Function(PeopleBench bench) page, {
    Size size = const Size(390, 2400),
    double text = 1,
    Set<String>? features,
    void Function(PeopleBench bench)? before,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bench = (await tester.runAsync(
      () => PeopleBench.open(features: features),
    ))!;
    before?.call(bench);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(text)),
          child: child!,
        ),
        home: page(bench),
      ),
    );
    await settle(tester);
    return bench;
  }

  Widget news(PeopleBench bench, [String? book]) => NewsPage(
    app: bench.app,
    space: bench.space,
    bookId: book ?? MadeUp.deco,
    clock: _now,
  );

  for (final (size, text) in const [
    (Size(360, 2600), 1.0),
    (Size(360, 3600), 1.6),
    (Size(1280, 1600), 1.0),
  ]) {
    testWidgets('最近变动写成人话（${size.width}，$text 倍字）', (tester) async {
      final bench = await open(tester, news, size: size, text: text);
      expect(find.text('今天'), findsOneWidget);
      expect(find.text('昨天'), findsOneWidget);
      expect(find.text('阿宁改了「餐桌」'), findsOneWidget);
      expect(
        find.textContaining('1,180.00 改成 1,280.00，备注原来是“桌子”'),
        findsOneWidget,
      );
      expect(find.text('阿宁认了「水管电线」是自己付的'), findsOneWidget);
      expect(find.text('我让 AI 记了「五金件」'), findsOneWidget);
      expect(find.text('阿宁改了分类「材料」'), findsOneWidget);
      expect(find.text('阿宁来一起记了'), findsNothing);
      await tester.tap(find.byKey(const Key('news-more')));
      await settle(tester);
      expect(find.text('阿宁导入了 46 笔账'), findsOneWidget);
      expect(find.text('阿宁记了一笔账'), findsOneWidget);
      expect(find.text('阿宁来一起记了'), findsOneWidget);
      expect(find.byKey(const Key('news-more')), findsNothing);
      expect(tester.takeException(), isNull);
      await close(tester, bench);
    });
  }

  testWidgets('误删的能找回来一次，还在的账点得开', (tester) async {
    final bench = await open(tester, news);
    await tester.tap(find.text('找回来'));
    await settle(tester);
    expect(find.text('我找回了「窗帘挂钩」'), findsOneWidget);
    expect(find.text('找回来'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
    await tester.tap(find.text('阿宁改了「餐桌」'));
    await settle(tester);
    expect(find.byType(BillDetailPage), findsOneWidget);
    await close(tester, bench);
  });

  testWidgets('藏起金额时，改动里的数字也看不到', (tester) async {
    final bench = await open(tester, news);
    await tester.runAsync(
      () => bench.app.preferences.update(
        bench.app.preferences.value.copyWith(hideAmounts: true),
      ),
    );
    await settle(tester);
    expect(find.textContaining('改了金额'), findsOneWidget);
    expect(find.textContaining('1,280'), findsNothing);
    await close(tester, bench);
  });

  testWidgets('没联网时说清楚，不当成没有变动', (tester) async {
    final bench = await open(
      tester,
      news,
      before: (bench) => bench.source.offline = true,
    );
    expect(find.text('暂时看不到'), findsOneWidget);
    bench.source.offline = false;
    await tester.tap(find.text('再试一次'));
    await settle(tester);
    expect(find.text('阿宁改了「餐桌」'), findsOneWidget);
    await close(tester, bench);
  });

  for (final able in [true, false]) {
    testWidgets('服务器${able ? '会' : '不会'}时，入口${able ? '在' : '不在'}', (
      tester,
    ) async {
      final bench = await open(
        tester,
        (bench) => peopleView(
          app: bench.app,
          space: bench.space,
          bookId: MadeUp.deco,
          clock: _now,
        ),
        features: able
            ? {...everyFeature, PeopleFeature.activity}
            : everyFeature,
      );
      final entry = find.byKey(const Key('people-news'));
      expect(entry, able ? findsOneWidget : findsNothing);
      if (able) {
        await tester.ensureVisible(entry);
        await tester.tap(entry);
        await settle(tester);
        expect(find.byType(NewsPage), findsOneWidget);
      }
      await close(tester, bench);
    });
  }

  test('不认识的变动也读得过去', () {
    final one = BookNews.fromJson({
      'seq': 1,
      'at': '2026-12-26T04:00:00Z',
      'actor_id': null,
      'kind': 'goal.added',
      'entity_id': null,
      'data': <String, Object?>{},
      'can_restore': false,
    });
    expect(one.kind, 'goal.added');
  });
}
