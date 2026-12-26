import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _show(
  WidgetTester tester,
  Widget child, {
  double width = 360,
  double text = 1,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: Scaffold(body: ListView(children: [child])),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  const books = [
    FtBookChoice('a', '日常', key: Key('a')),
    FtBookChoice('b', '名字特别特别长的一本装修账本', note: '和别人一起', key: Key('b')),
    FtBookChoice('c', '京都', note: '日元', on: false, key: Key('c')),
  ];

  for (final text in const [1.0, 1.8]) {
    testWidgets('选账本：勾是加减，名字是只看这一本（$text 倍字）', (tester) async {
      final said = <String>[];
      await _show(
        tester,
        FtBookPick(
          books: books,
          onToggle: (id) => said.add('勾$id'),
          onOnly: (id) => said.add('只看$id'),
          onAll: () => said.add('全选'),
          say: '不同的钱分开合计',
          more: '管理账本',
          onMore: () => said.add('管理'),
        ),
        text: text,
      );
      await tester.tap(find.byKey(const ValueKey('book-tick-b')));
      await tester.tap(find.byKey(const Key('c')));
      await tester.tap(find.byKey(const Key('book-pick-all')));
      await tester.tap(find.byKey(const Key('book-pick-more')));
      expect(said, ['勾b', '只看c', '全选', '管理']);
      expect(find.text('正在看'), findsNothing);
      for (final id in const ['a', 'b', 'c']) {
        final tick = tester.getSize(find.byKey(ValueKey('book-tick-$id')));
        expect(tick.height, greaterThanOrEqualTo(44));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('全选时“全选”按不了，只剩一本时写“正在看”', (tester) async {
    Widget pick(List<FtBookChoice> books) => FtBookPick(
      books: books,
      onToggle: (_) {},
      onOnly: (_) {},
      onAll: () {},
    );
    await _show(tester, pick(const [FtBookChoice('a', '日常')]));
    expect(find.text('正在看'), findsOneWidget);
    expect(
      tester
          .widget<FtTextAction>(find.byKey(const Key('book-pick-all')))
          .onPressed,
      isNull,
    );
  });

  for (final width in const [360.0, 1400.0]) {
    testWidgets('展开的面板不出屏幕，点外面收起（$width）', (tester) async {
      await _show(
        tester,
        Builder(
          builder: (context) => Align(
            alignment: width > 700 ? Alignment.topRight : Alignment.topLeft,
            child: TextButton(
              onPressed: () => showFtPanel<void>(
                context,
                at:
                    (context.findRenderObject()! as RenderBox).localToGlobal(
                      Offset.zero,
                    ) &
                    const Size(100, 48),
                label: '看哪些账本',
                builder: (_) =>
                    const SizedBox(key: Key('inside'), height: 2000),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
        width: width,
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final view = tester.getRect(
        find
            .ancestor(
              of: find.byKey(const Key('inside')),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      expect(view.left, greaterThanOrEqualTo(8));
      expect(view.right, lessThanOrEqualTo(width - 8));
      expect(view.bottom, lessThanOrEqualTo(892));
      await tester.tapAt(Offset(width / 2, 898));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('inside')), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('提醒可以就地展开，也可以去别处', (tester) async {
    var open = false, went = false;
    await _show(
      tester,
      StatefulBuilder(
        builder: (context, set) => FtAsks(
          children: [
            FtAsk(
              text: '阿宁有 3 笔记成你付的',
              value: '418.00',
              open: open,
              onTap: () => set(() => open = !open),
              children: const [Text('晚饭')],
            ),
            FtAsk(text: '装修还没核对完', onTap: () => went = true),
          ],
        ),
      ),
      text: 1.8,
    );
    expect(find.text('晚饭'), findsNothing);
    await tester.tap(find.text('阿宁有 3 笔记成你付的'));
    await tester.pumpAndSettle();
    expect(find.text('晚饭'), findsOneWidget);
    await tester.tap(find.text('装修还没核对完'));
    expect(went, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('写淡和空心的一行都还看得到、点得到', (tester) async {
    final said = <String>[];
    FtBillLine line(String title, {bool faint = false, bool hollow = false}) =>
        FtBillLine(
          title: title,
          amount: '-120.00',
          yuan: 120,
          faint: faint,
          hollow: hollow,
          onTap: () => said.add(title),
        );
    await _show(
      tester,
      Column(
        children: [
          line('平常'),
          line('写淡', faint: true),
          line('空心', hollow: true),
        ],
      ),
    );
    for (final title in const ['平常', '写淡', '空心']) {
      await tester.tap(find.text(title));
    }
    expect(said, ['平常', '写淡', '空心']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('没有总数杯时，第一只杯子和别的一样宽', (tester) async {
    await _show(
      tester,
      FtTopArea(
        child: FtCups(
          lead: false,
          selected: 'a',
          onSelected: (_) {},
          cups: const [
            FtCup('a', '日常', .4, text: '516'),
            FtCup('b', '装修', .6, text: '1,264'),
          ],
        ),
      ),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('cup-a'))).width,
      closeTo(tester.getSize(find.byKey(const ValueKey('cup-b'))).width, .5),
    );
  });
}
