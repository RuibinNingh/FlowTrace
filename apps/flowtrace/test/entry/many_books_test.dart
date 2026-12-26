import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/data/sync/sync_store.dart';
import 'package:flowtrace/features/entry/entry_page.dart';
import 'package:flowtrace/features/home/home_page.dart';
import 'package:flowtrace/features/search/search_page.dart';
import 'package:flowtrace/ui/ui.dart';

import 'entry_page_test.dart' show setupApp, bookId, categoryId;

const _deco = 'ba000000-0000-4000-8000-000000000002';
const _kyoto = 'ba000000-0000-4000-8000-000000000003';
const _decoFood = 'ca000000-0000-4000-8000-000000000002';
const _decoStuff = 'ca000000-0000-4000-8000-000000000003';

String _bill(int n) => 'bb000000-0000-4000-8000-00000000000$n';

/// 日常 30、装修 20（餐饮）+ 100（材料）、京都 5000 日元，都在 2026 年 11 月。
Future<AppController> _fixture() async {
  final app = await setupApp();
  final space = app.space!;
  await SyncStore(app.repository).configure(
    space,
    'fa000000-0000-4000-8000-000000000090',
    'fa000000-0000-4000-8000-000000000091',
  );
  await app.preferences.initialize();
  Future<void> book(String id, String name, String currency) => app.ledger.save(
    space,
    entityType: 'book',
    scopeId: space.userId,
    entityId: id,
    payload: {
      'name': name,
      'currency': currency,
      'timezone': 'Asia/Shanghai',
      'month_start_day': 1,
    },
  );
  Future<void> category(String id, String book, String name) => app.ledger.save(
    space,
    entityType: 'category',
    scopeId: book,
    entityId: id,
    payload: {
      'name': name,
      'kind': 'expense',
      'parent_id': null,
      'icon': 'food',
      'sort_order': 0,
    },
  );
  Future<void> bill(
    int n,
    String book,
    String? category,
    String note,
    int minor, {
    String currency = 'CNY',
  }) => app.ledger.save(
    space,
    entityType: 'bill',
    scopeId: book,
    entityId: _bill(n),
    payload: {
      'book_id': book,
      'bill_type': 'expense',
      'category_id': category,
      'note': note,
      'money': {
        'currency': currency,
        'currency_scale': currency == 'JPY' ? 0 : 2,
        'amount_minor': '$minor',
      },
      'business_date': '2026-11-10',
      'business_timezone': 'Asia/Shanghai',
    },
  );
  await book(_deco, '装修', 'CNY');
  await book(_kyoto, '京都', 'JPY');
  await category(_decoFood, _deco, '餐饮');
  await category(_decoStuff, _deco, '材料');
  await bill(1, bookId, categoryId, '午饭', 3000);
  await bill(2, _deco, _decoFood, '工人的水', 2000);
  await bill(3, _deco, _decoStuff, '瓷砖', 10000);
  await bill(4, _kyoto, null, '车票', 5000, currency: 'JPY');
  for (final (book, limit) in const [(bookId, '10000'), (_deco, '20000')]) {
    await app.ledger.save(
      space,
      entityType: 'budget',
      scopeId: book,
      payload: {
        'period_start': '2026-11-01',
        'period_end_exclusive': '2026-12-01',
        'total': {
          'currency': 'CNY',
          'currency_scale': 2,
          'amount_minor': limit,
        },
        'categories': [],
        'carry_forward': false,
      },
    );
  }
  return app;
}

Future<void> _mount(
  WidgetTester tester,
  AppController app, {
  double width = 390,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: HomePage(
        app: app,
        space: app.space!,
        clock: () => DateTime.utc(2026, 11, 15, 8),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester, AppController app) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  app.dispose();
  await tester.runAsync(app.database.close);
}

String _figure(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

FtBillLine _line(WidgetTester tester, int n) => tester.widget<FtBillLine>(
  find.descendant(
    of: find.byKey(ValueKey('bill-${_bill(n)}')),
    matching: find.byType(FtBillLine),
  ),
);

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

Future<void> _away(WidgetTester tester) async {
  await tester.tapAt(const Offset(200, 880));
  await tester.pumpAndSettle();
}

void main() {
  for (final width in const [360.0, 390.0, 1400.0]) {
    testWidgets('几本账一起看，去掉一本再加回来，数字回到原样（$width）', (tester) async {
      final app = (await tester.runAsync(_fixture))!;
      try {
        await _mount(tester, app, width: width);
        expect(find.text('全部账本'), findsOneWidget);
        expect(_figure(tester, 'home-expense'), '150.00');
        // 别的币种列出来，但不算进合计。
        expect(_line(tester, 4).faint, isTrue);
        expect(_line(tester, 4).amount, contains('JPY'));
        expect(_line(tester, 3).faint, isFalse);
        // 账最多的那本写分类，别的写是哪一本。
        expect(_line(tester, 1).detail, 'UI合成账本');
        expect(_line(tester, 3).detail, '材料');
        // 同名的分类合成一类。
        expect(
          find.byKey(const ValueKey('home-category-$categoryId')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('home-category-$_decoFood')),
          findsNothing,
        );
        expect(find.textContaining('UI合成账本 70'), findsOneWidget);
        expect(find.textContaining('装修 80'), findsOneWidget);

        await _tap(tester, const Key('shell-book'));
        await _tap(tester, const ValueKey('book-tick-$_deco'));
        expect(_figure(tester, 'home-expense'), '30.00');
        await _tap(tester, const ValueKey('book-tick-$_deco'));
        expect(_figure(tester, 'home-expense'), '150.00');
        await _tap(tester, const ValueKey('pick-book-$_deco'));
        expect(_figure(tester, 'home-expense'), '120.00');
        // 最后一本去不掉。
        await _tap(tester, const ValueKey('book-tick-$_deco'));
        expect(find.text('至少留一本'), findsOneWidget);
        await _away(tester);
        expect(find.byType(FtBookPick), findsNothing);
        expect(find.text('装修'), findsOneWidget);
        expect(find.byKey(const ValueKey('bill-bb0')), findsNothing);
        expect(_line(tester, 3).detail, '材料');
        expect(tester.takeException(), isNull);
      } finally {
        await _close(tester, app);
      }
    });
  }

  testWidgets('换一种钱看，选择记在本机，统计跟着变', (tester) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _mount(tester, app);
      await _tap(tester, const ValueKey('lens-currency-JPY'));
      expect(_figure(tester, 'home-expense'), '5,000');
      expect(_line(tester, 1).faint, isTrue);
      await _tap(tester, const ValueKey('lens-currency-CNY'));

      await _tap(tester, const Key('open-statistics'));
      expect(_figure(tester, 'stats-expense'), '150.00');
      await _tap(tester, const Key('shell-book'));
      await _tap(tester, const ValueKey('book-tick-$bookId'));
      expect(_figure(tester, 'stats-expense'), '120.00');
      await _away(tester);
      expect(
        await app.repository.readSetting(
          'ledger.hidden-books.${app.space!.id}',
        ),
        contains(bookId),
      );
      expect(tester.takeException(), isNull);
    } finally {
      await _close(tester, app);
    }
  });

  testWidgets('统计每一页都能看几本账，预算一本一只杯子', (tester) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _mount(tester, app);
      await _tap(tester, const Key('open-statistics'));
      for (final tab in const ['节奏', '变化', '日历', '去向']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tab);
      }
      await tester.tap(find.text('预算'));
      await tester.pumpAndSettle();
      expect(find.text('2 本账'), findsOneWidget);
      expect(find.text('都在预算里，装修用得最多，60%'), findsOneWidget);
      await _tap(tester, const ValueKey('cup-$_deco'));
      expect(_figure(tester, 'budget-left'), '80.00');
      await _tap(tester, const Key('budget-books'));
      expect(find.text('2 本账'), findsOneWidget);
      expect(tester.takeException(), isNull);
    } finally {
      await _close(tester, app);
    }
  });

  testWidgets('几本账一起看时多了一笔：点着的分类和统计的正文都不动', (tester) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _mount(tester, app);
      await _tap(tester, const Key('open-statistics'));
      await _tap(tester, const ValueKey('river-$categoryId'));
      final before = _figure(tester, 'stats-expense');
      Object? id() => tester
          .widget<FtTopPage>(
            find.ancestor(
              of: find.byKey(const Key('stats-list')),
              matching: find.byType(FtTopPage),
            ),
          )
          .id;
      final page = id();
      await tester.runAsync(
        () => app.ledger.save(
          app.space!,
          entityType: 'bill',
          scopeId: _deco,
          entityId: _bill(5),
          payload: {
            'book_id': _deco,
            'bill_type': 'expense',
            'category_id': _decoFood,
            'note': '盒饭',
            'money': {
              'currency': 'CNY',
              'currency_scale': 2,
              'amount_minor': '700',
            },
            'business_date': '2026-11-11',
            'business_timezone': 'Asia/Shanghai',
          },
        ),
      );
      await tester.pumpAndSettle();
      expect(before, '50.00');
      expect(_figure(tester, 'stats-expense'), '57.00');
      expect(id(), page);
      expect(tester.takeException(), isNull);
    } finally {
      await _close(tester, app);
    }
  });

  testWidgets('搜索从正在看的账本开始', (tester) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _mount(tester, app);
      await _tap(tester, const Key('open-bill-search'));
      expect(
        tester
            .widget<SearchPage>(find.byType(SearchPage))
            .initialFilter!
            .bookIds,
        isNull,
      );
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      await _tap(tester, const Key('shell-book'));
      await _tap(tester, const ValueKey('book-tick-$_kyoto'));
      await _away(tester);
      await _tap(tester, const Key('open-bill-search'));
      expect(
        tester
            .widget<SearchPage>(find.byType(SearchPage))
            .initialFilter!
            .bookIds,
        {bookId, _deco},
      );
    } finally {
      await _close(tester, app);
    }
  });

  testWidgets('记一笔换账本：同名分类带过去，没有的说一声；记完下次还是那本', (tester) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _mount(tester, app);
      await _tap(tester, const Key('new-entry'));
      expect(tester.widget<EntryPage>(find.byType(EntryPage)).bookId, bookId);
      await _tap(tester, const Key('entry-key-7'));
      await tester.tap(find.text('餐饮').last);
      await tester.pumpAndSettle();
      await _tap(tester, const Key('entry-book'));
      await _tap(tester, const ValueKey('entry-pick-book-$_deco'));
      expect(find.textContaining('里没有'), findsNothing);
      await tester.tap(find.text('材料'));
      await tester.pumpAndSettle();
      await _tap(tester, const Key('entry-book'));
      await _tap(tester, const ValueKey('entry-pick-book-$bookId'));
      expect(find.text('「UI合成账本」里没有材料，请重新选'), findsOneWidget);
      await _tap(tester, const Key('entry-book'));
      await _tap(tester, const ValueKey('entry-pick-book-$_deco'));
      await tester.tap(find.text('餐饮').last);
      await tester.pumpAndSettle();
      await _tap(tester, const Key('entry-key-保存'));
      final view = (await tester.runAsync(() => app.ledger.read(app.space!)))!;
      final made = view.bills.singleWhere(
        (bill) => !{for (var i = 1; i < 5; i++) _bill(i)}.contains(bill.id),
      );
      expect((made.scopeId, made.payload['category_id']), (_deco, _decoFood));
      expect(app.lens.last, _deco);
      expect(tester.takeException(), isNull);
    } finally {
      await _close(tester, app);
    }
  });
}
