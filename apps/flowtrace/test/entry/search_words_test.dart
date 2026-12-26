import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/data/ledger/ledger_models.dart';
import 'package:flowtrace/features/search/search_page.dart';
import 'package:flowtrace/ui/ui.dart';

import 'entry_page_test.dart' show bookId, categoryId, setupApp;

const _travel = 'ba000000-0000-4000-8000-000000000002';
const _travelFood = 'ca000000-0000-4000-8000-000000000002';
String _bill(int n) => 'bb000000-0000-4000-8000-00000000010$n';

Future<AppController> _fixture() async {
  final app = await setupApp();
  await app.ledger.saveBatch(app.space!, [
    LedgerWrite(
      entityType: 'book',
      scopeId: app.space!.userId,
      entityId: _travel,
      payload: {
        'name': '旅行账本',
        'currency': 'CNY',
        'timezone': 'Asia/Shanghai',
        'month_start_day': 1,
      },
    ),
    LedgerWrite(
      entityType: 'category',
      scopeId: _travel,
      entityId: _travelFood,
      payload: {
        'name': '餐饮',
        'kind': 'expense',
        'parent_id': null,
        'icon': 'food',
        'sort_order': 0,
      },
    ),
    for (final (n, book, day, amount, note) in [
      (1, bookId, '2026-11-20', '20000', '商场晚饭\n发票已开'),
      (2, bookId, '2026-11-21', '5000', '面馆'),
      (3, bookId, '2026-12-01', '30000', '聚餐'),
      (4, _travel, '2026-11-22', '40000', '海鲜'),
    ])
      LedgerWrite(
        entityType: 'bill',
        scopeId: book,
        entityId: _bill(n),
        payload: {
          'bill_type': 'expense',
          'book_id': book,
          'category_id': book == bookId ? categoryId : _travelFood,
          'money': {
            'currency': 'CNY',
            'currency_scale': 2,
            'amount_minor': amount,
          },
          'business_date': day,
          'business_timezone': 'Asia/Shanghai',
          'note': note,
        },
      ),
  ]);
  return app;
}

final _field = find.byKey(const Key('bill-search-keyword'));
Finder _row(int n) => find.byKey(ValueKey('search-bill-${_bill(n)}'));

void main() {
  late AppController app;

  Future<void> run(WidgetTester tester, Future<void> Function() body) async {
    app = (await tester.runAsync(_fixture))!;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: SearchPage(
            app: app,
            space: app.space!,
            initialBookId: bookId,
            clock: () => DateTime.utc(2026, 12, 23, 4),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await body();
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      app.dispose();
      await tester.runAsync(app.database.close);
    }
  }

  testWidgets(
    'finished words become conditions that can be undone',
    (tester) => run(tester, () async {
      await tester.enterText(_field, '上个月 餐饮 大于100');
      await tester.pumpAndSettle();
      // The last word may still be growing, so it is searched as text.
      expect(find.text('大于 100'), findsNothing);
      expect(tester.widget<TextField>(_field).controller!.text, '大于100');
      await tester.enterText(_field, '大于100 ');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field).controller!.text, '');
      expect(find.textContaining('11月1日 – 11月30日'), findsOneWidget);
      expect(find.text('大于 100'), findsOneWidget);
      expect(_row(1), findsOneWidget);
      expect(_row(2), findsNothing);
      expect(_row(3), findsNothing);

      // Back to plain text: it is not turned into a condition again.
      await tester.tap(find.text('大于 100'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('search-condition-大于100')),
        findsNothing,
      );
      expect(tester.widget<TextField>(_field).controller!.text, '大于100 ');
      expect(_row(1), findsNothing);

      await tester.enterText(_field, '');
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('search-condition-上个月')),
          matching: find.byIcon(Icons.close_rounded),
        ),
      );
      await tester.pumpAndSettle();
      expect(_row(3), findsOneWidget);
    }),
  );

  testWidgets(
    'a hit in a later line is shown and marked',
    (tester) => run(tester, () async {
      await tester.enterText(_field, '发票');
      await tester.pumpAndSettle();
      final row = tester.widget<FtBillLine>(
        find.descendant(of: _row(1), matching: find.byType(FtBillLine)),
      );
      expect(row.title, '发票已开 …');
      expect(row.titleMarks, [(0, 2)]);
      expect(_row(2), findsNothing);
    }),
  );

  testWidgets(
    'Enter finishes the last word',
    (tester) => run(tester, () async {
      await tester.enterText(_field, '餐饮 面馆');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('search-condition-餐饮')), findsOneWidget);
      expect(tester.widget<TextField>(_field).controller!.text, '面馆');
      expect(_row(2), findsOneWidget);
      expect(_row(1), findsNothing);
    }),
  );

  testWidgets(
    'bills in another book are offered and opened there',
    (tester) => run(tester, () async {
      await tester.enterText(_field, '餐饮 海鲜');
      await tester.pumpAndSettle();
      expect(find.text('没有找到'), findsWidgets);
      expect(find.textContaining('「UI合成账本」里没有'), findsOneWidget);
      final other = find.byKey(const ValueKey('search-elsewhere-$_travel'));
      await tester.ensureVisible(other);
      await tester.pumpAndSettle();
      await tester.tap(other);
      await tester.pumpAndSettle();
      expect(_row(4), findsOneWidget);
      // The category was looked up again among that book's categories.
      expect(find.byKey(const ValueKey('search-condition-餐饮')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('search-elsewhere-$bookId')),
        findsNothing,
      );
    }),
  );
}
