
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
  for (final text in const [1.0, 1.8]) {
    testWidgets('提醒点开就地回答（$text 倍字）', (tester) async {
      final said = <String>[];
      var open = false;
      await _show(
        tester,
        StatefulBuilder(
          builder: (context, set) => FtAsks(
            children: [
              FtAsk(
                text: '3 笔记成你付的',
                value: '978.00',
                open: open,
                onTap: () => set(() => open = !open),
                children: [
                  FtAskRow(
                    title: '名字很长很长很长的一笔装修材料',
                    detail: '阿宁记，12月14日，装修',
                    warning: '金额改过，看看对不对',
                    amount: '12,640.00',
                    answers: [
                      FtAnswer('没错', onPressed: () => said.add('没错')),
                      FtAnswer('不是我付的', onPressed: () => said.add('不是')),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
        text: text,
      );
      expect(find.text('没错'), findsNothing);
      await tester.tap(find.text('3 笔记成你付的'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('没错'));
      await tester.tap(find.text('不是我付的'));
      expect(said, ['没错', '不是']);
      expect(tester.takeException(), isNull);
    });
  }

  test('没放照片时的一笔：同一个人总是一样，不同的人不一样，都在圆里', () {
    final seen = <String>{};
    for (final id in const ['a', 'b', '7d1c', '小满', 'user-12']) {
      final pen = facePen(id);
      expect(pen, facePen(id));
      seen.add('${pen[7]} ${pen[30]}');
      for (final at in pen) {
        expect((at - const Offset(20, 20)).distance, lessThan(20));
      }
    }
    expect(seen, hasLength(5));
  });

  testWidgets('头像不给读屏念', (tester) async {
    final semantics = tester.ensureSemantics();
    await _show(
      tester,
      const Row(children: [FtFace('a'), FtFace.person('b'), FtFace.blank()]),
    );
    expect(find.byType(FtFace), findsNWidgets(3));
    expect(
      tester.getSemantics(find.byType(ListView)).toStringDeep(),
      isNot(contains('label')),
    );
    semantics.dispose();
  });

  for (final text in const [1.0, 1.8]) {
    testWidgets('一人一根柱：点一根只看这个人，再点取消（$text 倍字）', (tester) async {
      Object? who;
      await _show(
        tester,
        FtTopArea(
          child: StatefulBuilder(
            builder: (context, set) => FtColumns(
              selected: who,
              onSelected: (next) => set(() => who = next),
              columns: const [
                FtColumn('me', '我', 1, text: '128,620'),
                FtColumn('a', '名字很长的一个人', .5, text: '5,340'),
                FtColumn('m', '妈妈', .2, fill: FtFill.outline),
                FtColumn('n', '没写', 0, fill: FtFill.hatched),
              ],
            ),
          ),
        ),
        text: text,
      );
      await tester.tap(find.byKey(const ValueKey('column-a')));
      await tester.pumpAndSettle();
      expect(who, 'a');
      await tester.tap(find.byKey(const ValueKey('column-a')));
      await tester.pumpAndSettle();
      expect(who, isNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('一件事、两种做法、二维码都放得下（$text 倍字）', (tester) async {
      var wipe = false;
      final said = <String>[];
      await _show(
        tester,
        StatefulBuilder(
          builder: (context, set) => Column(
            children: [
              FtNotice(
                leading: const FtFace('a'),
                title: '名字很长的一个人想请另一个人离开',
                detail: '对方也看得到这个申请',
                answers: [
                  FtAnswer('同意', onPressed: () => said.add('同意')),
                  FtAnswer('不同意', onPressed: () => said.add('不同意')),
                ],
              ),
              for (final value in const [false, true])
                FtWay(
                  title: value ? '一笔勾销' : '回到我的账本',
                  note: '你的花销和账户余额都不变',
                  selected: wipe == value,
                  onTap: () => set(() => wipe = value),
                  child: Text(value ? '密码' : '账本'),
                ),
              const FtFaces(
                people: [
                  FtFacing('a', '阿宁', FtFace('a', size: 56)),
                  FtFacing('n', '加一个', FtFace.blank(size: 56), faint: true),
                ],
              ),
              const FtQr('https://example.test/#/join/abc', says: '二维码'),
            ],
          ),
        ),
        text: text,
      );
      expect(find.text('账本'), findsOneWidget);
      await tester.tap(find.text('一笔勾销'));
      await tester.pumpAndSettle();
      expect(find.text('密码'), findsOneWidget);
      expect(find.text('账本'), findsNothing);
      await tester.tap(find.text('不同意'));
      expect(said, ['不同意']);
      expect(tester.takeException(), isNull);
    });
  }
}
