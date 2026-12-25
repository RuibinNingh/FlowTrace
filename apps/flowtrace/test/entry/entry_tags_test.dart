import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/app/app_controller.dart';
import 'package:flowtrace/data/ledger/ledger_models.dart';
import 'package:flowtrace/features/entry/entry_page.dart';
import 'package:flowtrace/features/search/search_page.dart';
import 'package:flowtrace/features/transactions/bill_detail_page.dart';

import 'entry_page_test.dart' show bookId, categoryId, setupApp;

const _trip = 'da000000-0000-4000-8000-000000000001';
const _old = 'da000000-0000-4000-8000-000000000002';
const _group = 'da000000-0000-4000-8000-000000000003';

Map<String, Object?> _tag(String name, {bool archived = false}) => {
  'name': name,
  'color': '#2279D7',
  'kind': 'tag',
  'group_id': null,
  'archived': archived,
  'sort_order': 0,
};

Future<AppController> _fixture() async {
  final app = await setupApp();
  await app.ledger.saveBatch(app.space!, [
    LedgerWrite(
      entityType: 'tag',
      scopeId: bookId,
      entityId: _trip,
      payload: _tag('出差'),
    ),
    LedgerWrite(
      entityType: 'tag',
      scopeId: bookId,
      entityId: _old,
      payload: _tag('旧项目', archived: true),
    ),
    LedgerWrite(
      entityType: 'tag',
      scopeId: bookId,
      entityId: _group,
      payload: {..._tag('分组'), 'kind': 'group'},
    ),
  ]);
  return app;
}

Future<void> _open(
  WidgetTester tester,
  AppController app, {
  LedgerDraft? draft,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: EntryPage(
        app: app,
        space: app.space!,
        bookId: bookId,
        draft: draft,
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

final _note = find.byKey(const Key('entry-note'));

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
}

Future<void> _board(WidgetTester tester) =>
    _tap(tester, const Key('entry-tags'));
Future<void> _done(WidgetTester tester) =>
    _tap(tester, const Key('entry-board-done'));
Future<void> _pick(WidgetTester tester, String id) =>
    _tap(tester, ValueKey('entry-tag-$id'));

Future<void> _create(WidgetTester tester, String name) async {
  await tester.enterText(find.byKey(const Key('entry-tag-name')), name);
  await tester.pumpAndSettle();
  await _tap(tester, const Key('entry-tag-create'));
}

Future<void> _save(WidgetTester tester, [String key = '保存']) async {
  await tester.tap(find.text('餐饮'));
  await tester.tap(find.byKey(const Key('entry-key-8')));
  await tester.tap(find.byKey(Key('entry-key-$key')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a known tag and a new tag are written with one save', (
    tester,
  ) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _open(tester, app);
      await tester.enterText(_note, '和客户吃饭\n发票已开');
      await _board(tester);
      expect(find.byKey(const ValueKey('entry-tag-$_group')), findsNothing);
      await _pick(tester, _trip);
      await _create(tester, '#新客户');
      expect(find.text('出差、新客户'), findsOneWidget);
      await _done(tester);
      // Nothing is created until the bill itself is saved.
      expect((await app.ledger.read(app.space!)).allTags, hasLength(3));
      await _save(tester);
      final view = await app.ledger.read(app.space!);
      final bill = view.bills.single.payload;
      expect(bill['note'], '和客户吃饭\n发票已开');
      final created = view.allTags.singleWhere((tag) => tag.name == '新客户');
      expect(bill['tag_ids'], unorderedEquals([_trip, created.id]));
      expect(created.payload['kind'], 'tag');
      final pending = await app.repository.pending(app.space!);
      expect(pending.map((op) => op.entityId).toList().reversed.take(2), [
        view.bills.single.id,
        created.id,
      ]);
    } finally {
      await _close(tester, app);
    }
  });

  testWidgets('a hash sign in the note is only text', (tester) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _open(tester, app);
      await tester.enterText(_note, '送到 #3 号楼');
      await tester.pumpAndSettle();
      await _save(tester);
      final view = await app.ledger.read(app.space!);
      expect(view.bills.single.payload['note'], '送到 #3 号楼');
      expect(view.bills.single.payload['tag_ids'], isEmpty);
      expect(view.allTags, hasLength(3));
    } finally {
      await _close(tester, app);
    }
  });

  testWidgets('writing the name of a known tag picks it', (tester) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _open(tester, app);
      await _board(tester);
      await _create(tester, '出差');
      await _create(tester, '新客户');
      await _create(tester, '新客户');
      await _pick(tester, _trip);
      await _pick(tester, _trip);
      await _done(tester);
      await _save(tester);
      final view = await app.ledger.read(app.space!);
      expect(view.allTags, hasLength(4));
      expect(view.bills.single.payload['tag_ids'], hasLength(2));
      expect(view.bills.single.payload['tag_ids'], contains(_trip));
    } finally {
      await _close(tester, app);
    }
  });

  testWidgets('an archived tag is restored instead of created twice', (
    tester,
  ) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _open(tester, app);
      await _board(tester);
      expect(find.text('旧项目'), findsNothing);
      await tester.enterText(find.byKey(const Key('entry-tag-name')), '旧项目');
      await tester.pumpAndSettle();
      expect(find.text('恢复并使用'), findsOneWidget);
      await _pick(tester, _old);
      await _done(tester);
      await _save(tester);
      final view = await app.ledger.read(app.space!);
      expect(view.find('tag', _old)!.effectiveArchived, isFalse);
      expect(view.bills.single.payload['tag_ids'], [_old]);
      expect(view.allTags, hasLength(3));
    } finally {
      await _close(tester, app);
    }
  });

  testWidgets('a draft keeps a tag that has not been created yet', (
    tester,
  ) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _open(tester, app);
      await tester.enterText(_note, '草稿');
      await _board(tester);
      await _create(tester, '新客户');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final draft = (await tester.runAsync(
        () => app.ledger.watchDrafts(app.space!).first,
      ))!.single;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await _open(tester, app, draft: draft);
      expect(find.text('新客户'), findsOneWidget);
      // A tag of the same name arrives from another device meanwhile.
      const synced = 'da000000-0000-4000-8000-000000000009';
      await app.ledger.save(
        app.space!,
        entityType: 'tag',
        scopeId: bookId,
        entityId: synced,
        payload: _tag('新客户'),
      );
      await tester.pumpAndSettle();
      await _save(tester);
      final view = await app.ledger.read(app.space!);
      expect(view.bills.single.payload['tag_ids'], [synced]);
    } finally {
      await _close(tester, app);
    }
  });

  testWidgets('Enter breaks the line and Ctrl+Enter saves', (tester) async {
    final app = (await tester.runAsync(_fixture))!;
    try {
      await _open(tester, app);
      final field = tester.widget<TextField>(_note);
      expect(field.maxLines, greaterThan(1));
      expect(field.textInputAction, TextInputAction.newline);
      await tester.tap(find.text('餐饮'));
      await tester.tap(find.byKey(const Key('entry-key-8')));
      await tester.enterText(_note, '一\n二');
      await tester.pumpAndSettle();
      expect((await app.ledger.read(app.space!)).bills, isEmpty);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
      final bill = (await app.ledger.read(app.space!)).bills.single;
      expect(bill.payload['note'], '一\n二');
    } finally {
      await _close(tester, app);
    }
  });

  testWidgets('detail shows the whole note and a tag opens its bills', (
    tester,
  ) async {
    final app = (await tester.runAsync(_fixture))!;
    const id = 'bb000000-0000-4000-8000-000000000071',
        other = 'bb000000-0000-4000-8000-000000000072';
    try {
      for (final (bill, tags) in [
        (id, [_trip]),
        (other, <String>[]),
      ]) {
        await app.ledger.save(
          app.space!,
          entityType: 'bill',
          scopeId: bookId,
          entityId: bill,
          payload: {
            'bill_type': 'expense',
            'book_id': bookId,
            'category_id': categoryId,
            'money': {
              'currency': 'CNY',
              'currency_scale': 2,
              'amount_minor': '100',
            },
            'business_date': '2026-10-20',
            'business_timezone': 'Asia/Shanghai',
            'note': '第一行\n第二行',
            'tag_ids': tags,
          },
        );
      }
      await tester.pumpWidget(
        MaterialApp(
          home: BillDetailPage(app: app, space: app.space!, entityId: id),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SelectableText>(find.byKey(const Key('bill-detail-note')))
            .data,
        '第一行\n第二行',
      );
      await tester.tap(find.byKey(const ValueKey('bill-detail-tag-$_trip')));
      await tester.pumpAndSettle();
      expect(find.byType(SearchPage), findsOneWidget);
      expect(find.byKey(const ValueKey('search-bill-$id')), findsOneWidget);
      expect(find.byKey(const ValueKey('search-bill-$other')), findsNothing);
      expect(
        find.byKey(const ValueKey('search-condition-#出差')),
        findsOneWidget,
      );
    } finally {
      await _close(tester, app);
    }
  });
}
