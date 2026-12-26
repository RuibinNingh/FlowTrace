import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/data/people/people_source.dart';
import 'package:flowtrace/features/home/home_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/made_up_world.dart';
import 'people_support.dart';

void main() {
  Future<PeopleBench> open(
    WidgetTester tester, {
    Set<String>? features,
    Size size = const Size(390, 2600),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bench = (await tester.runAsync(
      () => PeopleBench.open(features: features),
    ))!;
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
    return bench;
  }

  testWidgets('流水写明谁付的，能在“我付的、所有人”之间换', (tester) async {
    final bench = await open(tester);
    expect(find.byKey(const Key('lens-who')), findsOneWidget);
    expect(find.textContaining('阿宁付', findRichText: true), findsWidgets);
    String figure() =>
        tester.widget<Text>(find.byKey(const Key('home-expense'))).data!;
    final mine = figure();
    await tester.tap(find.byKey(const Key('lens-who-all')));
    await settle(tester);
    expect(bench.app.lens.everyone, isTrue);
    expect(figure(), isNot(mine));
    await close(tester, bench);
  });

  testWidgets('记成我付的：点“没错”和“不是我付的”都写进账本，提醒随着变少', (tester) async {
    final bench = await open(tester);
    final before = (await tester.runAsync(
      bench.people,
    ))!.claims.where((bill) => bill.scopeId == MadeUp.deco).toList();
    expect(before, isNotEmpty);
    await tester.tap(find.byKey(const Key('home-claimed')));
    await settle(tester);
    final first = before.first.id;
    await tester.ensureVisible(find.byKey(ValueKey('claimed-yes-$first')));
    await tester.tap(find.byKey(ValueKey('claimed-yes-$first')));
    await settle(tester);
    final after = (await tester.runAsync(bench.people))!;
    expect(after.claims.map((bill) => bill.id), isNot(contains(first)));
    expect(after.of(after.view.find('bill', first)!)!.confirmed, isTrue);
    await close(tester, bench);
  });

  testWidgets('第一次有人替我记：答应以后算到我名下，提醒收起', (tester) async {
    final bench = await open(tester);
    final ask = find.byKey(ValueKey('home-proxy-${MadeUp.flat}'));
    expect(ask, findsOneWidget);
    await tester.tap(ask);
    await settle(tester);
    final yes = find.byKey(ValueKey('proxy-yes-${MadeUp.flat}'));
    await tester.ensureVisible(yes);
    await tester.tap(yes);
    await settle(tester);
    expect(
      bench.app.people.book(MadeUp.flat)!.member(MadeUp.me)!.consent,
      'on',
    );
    expect(ask, findsNothing);
    await close(tester, bench);
  });

  testWidgets('断网时答不了，写明原因，提醒还在', (tester) async {
    final bench = await open(tester);
    bench.source.offline = true;
    await tester.tap(find.byKey(ValueKey('home-proxy-${MadeUp.flat}')));
    await settle(tester);
    final no = find.byKey(ValueKey('proxy-no-${MadeUp.flat}'));
    await tester.ensureVisible(no);
    await tester.tap(no);
    await settle(tester);
    expect(find.textContaining('没有网络'), findsOneWidget);
    expect(no, findsOneWidget);
    await close(tester, bench);
  });

  testWidgets('服务器不记谁付的时，什么都不多出来', (tester) async {
    final bench = await open(tester, features: {PeopleFeature.people});
    expect(find.byKey(const Key('lens-who')), findsNothing);
    expect(find.byKey(const Key('home-claimed')), findsNothing);
    expect(find.textContaining('阿宁付', findRichText: true), findsNothing);
    await close(tester, bench);
  });
}
