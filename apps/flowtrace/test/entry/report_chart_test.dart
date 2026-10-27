import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/data/preferences/app_preferences.dart';
import 'package:flowtrace/domain/reporting/reporting.dart';
import 'package:flowtrace/features/statistics/statistics_page.dart';

void main() {
  testWidgets('late-month data is visible without horizontal scrolling', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final query = ReportQuery(
      bookId: 'book',
      reportCurrency: 'CNY',
      reportScale: 2,
      startDate: '2026-10-01',
      endDateExclusive: '2026-11-01',
    );
    final report = buildReport([
      ReportBill(
        id: 'late',
        allocationsComplete: true,
        payload: {
          'book_id': 'book',
          'bill_type': 'expense',
          'business_date': '2026-10-27',
          'business_timezone': 'Asia/Shanghai',
          'money': {
            'currency': 'CNY',
            'currency_scale': 2,
            'amount_minor': '12345',
          },
        },
      ),
    ], query);
    expect(report.available, isTrue);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: ReportDailyChart(
              report: report,
              query: query,
              preferences: const AppPreferences(),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final point = find.byWidgetPredicate(
      (widget) =>
          widget is Tooltip &&
          widget.message?.startsWith('2026-10-27\n') == true,
    );
    final chart = tester.getRect(find.byType(ReportDailyChart));
    expect(
      chart.contains(tester.getCenter(point)),
      isTrue,
      reason: '月底的柱子必须在首次打开的图表范围内',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'annual chart groups all twelve months and retains exact large amounts',
    (tester) async {
      final query = ReportQuery(
        bookId: 'book',
        reportCurrency: 'CNY',
        reportScale: 2,
        startDate: '2026-01-01',
        endDateExclusive: '2027-01-01',
      );
      final report = buildReport([
        _bill('a', '2026-12-27', '9007199254740992'),
        _bill('b', '2026-12-31', '1'),
      ], query);
      final before = report.toJson();
      await _mountChart(tester, report, query);
      expect(find.byType(Tooltip), findsNWidgets(12));
      expect(find.text('2026-12-01 至 2026-12-31'), findsOneWidget);
      expect(find.text('支出 90,071,992,547,409.93'), findsOneWidget);
      final first = find.byKey(const ValueKey('report-point-2026-01-01'));
      final last = find.byKey(const ValueKey('report-point-2026-12-01'));
      final plot = tester.getRect(find.byKey(const Key('report-chart-plot')));
      expect(plot.contains(tester.getCenter(first)), isTrue);
      expect(plot.contains(tester.getCenter(last)), isTrue);
      await tester.tap(find.text('折线图'));
      await tester.pumpAndSettle();
      expect(find.text('支出 90,071,992,547,409.93'), findsOneWidget);
      expect(report.toJson(), before);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'century range stays bounded and full boundary dates remain selectable',
    (tester) async {
      final query = ReportQuery(
        bookId: 'book',
        reportCurrency: 'CNY',
        reportScale: 2,
        startDate: '1900-06-15',
        endDateExclusive: '2101-01-01',
      );
      final report = buildReport([_bill('a', '2100-12-31', '125')], query);
      await _mountChart(tester, report, query);
      expect(find.byType(Tooltip).evaluate().length, lessThanOrEqualTo(24));
      expect(find.textContaining('2100-12-31'), findsOneWidget);
      expect(find.text('支出 1.25'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('report-point-1900-06-15')));
      await tester.pumpAndSettle();
      expect(find.text('1900-06-15 至 1908-12-31'), findsOneWidget);
      expect(find.text('支出 0.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty chart and visible selection respect live amount privacy', (
    tester,
  ) async {
    final query = ReportQuery(
      bookId: 'book',
      reportCurrency: 'CNY',
      reportScale: 2,
      startDate: '2026-10-01',
      endDateExclusive: '2026-11-01',
    );
    final report = buildReport([_bill('a', '2026-10-27', '12345')], query);
    await _mountChart(tester, report, query);
    expect(find.text('支出 123.45'), findsOneWidget);
    await _mountChart(tester, report, query, hidden: true);
    expect(find.textContaining('123.45'), findsNothing);
    expect(find.byType(Tooltip), findsNothing);
    expect(find.byKey(const Key('report-chart-plot')), findsNothing);
    await _mountChart(tester, buildReport([], query), query);
    expect(find.text('本期暂无可统计的收支。'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

ReportBill _bill(String id, String date, String minor) => ReportBill(
  id: id,
  allocationsComplete: true,
  payload: {
    'book_id': 'book',
    'bill_type': 'expense',
    'business_date': date,
    'business_timezone': 'Asia/Shanghai',
    'money': {'currency': 'CNY', 'currency_scale': 2, 'amount_minor': minor},
  },
);

Future<void> _mountChart(
  WidgetTester tester,
  ReportResult report,
  ReportQuery query, {
  bool hidden = false,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  expect(report.available, isTrue);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: ReportDailyChart(
            report: report,
            query: query,
            preferences: AppPreferences(
              groupThousands: true,
              hideAmounts: hidden,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
