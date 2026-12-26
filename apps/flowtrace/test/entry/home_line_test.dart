import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/core/money/money.dart';
import 'package:flowtrace/domain/ledger/timezone_rules.dart';
import 'package:flowtrace/data/ledger/ledger_reporting.dart';
import 'package:flowtrace/data/sync/sync_store.dart';
import 'package:flowtrace/domain/reporting/reporting.dart';
import 'package:flowtrace/features/entry/entry_habits.dart';
import 'package:flowtrace/features/entry/entry_page.dart';
import 'package:flowtrace/features/entry/entry_preview.dart';
import 'package:flowtrace/features/home/home_page.dart';
import 'package:flowtrace/features/home/month_pulse.dart';
import 'package:flowtrace/ui/ui.dart';

import 'entry_page_test.dart' show bookId, categoryId, setupApp;

const _dinner = 'ca000000-0000-4000-8000-000000000011';
const _home = 'ca000000-0000-4000-8000-000000000012';
const _salary = 'ca000000-0000-4000-8000-000000000013';
const _cash = 'ab000000-0000-4000-8000-000000000001';
const _bank = 'ab000000-0000-4000-8000-000000000002';

String _bill(int n) => 'bb000000-0000-4000-8000-0000000000$n';
Map<String, Object?> _money(int minor) => {
  'currency': 'CNY',
  'currency_scale': 2,
  'amount_minor': '$minor',
};
ReportQuery _month(String start, String end) => ReportQuery(
  bookId: bookId,
  reportCurrency: 'CNY',
  reportScale: 2,
  startDate: start,
  endDateExclusive: end,
);
final _november = _month('2026-11-01', '2026-12-01');
final _october = _month('2026-10-01', '2026-11-01');

/// Two months of invented bills: lunches, a dinner below 餐饮, rent, pay, a
/// bill without a category, one left out of statistics, a transfer and a refund.
Future<AppController> _fixture() async {
  final app = await setupApp();
  await SyncStore(app.repository).configure(
    app.space!,
    'fa000000-0000-4000-8000-000000000070',
    'fa000000-0000-4000-8000-000000000071',
  );
  await app.preferences.initialize();
  Future<void> save(
    String type,
    String id,
    Map<String, Object?> payload, {
    String scope = bookId,
  }) => app.ledger.save(
    app.space!,
    entityType: type,
    scopeId: scope,
    entityId: id,
    payload: payload,
  );
  final book = (await app.ledger.read(app.space!)).find('book', bookId)!;
  await save('book', bookId, {...book.editablePayload!, 'show_assets': true});
  for (final (id, name, kind, parent) in [
    (_dinner, '晚餐', 'expense', categoryId),
    (_home, '住房', 'expense', null),
    (_salary, '工资', 'income', null),
  ]) {
    await save('category', id, {
      'name': name,
      'kind': kind,
      'parent_id': parent,
      'icon': 'food',
      'sort_order': 1,
    });
  }
  for (final (id, name) in [(_cash, '零钱'), (_bank, '储蓄卡')]) {
    await save('account', id, scope: app.space!.userId, {
      'name': name,
      'kind': 'cash',
      'opening': _money(0),
      'include_in_net_assets': true,
      'hidden': false,
    });
  }
  Future<void> bill(
    int n,
    String day,
    int minor,
    String note, {
    String? category,
    String type = 'expense',
    Map<String, Object?> more = const {},
  }) => save('bill', _bill(n), {
    'bill_type': type,
    'book_id': bookId,
    'category_id': ?category,
    'money': _money(minor),
    'business_date': day,
    'business_timezone': 'Asia/Shanghai',
    'note': note,
    ...more,
  });
  await bill(10, '2026-10-02', 300000, '房租', category: _home);
  await bill(11, '2026-10-20', 1800, '午饭', category: categoryId);
  await bill(12, '2026-11-02', 300000, '房租', category: _home);
  for (final (n, day) in [(13, '03'), (14, '05'), (15, '09')]) {
    await bill(
      n,
      '2026-11-$day',
      1900,
      '午饭',
      category: categoryId,
      more: {'account_id': _cash},
    );
  }
  await bill(16, '2026-11-09', 12000, '火锅', category: _dinner);
  await bill(
    17,
    '2026-11-10',
    900000,
    '发工资',
    category: _salary,
    type: 'income',
  );
  await bill(18, '2026-11-11', 700, '');
  await bill(
    19,
    '2026-11-12',
    5000,
    '帮同事垫付',
    category: categoryId,
    more: {
      'flags': {'exclude_from_statistics': true, 'exclude_from_budget': true},
    },
  );
  await bill(
    20,
    '2026-11-12',
    50000,
    '',
    type: 'transfer',
    more: {'from_account_id': _cash, 'to_account_id': _bank},
  );
  await save('budget', 'be000000-0000-4000-8000-000000000001', {
    'period_start': '2026-11-01',
    'period_end_exclusive': '2026-12-01',
    'total': _money(500000),
    'categories': [],
    'carry_forward': false,
  });
  return app;
}

/// The form always starts at the real today, so what it is compared with has to
/// be there as well: three lunches of 19.00.
Future<void> _lunches(AppController app) async {
  final day = instantBusinessDate(
    DateTime.now().toUtc().toIso8601String(),
    'Asia/Shanghai',
  );
  for (var n = 31; n <= 33; n++) {
    await app.ledger.save(
      app.space!,
      entityType: 'bill',
      scopeId: bookId,
      entityId: _bill(n),
      payload: {
        'bill_type': 'expense',
        'book_id': bookId,
        'category_id': categoryId,
        'account_id': _cash,
        'money': _money(1900),
        'business_date': day,
        'business_timezone': 'Asia/Shanghai',
        'note': '午饭',
      },
    );
  }
}

Future<void> _run(
  WidgetTester tester,
  Future<void> Function(AppController app) body, {
  Size size = const Size(1400, 1000),
  bool today = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final app = (await tester.runAsync(_fixture))!;
  if (today) await tester.runAsync(() => _lunches(app));
  try {
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          app: app,
          space: app.space!,
          clock: today ? DateTime.now : () => DateTime.utc(2026, 11, 15, 4),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await body(app);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle(const Duration(seconds: 1));
    app.dispose();
    await tester.runAsync(app.database.close);
  }
}

String _figure(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('home-expense'))).data!;

void main() {
  test('one category counts exactly what the category report says', () async {
    final app = await _fixture();
    final service = LedgerReportingService(app.repository);
    final [whole, food, home, dinner, none] = await service
        .readAll(app.space!, [
          (query: _november, category: null),
          (query: _november, category: categoryId),
          (query: _november, category: _home),
          (query: _november, category: _dinner),
          (query: _november, category: uncategorizedReportCategory),
        ]);
    final single = await service.read(app.space!, _november);
    expect(whole.totals!.expense.minor, single.totals!.expense.minor);
    final sums = whole.categoryExpenseRollupMinor!;
    expect('${food.totals!.expense.minor}', sums[categoryId]);
    expect('${home.totals!.expense.minor}', sums[_home]);
    expect('${dinner.totals!.expense.minor}', sums[_dinner]);
    expect('${none.totals!.expense.minor}', sums[uncategorizedReportCategory]);
    expect(
      food.totals!.expense.minor +
          home.totals!.expense.minor +
          none.totals!.expense.minor,
      whole.totals!.expense.minor,
    );
    expect(food.totals!.income.minor, BigInt.zero);
    app.dispose();
    await app.database.close();
  });

  test('the line ends where the report ends', () async {
    final app = await _fixture();
    final [now, before] = await LedgerReportingService(app.repository).readAll(
      app.space!,
      [(query: _november, category: null), (query: _october, category: null)],
    );
    final pulse = MonthPulse.of(
      now,
      query: _november,
      today: '2026-11-15',
      previous: before,
      previousQuery: _october,
      budget: now.budget,
    )!;
    expect((pulse.slots, pulse.upto, pulse.running), (30, 15, true));
    expect(pulse.sum, now.totals!.expense.minor);
    expect(pulse.sum, BigInt.from(318400));
    expect(pulse.total[1], BigInt.zero);
    expect(pulse.total[2], BigInt.from(300000));
    expect(pulse.beforeHere, BigInt.from(300000));
    expect(pulse.before!.last, BigInt.from(301800));
    expect(pulse.left, BigInt.from(500000 - 318400));
    expect(pulse.daily, BigInt.from((500000 - 318400) ~/ 15));
    expect(pulse.slotOf('2026-12-01'), 30);
    expect(pulse.slotOf('2026-10-31'), 0);

    // A draft moves the line and the budget, and only inside the month.
    final draft = pulse.withDraft('2026-11-20', BigInt.from(1000));
    expect((draft.upto, draft.sum), (20, BigInt.from(319400)));
    expect(draft.left, pulse.left! - BigInt.from(1000));
    expect(
      identical(pulse.withDraft('2026-12-01', BigInt.from(1000)), pulse),
      isTrue,
    );
    // Changing a bill first takes the old amount off its old day.
    final moved = EntryPreview(
      book: bookId,
      day: '2026-11-04',
      spent: BigInt.from(500),
      budget: BigInt.from(500),
      type: 'expense',
      title: '',
      amount: '5.00',
      yuan: 5,
      before: (
        day: '2026-11-03',
        spent: BigInt.from(1900),
        budget: BigInt.from(1900),
      ),
    ).on(pulse);
    expect(moved.spend[3], BigInt.zero);
    expect(moved.spend[4], BigInt.from(500));
    expect(moved.sum, pulse.sum - BigInt.from(1400));

    final done = MonthPulse.of(now, query: _november, today: '2027-01-02')!;
    expect((done.upto, done.running, done.daily), (30, false, null));
    final yearly = MonthPulse.of(
      now,
      query: _month('2026-01-01', '2027-01-01'),
      today: '2026-11-15',
      monthly: true,
    )!;
    expect((yearly.slots, yearly.upto), (12, 11));
    expect(yearly.spend[11], pulse.sum);
    app.dispose();
    await app.database.close();
  });

  test('habits come from earlier bills', () async {
    final app = await _fixture();
    final view = await app.ledger.read(app.space!);
    final habits = EntryHabits(view, 'expense', today: '2026-11-15');
    Money yuan(int minor) => Money('CNY', 2, BigInt.from(minor));
    expect(habits.guess('午饭', null), categoryId);
    expect(habits.guess('和同事吃火锅', null), _dinner);
    expect(habits.guess('晚餐外卖', null), _dinner);
    expect(habits.guess('', yuan(300000)), _home);
    expect(habits.guess('', yuan(4)), isNull);
    expect(habits.guess('没见过的', yuan(300000)), isNull);
    // Pay is not a guess for spending.
    expect(habits.guess('发工资', null), isNull);
    // Two bills of rent are not yet a habit, four lunches are.
    final usual = habits.usual.single;
    expect((usual.note, usual.times), ('午饭', 4));
    expect(usual.money.minor, BigInt.from(1900));
    expect((usual.category, usual.account), (categoryId, _cash));
    expect(habits.uses[categoryId], greaterThan(habits.uses[_home]!));
    app.dispose();
    await app.database.close();
  });

  for (final size in const [Size(1400, 1000), Size(390, 844)]) {
    testWidgets(
      'another category changes everything together, nothing starts over '
      '(${size.width.round()})',
      (tester) => _run(tester, (app) async {
        final food = find.byKey(const ValueKey('home-category-$categoryId'));
        final gone = find.textContaining('转到储蓄卡');
        final drop = tester.state(find.byType(FtDrop).first);
        final line = tester.state(find.byType(FtTrace));
        final id = tester.widget<FtTrace>(find.byType(FtTrace)).data.id;
        final width = tester.getSize(food).width;
        expect(gone, findsOneWidget);

        await tester.tap(food);
        await tester.pump();
        // The words and the number never speak of different things.
        expect(find.textContaining('花了'), findsNWidgets(2));
        expect(_figure(tester), '3,184.00');
        await tester.pump(const Duration(milliseconds: 60));
        final onTheWay = double.parse(_figure(tester).replaceAll(',', ''));
        expect(onTheWay, inExclusiveRange(177, 3184));
        expect(gone, findsOneWidget);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.pump();
        expect(gone, findsNothing);
        await tester.pumpAndSettle();
        expect(_figure(tester), '177.00');

        expect(tester.state(find.byType(FtDrop).first), same(drop));
        expect(tester.state(find.byType(FtTrace)), same(line));
        expect(tester.widget<FtTrace>(find.byType(FtTrace)).data.id, id);
        // Chosen or not, a name takes the same room.
        expect(tester.getSize(food).width, width);
        expect(tester.takeException(), isNull);
      }, size: size),
    );
  }

  testWidgets(
    'the line, the sentence and the bills follow a category and a day',
    (tester) => _run(tester, (app) async {
      expect(_figure(tester), '3,184.00');
      expect(find.textContaining('比10月同期多 184.00'), findsOneWidget);
      // The user's own account is named although the public copy hides it.
      expect(find.text('转到储蓄卡'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('home-category-$categoryId')));
      await tester.pumpAndSettle();
      expect(_figure(tester), '177.00');
      expect(find.byKey(ValueKey('bill-${_bill(16)}')), findsOneWidget);
      expect(find.byKey(ValueKey('bill-${_bill(12)}')), findsNothing);
      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();

      final trace = tester.widget<FtTrace>(find.byType(FtTrace));
      trace.onPick!(2, true);
      await tester.pumpAndSettle();
      expect(find.text('到2日'), findsOneWidget);
      expect(_figure(tester), '3,000.00');
      trace.onPick!(null, true);
      await tester.pumpAndSettle();
      expect(_figure(tester), '3,184.00');
    }),
  );

  testWidgets(
    'the desktop form draws the bill before it is saved and can be resumed',
    (tester) => _run(tester, (app) async {
      await tester.tap(find.byKey(const Key('new-entry')));
      await tester.pumpAndSettle();
      expect(find.byType(EntryPage), findsOneWidget);
      await tester.enterText(find.byKey(const Key('entry-expression')), '16');
      await tester.enterText(find.byKey(const Key('entry-note')), '午饭');
      await tester.pumpAndSettle();
      final ghost = find.byKey(const Key('home-entry-preview'));
      expect(tester.widget<FtBillLine>(ghost).title, '午饭');
      expect(_figure(tester), '73.00');

      await tester.tap(find.byKey(const Key('entry-cancel')));
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(EntryPage), findsNothing);
      expect(ghost, findsNothing);
      expect(_figure(tester), '57.00');

      await tester.tap(find.text('接着写'));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 200));
      }
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('entry-key-保存')));
      await tester.pumpAndSettle();
      final saved = (await app.ledger.read(app.space!)).bills.singleWhere(
        (bill) => (bill.payload['money']! as Map)['amount_minor'] == '1600',
      );
      expect(saved.payload['note'], '午饭');
      // Nobody picked a category; it was filled in from earlier lunches.
      expect(saved.payload['category_id'], categoryId);
    }, today: true),
  );

  testWidgets(
    'a usual bill fills note, amount, category and account on the phone',
    (tester) => _run(
      tester,
      (app) async {
        await tester.tap(find.byKey(const Key('new-entry')));
        await tester.pumpAndSettle();
        final usual = find.byKey(const ValueKey('entry-usual-午饭'));
        await tester.ensureVisible(usual);
        await tester.tap(usual);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('entry-key-保存')));
        await tester.pumpAndSettle();
        final saved = (await app.ledger.read(
          app.space!,
        )).bills.singleWhere((bill) => !bill.id.startsWith('bb000000'));
        expect(saved.editablePayload!['account_id'], _cash);
        expect(saved.payload['category_id'], categoryId);
        expect((saved.payload['money']! as Map)['amount_minor'], '1900');
        expect(tester.takeException(), isNull);
      },
      today: true,
      size: const Size(390, 844),
    ),
  );

  testWidgets(
    'leaving an untouched form keeps nothing',
    (tester) => _run(tester, (app) async {
      await tester.tap(find.byKey(const Key('new-entry')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('entry-cancel')));
      await tester.pumpAndSettle();
      expect(find.text('接着写'), findsNothing);
      final drafts = (await tester.runAsync(
        () => app.ledger.watchDrafts(app.space!).first,
      ))!;
      expect(drafts, isEmpty);
    }, size: const Size(360, 640)),
  );
}
