import 'dart:ui' as ui;

import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/data/ledger/ledger_lens.dart';
import 'package:flowtrace/data/ledger/ledger_reporting.dart';
import 'package:flowtrace/data/people/book_shares.dart';
import 'package:flowtrace/data/people/invite_link.dart';
import 'package:flowtrace/data/people/people_models.dart';
import 'package:flowtrace/features/home/home_page.dart';
import 'package:flowtrace/features/identity/close_page.dart';
import 'package:flowtrace/features/identity/profile_boards.dart';
import 'package:flowtrace/features/people/join_page.dart';
import 'package:flowtrace/features/people/leave_page.dart';
import 'package:flowtrace/features/people/people_page.dart';
import 'package:flowtrace/features/people/persons_page.dart';
import 'package:flowtrace/features/people/snapshots_page.dart';
import 'package:flowtrace/features/search/search_page.dart';
import 'package:flowtrace/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/made_up_people.dart';
import '../../tool/made_up_world.dart';
import 'people_support.dart';

DateTime _now() => DateTime.utc(2026, 12, 26, 4);

void main() {
  Future<PeopleBench> open(
    WidgetTester tester,
    Widget Function(PeopleBench bench) page, {
    Size size = const Size(390, 2400),
    double text = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final bench = (await tester.runAsync(PeopleBench.open))!;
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

  Widget people(PeopleBench bench, String book) =>
      peopleView(app: bench.app, space: bench.space, bookId: book, clock: _now);
  Future<void> tap(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(key));
    await settle(tester);
  }

  testWidgets('谁付的几份加起来正好是整本账的花销', (tester) async {
    await tester.runAsync(() async {
      final bench = await PeopleBench.open();
      final view = await bench.view(), people = await bench.people();
      final reading = await LedgerReportingService(
        bench.app.repository,
      ).watchReading(bench.space).first;
      for (final book in view.books) {
        final lens = LedgerLens.single(view, book);
        final read = LensReading(reading, lens);
        final query = lens.query('0001-01-01', '9999-12-31');
        final shares = bookShares(read, people, query)!;
        final report = read.reports([(query: query, category: null)]).single;
        expect(
          shares.fold(BigInt.zero, (sum, one) => sum + one.minor),
          report.totals!.expense.minor,
          reason: book.name,
        );
        for (final one in shares) {
          expect(
            one.kinds.values.fold(BigInt.zero, (sum, minor) => sum + minor),
            one.minor,
          );
        }
      }
      await bench.close();
    });
  });

  for (final (size, text) in const [
    (Size(360, 2600), 1.0),
    (Size(360, 3600), 1.6),
    (Size(1280, 1600), 1.0),
  ]) {
    testWidgets('一起记的人：点一个人只讲这个人（${size.width}，$text 倍字）', (tester) async {
      final bench = await open(
        tester,
        (bench) => people(bench, MadeUp.deco),
        size: size,
        text: text,
      );
      expect(find.text('一共花了'), findsOneWidget);
      expect(find.byKey(const Key('people-columns')), findsOneWidget);
      await tap(tester, ValueKey('people-${MadeUp.ning}'));
      expect(find.text('阿宁付了'), findsOneWidget);
      expect(find.textContaining('谁也移不走谁'), findsOneWidget);
      expect(find.byKey(ValueKey('people-kick-${MadeUp.ning}')), findsNothing);
      expect(tester.takeException(), isNull);
      await tap(tester, ValueKey('people-see-${MadeUp.ning}'));
      expect(find.byType(SearchPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, bench);
    });
  }

  testWidgets('自己记的、没写谁付的，可以一次都记成我付的', (tester) async {
    final bench = await open(tester, (bench) => people(bench, MadeUp.deco));
    final before = (await tester.runAsync(bench.people))!;
    final unsaid = [
      for (final bill in before.view.bills)
        if (bill.scopeId == MadeUp.deco &&
            bill.brief.billType == 'expense' &&
            before.payer(bill)?.id == null)
          bill,
    ];
    final own = unsaid.where((b) => before.of(b)?.recordedBy == before.me);
    expect(own, isNotEmpty);
    await tap(tester, const ValueKey('people-unsaid'));
    await tap(tester, const Key('people-claim-unsaid'));
    final after = (await tester.runAsync(bench.people))!;
    for (final bill in own) {
      expect(after.payer(after.view.find('bill', bill.id)!)?.member, after.me);
    }
    await close(tester, bench);
  });

  testWidgets('来往：记一件、改、挂一笔账、删掉，不合计也不影响花销', (tester) async {
    final bench = await open(
      tester,
      (bench) => personsView(app: bench.app, space: bench.space, clock: _now),
    );
    List<Favor> mom() => [
      for (final favor in bench.app.people.favors.values)
        if (favor.person == MadeUp.mom) favor,
    ];
    Future<BigInt> spent() async {
      final view = await bench.view();
      final reading = await LedgerReportingService(
        bench.app.repository,
      ).watchReading(bench.space).first;
      final book = view.books.firstWhere((book) => book.id == MadeUp.home);
      final lens = LedgerLens.single(view, book);
      return LensReading(reading, lens)
          .reports([
            (query: lens.query('0001-01-01', '9999-12-31'), category: null),
          ])
          .single
          .totals!
          .expense
          .minor;
    }

    final before = await tester.runAsync(spent), had = mom().length;
    await tester.tap(find.text('妈妈'));
    await settle(tester);
    // Bills she paid stand among the favours, and no amount is on top.
    expect(find.text('和妈妈'), findsOneWidget);
    expect(find.text('洗碗机'), findsOneWidget);
    expect(find.text('寄来一箱冬笋'), findsOneWidget);
    await tap(tester, const Key('favor-new'));
    expect(
      tester.widget<FtButton>(find.byKey(const Key('favor-save'))).onPressed,
      isNull,
    );
    await tester.enterText(find.byKey(const Key('favor-what')), '教我包粽子');
    await tester.enterText(find.byKey(const Key('favor-amount')), '-3');
    await tester.pump();
    await tap(tester, const Key('favor-save'));
    expect(find.textContaining('金额没写对'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('favor-amount')), '');
    await tester.pump();
    await tap(tester, const Key('favor-save'));
    expect(mom(), hasLength(had + 1));
    final made = mom().firstWhere((favor) => favor.what == '教我包粽子');
    expect(
      (made.theyHelped, made.day, made.amount),
      (true, '2026-12-26', null),
    );

    await tap(tester, ValueKey('favor-${made.id}'));
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('favor-who')),
        matching: find.text('我帮妈妈'),
      ),
    );
    await settle(tester);
    await tap(tester, const Key('favor-bill'));
    await tester.enterText(find.byKey(const Key('hang-find')), '羽绒服');
    await settle(tester);
    await tester.tap(find.text('羽绒服').last);
    await settle(tester);
    await tap(tester, const Key('favor-save'));
    final hung = bench.app.people.favors[made.id]!;
    expect(hung.theyHelped, isFalse);
    expect(hung.bill, isNotNull);
    // The bill now stands inside the favour, not a second time beside it.
    expect(find.byKey(ValueKey('person-bill-${hung.bill}')), findsNothing);
    expect(await tester.runAsync(spent), before);

    await tap(tester, ValueKey('favor-${made.id}'));
    await tap(tester, const Key('favor-remove'));
    await tester.tap(find.widgetWithText(FtButton, '删掉').last);
    await settle(tester);
    expect(mom(), hasLength(had));
    expect(find.byKey(ValueKey('person-bill-${hung.bill}')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, bench);
  });

  testWidgets('请不在一本账里的人同意：发链接、收回', (tester) async {
    final bench = await open(
      tester,
      (bench) => personsView(app: bench.app, space: bench.space, clock: _now),
    );
    MyPerson dad() =>
        bench.app.people.persons.firstWhere((p) => p.id == MadeUp.dad);
    await tester.tap(find.text('爸爸'));
    await settle(tester);
    await tap(tester, const Key('person-link'));
    await tap(tester, const Key('person-ask'));
    expect(find.byKey(const Key('person-ask-link')), findsOneWidget);
    expect(find.text('等对方同意'), findsOneWidget);
    expect(dad().askedUntil, isNotNull);
    await tap(tester, const Key('person-unask'));
    expect(dad().askedUntil, isNull);
    expect(find.byKey(const Key('person-ask')), findsOneWidget);
    await close(tester, bench);
  });

  testWidgets('打开“标上你”的链接：粘贴、同意、以后去掉', (tester) async {
    final bench = await open(
      tester,
      (bench) => personsView(app: bench.app, space: bench.space, clock: _now),
    );
    await tap(tester, const Key('persons-paste'));
    await tester.enterText(
      find.byKey(const Key('join-paste')),
      'https://flowtrace.example.test/#/know/${MadeUpPeople.knowCode}',
    );
    await tap(tester, const Key('join-read'));
    expect(find.text('周舟想标上你'), findsOneWidget);
    await tap(tester, const Key('know-yes'));
    expect(find.text('标上了你的人'), findsOneWidget);
    final known = (await tester.runAsync(bench.source.knownBy))!.single;
    await tap(tester, ValueKey('known-stop-${known.id}'));
    expect(find.text('标上了你的人'), findsNothing);
    await close(tester, bench);
  });

  testWidgets('服务器还不会记人情时，人物页和以前一样', (tester) async {
    final bench = (await tester.runAsync(
      () => PeopleBench.open(features: everyFeature),
    ))!;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: personsView(app: bench.app, space: bench.space, clock: _now),
      ),
    );
    await settle(tester);
    await tester.tap(find.text('妈妈'));
    await settle(tester);
    expect(find.text('妈妈替你付过'), findsOneWidget);
    expect(find.text('付过的账'), findsOneWidget);
    expect(find.byKey(const Key('favor-new')), findsNothing);
    expect(find.byKey(const Key('persons-paste')), findsNothing);
    await close(tester, bench);
  });

  testWidgets('等点头的：同意、提出移出、收回', (tester) async {
    final bench = await open(tester, (bench) => people(bench, MadeUp.trip));
    BookPeople book() => bench.app.people.book(MadeUp.trip)!;
    final first = book().requests.single;
    expect(find.text('阿杰想请一个人加入'), findsOneWidget);
    await tap(tester, ValueKey('people-yes-${first.id}'));
    expect(book().requests, isEmpty);
    await tap(tester, ValueKey('people-${MadeUp.jie}'));
    await tap(tester, ValueKey('people-kick-${MadeUp.jie}'));
    await tester.tap(find.text('提出来'));
    await settle(tester);
    final mine = book().requests.single;
    expect(mine.subject, MadeUp.jie);
    expect(find.text('等阿宁点头'), findsOneWidget);
    await tap(tester, ValueKey('people-back-${mine.id}'));
    expect(book().requests, isEmpty);
    expect(book().inside, hasLength(3));
    await close(tester, bench);
  });

  testWidgets('邀请：给出链接、码和二维码，收回以后没有了', (tester) async {
    final bench = await open(tester, (bench) => people(bench, MadeUp.home));
    expect(find.text('请人一起记之后'), findsOneWidget);
    expect(find.byKey(const Key('people-columns')), findsNothing);
    expect(find.byKey(const Key('people-leave')), findsNothing);
    await tap(tester, const Key('people-invite'));
    expect(find.byType(FtQr), findsOneWidget);
    final link = tester
        .widget<SelectableText>(find.byKey(const Key('people-invite-link')))
        .data!;
    expect(readInvite(link)?.code, MadeUpPeople.code);
    await tap(tester, const Key('people-leave'));
    expect(find.byType(FtQr), findsNothing);
    final open_ = (await tester.runAsync(
      () => bench.source.invites(MadeUp.home),
    ))!.single;
    await tap(tester, ValueKey('people-revoke-${open_.id}'));
    expect(
      await tester.runAsync(() => bench.source.invites(MadeUp.home)),
      isEmpty,
    );
    await close(tester, bench);
  });

  testWidgets('两个开关写到服务器；断网时说明原因，不会假装改了', (tester) async {
    final bench = await open(tester, (bench) => people(bench, MadeUp.flat));
    PeopleMember me() => bench.app.people.book(MadeUp.flat)!.member(MadeUp.me)!;
    await tap(tester, const Key('people-open'));
    expect(me().openEdits, isTrue);
    bench.source.offline = true;
    await tap(tester, const Key('people-proxy'));
    expect(me().consent, 'none');
    expect(find.text('现在没有联网，连上以后再试。'), findsOneWidget);
    await close(tester, bench);
  });

  testWidgets('退出的人单独一行，点开看快照，只能看', (tester) async {
    final bench = await open(tester, (bench) => people(bench, MadeUp.flat));
    final gone = bench.app.people.book(MadeUp.flat)!.departures.single;
    await tap(tester, ValueKey('people-gone-${gone.id}'));
    await tap(tester, ValueKey('people-snapshots-${gone.id}'));
    expect(find.byKey(const Key('snapshots')), findsOneWidget);
    expect(find.byType(SnapshotLine), findsNWidgets(gone.count));
    await tester.tap(find.byType(SnapshotLine).first);
    await settle(tester);
    expect(find.textContaining('退出时留下的，只能看'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, bench);
  });

  testWidgets('隐藏金额时，图和列表都看不出谁多谁少', (tester) async {
    final bench = await open(tester, (bench) => people(bench, MadeUp.deco));
    await tester.runAsync(
      () => bench.app.preferences.update(
        bench.app.preferences.value.copyWith(hideAmounts: true),
      ),
    );
    await settle(tester);
    final columns = tester
        .widget<FtColumns>(find.byKey(const Key('people-columns')))
        .columns;
    expect({for (final one in columns) one.part}, hasLength(1));
    expect({for (final one in columns) one.text}, {''});
    for (final line in tester.widgetList<FtLine>(find.byType(FtLine))) {
      expect(line.yuan, 0);
      expect(line.amount, isNot(matches(RegExp('[0-9]'))));
    }
    await close(tester, bench);
  });

  Widget leave(PeopleBench bench) => leaveView(
    app: bench.app,
    space: bench.space,
    bookId: MadeUp.deco,
    clock: _now,
  );

  testWidgets('退出：账回到自己的账本，原来那本不在了', (tester) async {
    final bench = await open(tester, leave);
    final before = (await tester.runAsync(bench.people))!;
    final home = before.view.bills.where((b) => b.scopeId == MadeUp.home);
    final moved = (await tester.runAsync(
      () => bench.source.leaving(MadeUp.deco),
    ))!.count;
    await tap(tester, ValueKey('leave-to-${MadeUp.home}'));
    await tap(tester, const Key('leave-go'));
    final after = (await tester.runAsync(bench.view))!;
    expect(after.books.map((b) => b.id), isNot(contains(MadeUp.deco)));
    expect(
      after.bills.where((b) => b.scopeId == MadeUp.home).length,
      home.length + moved,
    );
    expect(find.textContaining('你的账都在「日常」里'), findsOneWidget);
    await close(tester, bench);
  });

  testWidgets('一笔勾销：没填密码点不了，填错什么都不动', (tester) async {
    final bench = await open(tester, leave);
    FtButton go() => tester.widget<FtButton>(find.byKey(const Key('leave-go')));
    await tap(tester, const Key('leave-wipe'));
    expect(go().label, '勾销并退出');
    expect(go().onPressed, isNull);
    await tester.enterText(find.byKey(const Key('leave-password')), 'wrong');
    await settle(tester);
    await tap(tester, const Key('leave-go'));
    expect(find.text('密码不对，什么都没有动。'), findsOneWidget);
    expect(
      (await tester.runAsync(bench.view))!.books.map((b) => b.id),
      contains(MadeUp.deco),
    );
    await close(tester, bench);
  });

  testWidgets('退出页在小屏大字和电脑上都放得下', (tester) async {
    for (final (size, text) in const [
      (Size(360, 3000), 1.6),
      (Size(1280, 1400), 1.0),
    ]) {
      final bench = await open(tester, leave, size: size, text: text);
      expect(find.byKey(const Key('leave-total')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await close(tester, bench);
    }
  });

  test('粘贴的邀请：整条链接、只有码、夹着别的话，认不出来的不猜', () {
    const code = 'abcdefghijklmnopqrstuvwxyz0123456789_-ABCDE';
    expect(readInvite(' $code '), (
      kind: LinkKind.join,
      code: code,
      from: null,
    ));
    final link = readInvite('来一起记：https://a.example:8443/#/join/$code 7天内有效');
    expect(link!.code, code);
    expect(link.from!.host, 'a.example');
    expect(readInvite('https://a.example/#/join/short'), isNull);
    expect(readInvite('你好'), isNull);
    expect(inviteInRoute('/join/$code')?.code, code);
    expect(inviteInRoute('/know/$code')?.kind, LinkKind.know);
    expect(inviteInRoute('/settings'), isNull);
  });

  testWidgets('粘贴邀请，看清是哪本账，再加入', (tester) async {
    final bench = await open(tester, (bench) => JoinPage(app: bench.app));
    final paste = find.byKey(const Key('join-paste'));
    await tester.enterText(paste, '不是邀请');
    await tap(tester, const Key('join-read'));
    expect(find.textContaining('没认出来'), findsOneWidget);
    await tester.enterText(
      paste,
      'https://flowtrace.example.test/#/join/${MadeUpPeople.code}',
    );
    await tap(tester, const Key('join-read'));
    expect(find.text('阿杰请你一起记'), findsOneWidget);
    await tap(tester, const Key('join-yes'));
    expect(bench.app.people.info!.books, contains(MadeUp.ski));
    await close(tester, bench);
  });

  testWidgets('人物：加、改名、标是谁、收起、放回、删', (tester) async {
    final bench = await open(
      tester,
      (bench) => personsView(app: bench.app, space: bench.space, clock: _now),
    );
    MyPerson? named(String name) =>
        bench.app.people.persons.where((p) => p.name == name).firstOrNull;
    await tap(tester, const ValueKey('facing-new'));
    await tester.enterText(find.byKey(const Key('person-name')), '外婆');
    await settle(tester);
    await tap(tester, const Key('person-add'));
    expect(named('外婆'), isNotNull);
    await tap(tester, const Key('person-rename'));
    await tester.enterText(find.byKey(const Key('person-name')), '姥姥');
    await settle(tester);
    await tap(tester, const Key('person-rename-done'));
    await tap(tester, const Key('person-link'));
    await tap(tester, ValueKey('person-is-${MadeUp.jie}'));
    expect(named('姥姥')!.linkedUserId, MadeUp.jie);
    await tap(tester, const Key('person-shut'));
    expect(named('姥姥')!.archived, isTrue);
    await tap(tester, ValueKey('person-back-${named('姥姥')!.id}'));
    await tap(tester, ValueKey('facing-${named('姥姥')!.id}'));
    await tap(tester, const Key('person-remove'));
    await tester.tap(find.text('删掉').last);
    await settle(tester);
    expect(named('姥姥'), isNull);
    await tap(tester, ValueKey('facing-${MadeUp.mom}'));
    expect(find.text('和妈妈'), findsOneWidget);
    expect(find.byKey(const Key('person-remove')), findsNothing);
    expect(tester.takeException(), isNull);
    await close(tester, bench);
  });

  testWidgets('流水单看那本账时，快照按日子排进来，不进合计；搜索单独列在最后', (tester) async {
    final bench = await open(
      tester,
      (bench) => HomePage(app: bench.app, space: bench.space, clock: _now),
      size: const Size(390, 4200),
    );
    expect(find.byType(SnapshotLine), findsNothing);
    final view = (await tester.runAsync(bench.view))!;
    await tester.runAsync(() => bench.app.lens.only(view, MadeUp.flat));
    await settle(tester);
    expect(find.byType(SnapshotLine), findsWidgets);
    expect(find.textContaining('周舟的快照', findRichText: true), findsWidgets);
    final shown = tester.widget<Text>(find.byKey(const Key('home-expense')));
    final lens = LedgerLens.single(view, view.find('book', MadeUp.flat)!);
    final reading = (await tester.runAsync(
      () => LedgerReportingService(
        bench.app.repository,
      ).watchReading(bench.space).first,
    ))!;
    final report = LensReading(reading, lens).reports([
      (query: lens.monthOf(lens.first, '2026-12-26'), category: null),
    ]).single;
    expect(
      shown.data!.replaceAll(RegExp('[^0-9]'), ''),
      '${report.totals!.expense.minor}',
    );
    await tester.tap(find.byKey(const Key('open-bill-search')));
    await settle(tester);
    await tester.enterText(
      find.byKey(const Key('bill-search-keyword')),
      '周舟付 ',
    );
    await settle(tester);
    expect(find.text('退出的人留下的快照'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester, bench);
  });

  testWidgets('改密码：先查清楚再提交，改好说明其他设备退出', (tester) async {
    var closed = false;
    final bench = await open(
      tester,
      (bench) => Scaffold(
        body: ListView(
          children: [
            PasswordBoard(app: bench.app, onDone: () => closed = true),
          ],
        ),
      ),
    );
    Future<void> type(String key, String text) =>
        tester.enterText(find.byKey(Key('password-$key')), text);
    await type('now', 'wrong');
    await type('next', 'a-new-long-password');
    await type('again', 'a-new-long-passwore');
    await tap(tester, const Key('password-done'));
    expect(find.text('两次输的不一样'), findsOneWidget);
    await type('again', 'a-new-long-password');
    await tap(tester, const Key('password-done'));
    expect(find.text('密码不对，什么都没有动。'), findsOneWidget);
    await type('now', MadeUpPeople.password);
    await tap(tester, const Key('password-stop-ai'));
    await tap(tester, const Key('password-done'));
    expect(find.textContaining('AI 也都停了'), findsOneWidget);
    await tap(tester, const Key('password-seen'));
    expect(closed, isTrue);
    await close(tester, bench);
  });

  testWidgets('注销：说清每本账会怎样，登录名和密码都对才行', (tester) async {
    for (final (size, text) in const [
      (Size(360, 3000), 1.6),
      (Size(1280, 1400), 1.0),
    ]) {
      final bench = await open(
        tester,
        (bench) => CloseAccountPage(app: bench.app),
        size: size,
        text: text,
      );
      await tester.runAsync(() => bench.app.people.load(bench.space));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.byKey(ValueKey('close-book-${MadeUp.home}')), findsOneWidget);
      expect(find.byKey(const Key('close-counting')), findsNothing);
      expect(find.textContaining('阿宁会接着记'), findsWidgets);
      expect(find.text('30 天后删掉，之前都能反悔'), findsOneWidget);
      FtButton go() =>
          tester.widget<FtButton>(find.byKey(const Key('close-go')));
      expect(go().onPressed, isNull);
      await tester.enterText(find.byKey(const Key('close-name')), 'xiaoman');
      await tester.enterText(find.byKey(const Key('close-password')), 'wrong');
      await settle(tester);
      await tap(tester, const Key('close-go'));
      expect(find.text('密码不对，什么都没有动。'), findsOneWidget);
      expect(bench.source.closed, isFalse);
      await tester.enterText(
        find.byKey(const Key('close-password')),
        MadeUpPeople.password,
      );
      await settle(tester);
      await tap(tester, const Key('close-go'));
      expect(bench.source.closed, isTrue);
      await close(tester, bench);
    }
  });

  testWidgets('只剩自己一个管理员时，说明原因，不能注销', (tester) async {
    final bench = await open(tester, (bench) {
      bench.source.blocked = 'last_owner_protected';
      return CloseAccountPage(app: bench.app);
    });
    expect(find.byKey(const Key('close-blocked')), findsOneWidget);
    await close(tester, bench);
  });

  testWidgets('换头像：选一张、圈住，存下来是正方形', (tester) async {
    final photo = (await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder)
        ..drawRect(
          const Rect.fromLTWH(0, 0, 300, 200),
          Paint()..color = const Color(0xFFFF0000),
        )
        ..drawRect(
          const Rect.fromLTWH(100, 0, 100, 200),
          Paint()..color = const Color(0xFF00FF00),
        );
      final image = await recorder.endRecording().toImage(300, 200);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    }))!;
    final bench = await open(
      tester,
      (bench) => Scaffold(
        body: ListView(
          children: [
            ListenableBuilder(
              listenable: bench.app.people,
              builder: (context, _) => PhotoBoard(
                app: bench.app,
                profile: bench.app.people.profile!,
                onDone: () {},
                pick: () async => photo,
              ),
            ),
          ],
        ),
      ),
    );
    await tap(tester, const Key('profile-photo-pick'));
    expect(find.byType(FtCrop), findsOneWidget);
    await tap(tester, const Key('profile-photo-use'));
    final saved = (await tester.runAsync(
      () => bench.source.avatar(MadeUp.me),
    ))!;
    final (size, pixels) = (await tester.runAsync(() async {
      final image = await decodeImageFromList(saved);
      return ((image.width, image.height), (await image.toByteData())!);
    }))!;
    expect(size, (512, 512));
    // The middle of the picture is the green stripe, its left edge is red.
    expect(pixels.getUint32((256 * 512 + 256) * 4), 0x00FF00FF);
    expect(pixels.getUint32((256 * 512 + 20) * 4), 0xFF0000FF);
    await close(tester, bench);
  });
}
