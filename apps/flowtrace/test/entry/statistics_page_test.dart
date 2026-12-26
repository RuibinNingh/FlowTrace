import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/data/attachments/byte_store_native.dart';
import 'package:flowtrace/data/ledger/ledger_reporting.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/sync/sync_store.dart';
import 'package:flowtrace/data/preferences/preferences_controller.dart';
import 'package:flowtrace/features/budgets/budget_editor.dart';
import 'package:flowtrace/features/entry/entry_page.dart';
import 'package:flowtrace/features/statistics/statistics_page.dart';
import 'package:flowtrace/platform/windows/windows_runtime.dart';
import 'package:flowtrace/ui/ui.dart';

import 'entry_page_test.dart' show setupApp, bookId, categoryId;

const _client = 'fa000000-0000-4000-8000-000000000080';
const _epoch = 'fa000000-0000-4000-8000-000000000081';

String _bill(int n) =>
    'bb000000-0000-4000-8000-0000000001${n.toString().padLeft(2, '0')}';

Map<String, Object?> _money(String amount) => {
  'currency': 'CNY',
  'currency_scale': 2,
  'amount_minor': amount,
};

Future<AppController> _setup() async {
  final app = await setupApp();
  await SyncStore(app.repository).configure(app.space!, _client, _epoch);
  final book = (await app.ledger.read(app.space!)).find('book', bookId)!;
  await app.ledger.save(
    app.space!,
    entityType: 'book',
    entityId: bookId,
    scopeId: bookId,
    payload: {...book.editablePayload!, 'month_start_day': 31},
  );
  return app;
}

Future<void> _expense(
  AppController app,
  String id,
  String day,
  String minor, {
  bool noStatistics = false,
  bool noBudget = false,
  String note = '隔离统计样本',
  String category = categoryId,
}) => app.ledger.save(
  app.space!,
  entityType: 'bill',
  entityId: id,
  scopeId: bookId,
  payload: {
    'book_id': bookId,
    'bill_type': 'expense',
    'money': _money(minor),
    'business_date': day,
    'business_timezone': 'Asia/Shanghai',
    'category_id': category,
    'note': note,
    'flags': {
      'exclude_from_statistics': noStatistics,
      'exclude_from_budget': noBudget,
    },
  },
);

Future<void> _flush(WidgetTester tester) async {
  // Route transitions can first subscribe to an already completed platform
  // Future inside their final frame. Give both real and fake queues a turn.
  for (var step = 0; step < 3; step++) {
    await tester.pump(const Duration(milliseconds: 100));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
  }
  try {
    await tester.pumpAndSettle(
      const Duration(milliseconds: 20),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 5),
    );
  } catch (_) {
    for (final element in find.byType(CircularProgressIndicator).evaluate()) {
      final parents = <String>[];
      element.visitAncestorElements((parent) {
        parents.add('${parent.widget.runtimeType}');
        return parents.length < 12;
      });
      debugPrint('STATS waiting circular: ${parents.join(' / ')}');
    }
    debugPrint(
      'STATS pending linear: ${tester.widgetList<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).map((widget) => widget.value).toList()}',
    );
    rethrow;
  }
}

Future<void> _prepareAttachments(WidgetTester tester, AppController app) async {
  final folder = (await tester.runAsync(
    () => Directory.systemTemp.createTemp('flowtrace-statistics-'),
  ))!;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('plugins.flutter.io/path_provider');
  messenger.setMockMethodCallHandler(channel, (_) async => folder.path);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  if (Platform.isWindows) {
    messenger.setMockMethodCallHandler(WindowsRuntime.channel, (call) async {
      expect(call.method, 'dataDirectory');
      return {'path': folder.path, 'leaseHeld': true};
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(WindowsRuntime.channel, null),
    );
  }
  addTearDown(() async {
    final parent = await folder.parent.resolveSymbolicLinks();
    final expected = await Directory.systemTemp.resolveSymbolicLinks();
    final name = folder.path.split(Platform.pathSeparator).last;
    if (parent != expected || !name.startsWith('flowtrace-statistics-')) {
      throw StateError('Refusing to remove unexpected fixture path');
    }
    await folder.delete(recursive: true);
  });
  final transfer = (await tester.runAsync(app.attachments))!;
  expect(transfer.repository.bytes, isA<NativeAttachmentBytes>());
  expect(
    (transfer.repository.bytes as NativeAttachmentBytes).directory.path,
    startsWith(folder.path),
  );
}

Future<void> _mount(
  WidgetTester tester,
  AppController app, {
  StatsTab tab = StatsTab.where,
  String date = '2026-11-01',
  DateTime? now,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh', 'CN'),
      supportedLocales: const [Locale('zh', 'CN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData.dark(),
      home: StatisticsPage(
        app: app,
        space: app.space!,
        bookId: bookId,
        initialDate: date,
        initialTab: tab,
        clock: now == null ? null : () => now,
      ),
    ),
  );
  await _flush(tester);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  final visible = finder.hitTestable();
  final target = visible.evaluate().isEmpty ? finder.last : visible.last;
  if (visible.evaluate().isEmpty) await tester.ensureVisible(target);
  await tester.tap(target);
  await _flush(tester);
}

/// The single hero number on the statistics view: this period's expense.
String _heroExpense(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('stats-expense'))).data!;

/// Plain text of the period label in the top bar.
String _period(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const Key('stats-period')))
    .textSpan!
    .toPlainText();

void _case(
  String name,
  Future<void> Function(WidgetTester tester, AppController app) body,
) {
  testWidgets(name, (tester) async {
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = (await tester.runAsync(_setup))!;
    try {
      await body(tester, app);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await _flush(tester);
      app.dispose();
      await tester.runAsync(app.database.close);
    }
  });
}

void main() {
  _case(
    'statistics and budget flags stay independent across a 31st-start period',
    (tester, app) async {
      await tester.runAsync(() async {
        await _expense(
          app,
          'bb000000-0000-4000-8000-000000000081',
          '2026-10-31',
          '30',
          noStatistics: true,
        );
        await _expense(
          app,
          'bb000000-0000-4000-8000-000000000082',
          '2026-11-29',
          '20',
          noBudget: true,
        );
        await _expense(
          app,
          'bb000000-0000-4000-8000-000000000083',
          '2026-10-30',
          '1000',
        );
        await _expense(
          app,
          'bb000000-0000-4000-8000-000000000084',
          '2026-11-30',
          '2000',
        );
        await app.ledger.save(
          app.space!,
          entityType: 'budget',
          scopeId: bookId,
          payload: {
            'period_start': '2026-10-31',
            'period_end_exclusive': '2026-11-30',
            'total': _money('1000'),
            'categories': [],
            'carry_forward': false,
          },
        );
      });
      await _mount(tester, app);
      expect(_period(tester), '10月31日 – 11月29日  2026');
      expect(_heroExpense(tester), '0.20');
      expect(find.text('看全部 2 笔'), findsOneWidget);
      await _tap(tester, find.text('预算'));
      expect(
        tester.widget<Text>(find.byKey(const Key('budget-left'))).data,
        '9.70',
      );
      expect(
        tester.widget<FtLimit>(find.byType(FtLimit)).value,
        '预算 10.00，用了 0.30',
      );
    },
  );

  _case(
    'budget create edit and previous-period copy retain exact large minor units',
    (tester, app) async {
      await _mount(tester, app, tab: StatsTab.budget);
      await _tap(tester, find.byKey(const Key('create-budget')));
      await tester.enterText(
        find.byKey(const Key('budget-total')),
        '90071992547409.93',
      );
      await _tap(tester, find.byKey(const Key('save-budget')));
      expect(find.byType(BudgetEditor), findsNothing);
      var budgets = (await app.ledger.read(app.space!)).budgets;
      expect(budgets, hasLength(1));
      final original = budgets.single.id;
      expect(
        (budgets.single.payload['total'] as Map)['amount_minor'],
        '9007199254740993',
      );
      await _tap(tester, find.byKey(const Key('edit-budget')));
      await tester.enterText(
        find.byKey(const Key('budget-total')),
        '90071992547409.94',
      );
      await _tap(tester, find.byKey(const Key('save-budget')));
      budgets = (await app.ledger.read(app.space!)).budgets;
      expect(budgets.single.id, original);
      expect(
        (budgets.single.payload['total'] as Map)['amount_minor'],
        '9007199254740994',
      );
      await _tap(tester, find.byTooltip('下一期'));
      expect(_period(tester), '11月30日 – 12月30日  2026');
      await _tap(tester, find.byKey(const Key('copy-previous-budget')));
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('budget-total')))
            .controller!
            .text,
        '90071992547409.94',
      );
      await _tap(tester, find.byKey(const Key('save-budget')));
      budgets = (await app.ledger.read(app.space!)).budgets;
      expect(budgets, hasLength(2));
      final copied = budgets.singleWhere((budget) => budget.id != original);
      expect(copied.payload['period_start'], '2026-11-30');
      expect(copied.payload['period_end_exclusive'], '2026-12-31');
      expect(
        (copied.payload['total'] as Map)['amount_minor'],
        '9007199254740994',
      );
      expect(
        (budgets.singleWhere((budget) => budget.id == original).payload['total']
            as Map)['amount_minor'],
        '9007199254740994',
      );
    },
  );

  _case(
    'calendar selection opens an entry and saves to that exact business day',
    (tester, app) async {
      await _prepareAttachments(tester, app);
      await _mount(tester, app, tab: StatsTab.calendar);
      // The 31st-start period is one calendar, from October 31 on.
      expect(find.byKey(const ValueKey('calendar-2026-10-31')), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('calendar-2026-11-15')));
      await _tap(tester, find.byKey(const Key('calendar-add-entry')));
      expect(
        tester.widget<EntryPage>(find.byType(EntryPage)).initialBusinessDate,
        '2026-11-15',
      );
      // The entry page labels the chosen day in its own short form.
      expect(
        find.descendant(
          of: find.byType(EntryPage),
          matching: find.textContaining('11月15日'),
        ),
        findsOneWidget,
      );
      await _tap(tester, find.text('餐饮'));
      await tester.enterText(find.byKey(const Key('entry-note')), '日历合成补记');
      await tester.enterText(find.byKey(const Key('entry-expression')), '1.25');
      await tester.pump();
      await _tap(tester, find.byKey(const Key('entry-key-保存')));
      final bills = (await app.ledger.read(app.space!)).bills;
      expect(bills, hasLength(1));
      expect(bills.single.payload['business_date'], '2026-11-15');
      expect((bills.single.payload['money'] as Map)['amount_minor'], '125');
      expect(bills.single.payload['note'], '日历合成补记');
    },
  );

  for (final revoke in [false, true]) {
    _case(
      'independent fullscreen chart hides after ${revoke ? 'database revoke' : 'space switch'}',
      (tester, app) async {
        await tester.runAsync(
          () => _expense(
            app,
            'bb000000-0000-4000-8000-000000000085',
            '2026-11-15',
            '12345',
          ),
        );
        await _mount(tester, app);
        expect(_heroExpense(tester), '123.45');
        await _tap(tester, find.text('节奏'));
        await _tap(tester, find.text('按天看'));
        expect(find.text('收支趋势'), findsOneWidget);
        expect(find.byType(ReportDailyChart), findsOneWidget);
        if (revoke) {
          // No app notification: the independent chart must observe the real DB.
          await tester.runAsync(
            () =>
                (app.database.update(
                  app.database.syncStates,
                )..where((table) => table.spaceId.equals(app.space!.id))).write(
                  SyncStatesCompanion(
                    revokedScopesJson: Value(jsonEncode([bookId])),
                  ),
                ),
          );
        } else {
          await app.setServerAddress('https://statistics-new.example.test');
        }
        await _flush(tester);
        expect(find.byType(ReportDailyChart), findsNothing);
        expect(find.text('123.45'), findsNothing);
        expect(find.text(revoke ? '暂时算不出汇总' : '已切换到其他账号'), findsOneWidget);
      },
    );
  }

  _case(
    'narrow large-text bar and line charts keep exact report data and fit',
    (tester, app) async {
      tester.view.physicalSize = const Size(390, 844);
      await tester.runAsync(
        () => _expense(
          app,
          'bb000000-0000-4000-8000-000000000086',
          '2026-11-15',
          '12345',
        ),
      );
      final query = ReportQuery(
        bookId: bookId,
        reportCurrency: 'CNY',
        reportScale: 2,
        startDate: '2026-10-31',
        endDateExclusive: '2026-11-30',
      );
      final report = (await tester.runAsync(
        () => LedgerReportingService(app.repository).read(app.space!, query),
      ))!;
      expect(report.available, isTrue);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 844),
              textScaler: TextScaler.linear(1.8),
            ),
            child: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: ReportDailyChart(report: report, query: query),
              ),
            ),
          ),
        ),
      );
      await _flush(tester);
      expect(report.totals!.expense.minor.toString(), '12345');
      await _tap(tester, find.text('折线图'));
      expect(
        tester
            .widget<ReportDailyChart>(find.byType(ReportDailyChart))
            .report
            .totals!
            .expense
            .minor
            .toString(),
        '12345',
      );
      expect(tester.takeException(), isNull);
      await _tap(tester, find.text('柱状图'));
      expect(tester.takeException(), isNull);
    },
  );

  _case(
    'privacy removes an already visible chart tooltip and all statistics/calendar/budget numeric views',
    (tester, app) async {
      final semantics = tester.ensureSemantics();
      try {
        await app.preferences.initialize();
        await app.preferences.update(
          app.preferences.value.copyWith(groupThousands: false),
        );
        await tester.runAsync(
          () => _expense(
            app,
            'bb000000-0000-4000-8000-000000000087',
            '2026-11-15',
            '123456',
          ),
        );
        await _mount(tester, app);
        expect(_heroExpense(tester), '1234.56');
        await _tap(tester, find.text('节奏'));
        await _tap(tester, find.text('按天看'));
        final point = find.byWidgetPredicate(
          (widget) =>
              widget is Tooltip &&
              (widget.message?.contains('2026-11-15') ?? false),
        );
        await tester.ensureVisible(point);
        await tester.longPress(point);
        await tester.pump(const Duration(milliseconds: 250));
        // Both the persistent selected-day detail and the open tooltip show it.
        expect(find.textContaining('1234.56'), findsNWidgets(2));
        await app.preferences.update(
          app.preferences.value.copyWith(
            hideAmounts: true,
            groupThousands: true,
          ),
        );
        await _flush(tester);
        expect(find.textContaining('1234.56'), findsNothing);
        expect(find.textContaining('1,234.56'), findsNothing);
        expect(
          tester
              .widgetList<Tooltip>(find.byType(Tooltip))
              .map((tooltip) => tooltip.message ?? '')
              .join(),
          isNot(contains('1234.56')),
        );
        expect(find.textContaining('数值趋势图暂不展示'), findsOneWidget);
        Navigator.of(tester.element(find.byType(ReportDailyChart))).pop();
        await _flush(tester);
        // How often is no secret; how much is, and so is what comes first.
        expect(find.byType(FtBeat), findsOneWidget);
        expect(find.byType(FtWeekBars), findsNothing);
        expect(find.text('只花了一次'), findsNothing);
        for (final tab in ['变化', '去向']) {
          await _tap(tester, find.text(tab));
          expect(find.textContaining('1,234'), findsNothing);
          expect(find.textContaining('100%'), findsNothing);
        }
        expect(find.byType(FtRiver), findsNothing);
        expect(_heroExpense(tester), '••••');
        await _tap(tester, find.text('日历'));
        await _tap(tester, find.byKey(const ValueKey('calendar-2026-11-15')));
        expect(find.textContaining('1,234.56'), findsNothing);
        final calendarSemantics = tester
            .getSemantics(find.byType(Scaffold).last)
            .toStringDeep();
        expect(calendarSemantics, isNot(contains('1234.56')));
        await _tap(tester, find.text('预算'));
        expect(find.text('预算金额已隐藏'), findsOneWidget);
        expect(find.textContaining('1234.56'), findsNothing);
        await app.preferences.update(
          app.preferences.value.copyWith(hideAmounts: false),
        );
        await _flush(tester);
        await _tap(tester, find.text('去向'));
        expect(_heroExpense(tester), '1,234.56');
        expect(
          (await app.ledger.read(app.space!)).bills.single.payload['money'],
          _money('123456'),
        );
      } finally {
        semantics.dispose();
      }
    },
  );

  _case('去向：点一类再点一样东西，看到的正好是那几笔', (tester, app) async {
    await tester.runAsync(() async {
      for (final (i, (day, note, minor)) in const [
        ('2026-11-02', '午饭', '2500'),
        ('2026-11-03', '午饭', '2700'),
        ('2026-11-03', '火锅', '18000'),
        ('2026-12-05', '午饭', '9900'),
      ].indexed) {
        await _expense(app, _bill(i), day, minor, note: note);
      }
    });
    await _mount(tester, app);
    expect(_heroExpense(tester), '232.00');
    await _tap(tester, find.byKey(const ValueKey('river-$categoryId')));
    expect(find.text('餐饮，买了什么'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('river-($categoryId, 午饭)')));
    expect(_heroExpense(tester), '52.00');
    expect(find.textContaining('2 次，每次 26 左右'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('stats-look')));
    expect(find.text('午饭 2 笔'), findsOneWidget);
    expect(find.byKey(ValueKey('search-bill-${_bill(0)}')), findsOneWidget);
    expect(find.byKey(ValueKey('search-bill-${_bill(1)}')), findsOneWidget);
    // Neither the other dish nor the same one of another month.
    expect(find.byKey(ValueKey('search-bill-${_bill(2)}')), findsNothing);
    expect(find.byKey(ValueKey('search-bill-${_bill(3)}')), findsNothing);
    Navigator.of(tester.element(find.text('午饭 2 笔'))).pop();
    await _flush(tester);
    await _tap(tester, find.byKey(const Key('stats-river-back')));
    expect(_heroExpense(tester), '232.00');
    // The category stays when the month changes; the thing in it does not.
    await _tap(tester, find.byKey(const ValueKey('river-$categoryId')));
    await _tap(tester, find.byTooltip('下一期'));
    expect(_heroExpense(tester), '99.00');
  });

  _case('分类很多时，点中的小类在每张图里都看得见', (tester, app) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 18; i++) {
        final id = 'fa000000-0000-4000-8000-0000000003${i + 10}';
        await app.ledger.save(
          app.space!,
          entityType: 'category',
          scopeId: bookId,
          entityId: id,
          payload: {
            'name': '类$i',
            'kind': 'expense',
            'parent_id': null,
            'icon': 'food',
            'sort_order': i + 1,
          },
        );
        await _expense(
          app,
          _bill(i),
          '2026-11-0${1 + i % 9}',
          '${90000 - i * 4000}',
          category: id,
        );
      }
      await _expense(app, _bill(18), '2026-10-01', '100');
    });
    const small = 'fa000000-0000-4000-8000-000000000327';
    await _mount(tester, app, tab: StatsTab.change);
    await _tap(tester, find.byKey(const ValueKey('gap-$small')));
    final stairs = tester.widget<FtStairs>(find.byType(FtStairs));
    expect(stairs.selected, small);
    expect([for (final step in stairs.steps) step.value], contains(small));
    expect(stairs.steps, hasLength(14));
    expect(
      stairs.steps.fold(0.0, (sum, step) => sum + step.gap),
      closeTo(10079, .01),
    );
    await _tap(tester, find.text('节奏'));
    final beat = tester.widget<FtBeat>(find.byType(FtBeat));
    expect(beat.selected, small);
    expect([for (final row in beat.rows) row.value], contains(small));
    expect(beat.rows, hasLength(14));
    await _tap(tester, find.text('去向'));
    expect(find.text('类17，买了什么'), findsOneWidget);
  });

  _case('节奏：停在一天就列出那天的账', (tester, app) async {
    await tester.runAsync(() async {
      await _expense(app, _bill(0), '2026-11-02', '2500', note: '午饭');
      await _expense(app, _bill(1), '2026-11-10', '2700', note: '晚饭');
    });
    await _mount(tester, app, tab: StatsTab.beat);
    String hero() =>
        tester.widget<Text>(find.byKey(const Key('stats-beat'))).data!;
    expect(hero(), '2');
    // The period starts on October 31, so November 10 is its eleventh day.
    tester.widget<FtBeat>(find.byType(FtBeat)).onAt!(10);
    await _flush(tester);
    expect(hero(), '27.00');
    expect(find.byKey(ValueKey('stats-bill-${_bill(1)}')), findsOneWidget);
    expect(find.byKey(ValueKey('stats-bill-${_bill(0)}')), findsNothing);
    await _tap(tester, find.byKey(const Key('stats-beat-all')));
    expect(hero(), '2');
  });

  _case('变化：没过完的月份只和上个月的同一天比', (tester, app) async {
    await tester.runAsync(() async {
      final book = (await app.ledger.read(app.space!)).find('book', bookId)!;
      await app.ledger.save(
        app.space!,
        entityType: 'book',
        entityId: bookId,
        scopeId: bookId,
        payload: {...book.editablePayload!, 'month_start_day': 1},
      );
      await _expense(app, _bill(0), '2026-10-04', '10000', note: '超市');
      await _expense(app, _bill(1), '2026-10-28', '50000', note: '外套');
      await _expense(app, _bill(2), '2026-11-06', '13000', note: '超市');
    });
    String hero() =>
        tester.widget<Text>(find.byKey(const Key('stats-change'))).data!;
    await _mount(
      tester,
      app,
      tab: StatsTab.change,
      date: '2026-11-10',
      now: DateTime.utc(2026, 11, 10, 4),
    );
    expect(hero(), '30.00');
    expect(find.text('10月同期花了 100.00，主要多在餐饮'), findsOneWidget);
    // The month before has nothing before it to be compared with.
    await _tap(tester, find.byTooltip('上一期'));
    expect(find.text('再往前没有账单，没法比'), findsOneWidget);
    expect(find.byType(FtStairs), findsNothing);
    // Once the month is over it is the whole of both.
    await tester.pumpWidget(const SizedBox.shrink());
    await _mount(
      tester,
      app,
      tab: StatsTab.change,
      date: '2026-11-10',
      now: DateTime.utc(2026, 12, 20, 4),
    );
    expect(hero(), '470.00');
    expect(find.text('10月花了 600.00，主要少在餐饮'), findsOneWidget);
  });

  _case('预算：拖上限松手才保存，能撤销，不会超过总数', (tester, app) async {
    const id = 'bd000000-0000-4000-8000-000000000070';
    await tester.runAsync(() async {
      await _expense(app, _bill(0), '2026-11-02', '30000');
      await app.ledger.save(
        app.space!,
        entityType: 'budget',
        entityId: id,
        scopeId: bookId,
        payload: {
          'period_start': '2026-10-31',
          'period_end_exclusive': '2026-11-30',
          'total': _money('100000'),
          'categories': [
            {'category_id': categoryId, 'limit': _money('80000')},
          ],
          'carry_forward': false,
        },
      );
    });
    Future<Map<String, Object?>> saved() async =>
        (await app.ledger.read(app.space!)).find('budget', id)!.payload;
    FtLimit rule() => tester.widget<FtLimit>(find.byType(FtLimit));
    await _mount(tester, app, tab: StatsTab.budget);
    expect(rule().least, 80000, reason: '总数不能低于各类加起来');
    await _tap(tester, find.byKey(const ValueKey('cup-$categoryId')));
    expect(find.text('餐饮，每月最多 800'), findsOneWidget);
    expect(rule().most, 100000, reason: '一类不能超过总数剩下的');
    rule().onChanged!(50000);
    await _flush(tester);
    expect(find.text('餐饮，每月最多 500'), findsOneWidget);
    expect((await saved())['categories'], [
      {'category_id': categoryId, 'limit': _money('80000')},
    ]);
    rule().onDone!();
    await _flush(tester);
    expect((await saved())['categories'], [
      {'category_id': categoryId, 'limit': _money('50000')},
    ]);
    expect((await saved())['total'], _money('100000'));
    expect(
      tester.widget<Text>(find.byKey(const Key('budget-left'))).data,
      '200.00',
    );
    await _tap(tester, find.text('撤销'));
    expect((await saved())['categories'], [
      {'category_id': categoryId, 'limit': _money('80000')},
    ]);
    await _tap(tester, find.byKey(const Key('budget-no-limit')));
    expect((await saved())['categories'], isEmpty);
    expect(find.text('全部，每月最多 1,000'), findsOneWidget);
    await _tap(tester, find.byKey(const ValueKey('budget-free-$categoryId')));
    expect((await saved())['categories'], [
      {'category_id': categoryId, 'limit': _money('30000')},
    ]);
    expect(find.text('餐饮，每月最多 300'), findsOneWidget);
  });

  _case(
    'calendar follows the persisted device week start as soon as it changes',
    (tester, app) async {
      await app.preferences.initialize();
      await app.preferences.update(
        app.preferences.value.copyWith(weekStartsMonday: false),
      );
      await _mount(tester, app, tab: StatsTab.calendar);
      List<String?> labels() => tester
          .widgetList<Text>(
            find.descendant(
              of: find.byKey(const Key('calendar-weekday-labels')),
              matching: find.byType(Text),
            ),
          )
          .map((text) => text.data)
          .toList();
      expect(labels(), ['日', '一', '二', '三', '四', '五', '六']);
      await app.preferences.update(
        app.preferences.value.copyWith(weekStartsMonday: true),
      );
      await _flush(tester);
      expect(labels(), ['一', '二', '三', '四', '五', '六', '日']);
      final reopened = PreferencesController(app.repository);
      await reopened.initialize();
      expect(reopened.value.weekStartsMonday, isTrue);
      reopened.dispose();
      expect((await app.ledger.read(app.space!)).bills, isEmpty);
    },
  );

  _case(
    'legacy per-space Sunday migrates only when no versioned device preferences exist',
    (tester, app) async {
      await app.repository.writeSetting(
        'calendar.week-start.${app.space!.id}',
        'sunday',
      );
      await _mount(tester, app, tab: StatsTab.calendar);
      expect(app.preferences.value.weekStartsMonday, isFalse);
      expect(
        await app.repository.readSetting(
          'calendar.week-start.${app.space!.id}',
        ),
        'sunday',
      );
      expect(
        await app.repository.readSetting(PreferencesController.settingKey),
        isNotNull,
      );
      await app.preferences.update(
        app.preferences.value.copyWith(weekStartsMonday: true),
      );
      await _mount(tester, app, tab: StatsTab.calendar);
      expect(app.preferences.value.weekStartsMonday, isTrue);
    },
  );
}
