import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/data/ledger/ledger_models.dart';
import 'package:flowtrace/data/people/people_source.dart';
import 'package:flowtrace/domain/attribution/attribution.dart';
import 'package:flowtrace/features/entry/entry_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/made_up_world.dart';
import 'people_support.dart';

void main() {
  Future<PeopleBench> open(
    WidgetTester tester,
    String book, {
    Set<String>? features,
    String? editing,
  }) async {
    tester.view
      ..physicalSize = const Size(390, 1100)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bench = (await tester.runAsync(
      () => PeopleBench.open(features: features),
    ))!;
    final view = (await tester.runAsync(bench.view))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => EntryPage(
                  app: bench.app,
                  space: bench.space,
                  bookId: book,
                  existing: editing == null
                      ? null
                      : PeopleBench.bill(view, editing),
                  initialBusinessDate: '2026-12-26',
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    return bench;
  }

  Finder payer(String id) => find.byKey(ValueKey('entry-payer-$id'));

  Future<LedgerEntity> save(WidgetTester tester, PeopleBench bench) async {
    final before = {
      for (final bill in (await tester.runAsync(bench.view))!.bills) bill.id,
    };
    for (final key in ['1', '2']) {
      await tester.tap(find.byKey(Key('entry-key-$key')));
    }
    await tester.pump();
    await tester.tap(find.byKey(const Key('entry-key-保存')));
    await settle(tester);
    return (await tester.runAsync(
      bench.view,
    ))!.bills.singleWhere((bill) => !before.contains(bill.id));
  }

  testWidgets('一起记的账本：默认写我付，换成阿宁就不动我的账户', (tester) async {
    final bench = await open(tester, MadeUp.deco);
    expect(payer(MadeUp.me), findsOneWidget);
    await tester.tap(payer(MadeUp.ning));
    await settle(tester);
    expect(find.text('阿宁自己补'), findsOneWidget);
    expect(find.textContaining('算到阿宁名下'), findsOneWidget);
    final bill = await save(tester, bench);
    expect(Payer.tryParse(bill.payload['payer']), Payer.member(MadeUp.ning));
    expect(bill.editablePayload!['account_id'], isNull);
    final people = (await tester.runAsync(bench.people))!;
    expect(people.counts(people.view.find('bill', bill.id)!), isFalse);
    await close(tester, bench);
  });

  testWidgets('自己的账本：妈妈替我付，不计入收支和预算；换回我就恢复', (tester) async {
    final bench = await open(tester, MadeUp.home);
    await tester.tap(payer(MadeUp.mom));
    await settle(tester);
    expect(find.textContaining('妈妈替你付的，不算你花的'), findsOneWidget);
    await tester.tap(payer(MadeUp.me));
    await settle(tester);
    expect(find.textContaining('不算你花的'), findsNothing);
    await tester.tap(payer(MadeUp.mom));
    await settle(tester);
    final bill = await save(tester, bench);
    expect(Payer.tryParse(bill.payload['payer']), Payer.person(MadeUp.mom));
    expect(bill.payload['flags'], {
      'exclude_from_statistics': true,
      'exclude_from_budget': true,
    });
    await close(tester, bench);
  });

  testWidgets('以后要还：付款人还是我，从新建的“欠妈妈”账户出', (tester) async {
    final bench = await open(tester, MadeUp.home);
    await tester.tap(payer(MadeUp.mom));
    await settle(tester);
    await tester.tap(find.byKey(const Key('entry-account')));
    await settle(tester);
    expect(find.text('欠妈妈'), findsOneWidget);
    final bill = await save(tester, bench);
    final view = (await tester.runAsync(bench.view))!;
    final account = view.find(
      'account',
      bill.editablePayload!['account_id']! as String,
    )!;
    expect(account.name, '欠妈妈');
    expect(account.payload['kind'], 'loan_payable');
    expect(Payer.tryParse(bill.payload['payer']), Payer.member(MadeUp.me));
    expect((bill.payload['flags']! as Map)['exclude_from_statistics'], isFalse);
    await close(tester, bench);
  });

  testWidgets('没有这个人就写个名字；断网时说明原因', (tester) async {
    final bench = await open(tester, MadeUp.home);
    await tester.tap(find.byKey(const Key('entry-payer-more')));
    await settle(tester);
    bench.source.offline = true;
    final name = find.byKey(const Key('entry-person-name'));
    await tester.ensureVisible(name);
    await tester.enterText(name, '外婆');
    await tester.pump();
    await tester.tap(find.byKey(const Key('entry-person-create')));
    await settle(tester);
    expect(find.textContaining('没有网络'), findsOneWidget);
    bench.source.offline = false;
    await tester.tap(find.byKey(const Key('entry-person-create')));
    await settle(tester);
    expect(bench.app.people.persons.map((p) => p.name), contains('外婆'));
    expect(find.textContaining('外婆替你付的'), findsOneWidget);
    await close(tester, bench);
  });

  testWidgets('换到没有这个人的账本，付款人回到我', (tester) async {
    final bench = await open(tester, MadeUp.deco);
    await tester.tap(payer(MadeUp.ning));
    await settle(tester);
    await tester.tap(find.byKey(const Key('entry-book')));
    await settle(tester);
    await tester.tap(find.byKey(ValueKey('entry-pick-book-${MadeUp.home}')));
    await settle(tester);
    expect(payer(MadeUp.ning), findsNothing);
    final bill = await save(tester, bench);
    expect(Payer.tryParse(bill.payload['payer']), Payer.member(MadeUp.me));
    await close(tester, bench);
  });

  testWidgets('服务器不记谁付的时，没有这一格，也不发送这个字段', (tester) async {
    final bench = await open(
      tester,
      MadeUp.deco,
      features: {PeopleFeature.people},
    );
    expect(find.byKey(const Key('entry-payer')), findsNothing);
    final bill = await save(tester, bench);
    expect(bill.payload.containsKey('payer'), isFalse);
    await close(tester, bench);
  });
}
