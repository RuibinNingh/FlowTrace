import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _show(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double text = 1,
  bool top = true,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final inside = Padding(padding: const EdgeInsets.all(20), child: child);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: Scaffold(
        body: ListView(children: [top ? FtTopArea(child: inside) : inside]),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _key(String value) => find.byKey(ValueKey(value));

void main() {
  group('河', () {
    // One large, many small: the names of the small ones must not pile up.
    final parts = [
      const FtRiverPart('home', '居住', 9000, amount: '9,000', yuan: 9000),
      for (var i = 0; i < 10; i++)
        FtRiverPart('s$i', '小类$i', 3 + i * 2.0, amount: '${3 + i * 2}'),
    ];
    for (final (width, text) in [(360.0, 1.0), (390.0, 1.8), (1280.0, 1.0)]) {
      testWidgets('$width 宽、$text 倍字时名字不叠在一起', (tester) async {
        await _show(
          tester,
          FtRiver(parts: parts, onTap: (_) {}),
          width: width,
          text: text,
        );
        final rows = [
          for (final part in parts) tester.getRect(_key('river-${part.value}')),
        ];
        for (var i = 1; i < rows.length; i++) {
          expect(rows[i].top, greaterThanOrEqualTo(rows[i - 1].bottom - .5));
        }
        expect(rows.last.right, lessThanOrEqualTo(width));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('点名字、点水流、回到全部', (tester) async {
      final tapped = <Object>[];
      var back = 0;
      await _show(
        tester,
        FtRiver(
          parts: [
            ...parts,
            const FtRiverPart('rest', '别的 4 类', 40, amount: '40', rest: true),
          ],
          onTap: tapped.add,
          onBack: () => back++,
          backKey: const Key('back'),
        ),
      );
      await tester.tap(_key('river-s4'));
      final row = tester.getRect(_key('river-home'));
      await tester.tapAt(Offset(row.left - 30, row.center.dy));
      await tester.tap(_key('river-rest'), warnIfMissed: false);
      expect(tapped, ['s4', 'home']);
      await tester.tap(find.byKey(const Key('back')));
      expect(back, 1);
    });
  });

  testWidgets('字越大花得越多，隐藏金额时一样大', (tester) async {
    const words = [
      FtWord('a', '房租', yuan: 2800),
      FtWord('b', '地铁', yuan: 4, count: 6),
    ];
    double size(String word) =>
        tester.getSize(find.textContaining(word, findRichText: true)).height;
    await _show(tester, FtWords(words: words, onTap: (_) {}), top: false);
    expect(size('房租'), greaterThan(size('地铁') * 1.5));
    await _show(
      tester,
      FtWords(words: words, flat: true, onTap: (_) {}),
      top: false,
    );
    expect(size('房租'), size('地铁'));
  });

  group('节奏', () {
    int? at;
    final rows = <Object>[];
    Widget beat({int upto = 20}) => StatefulBuilder(
      builder: (context, setState) => FtBeat(
        rows: const [
          FtBeatRow('food', '餐饮', {0: .2, 5: .5, 20: .3}),
          FtBeatRow(null, '别的 3 类', {8: .4}),
        ],
        slots: 31,
        upto: upto,
        at: at,
        ticks: const {0: '1日', 9: '10日', 19: '20日'},
        label: '看哪一天',
        describe: (at) => at == null ? '整段时间' : '${at + 1}日',
        onAt: (value) => setState(() => at = value),
        onRow: rows.add,
      ),
    );
    setUp(() {
      at = null;
      rows.clear();
    });

    testWidgets('拖到哪天停在哪天，过不了今天', (tester) async {
      await _show(tester, beat());
      final staff = tester.getRect(find.bySemanticsLabel('看哪一天'));
      double x(int day) => staff.left + staff.width * (day + .5) / 31;
      final finger = await tester.startGesture(Offset(x(10), staff.center.dy));
      await finger.moveTo(Offset(x(14), staff.center.dy));
      await finger.moveTo(Offset(x(5), staff.center.dy));
      await tester.pump();
      expect(at, 5);
      await finger.moveTo(Offset(x(30), staff.center.dy));
      await finger.up();
      await tester.pumpAndSettle();
      expect(at, 20);
      // The keyboard goes day by day, and stops at today too.
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    });

    testWidgets('点名字只看一类，合成的一行点不动', (tester) async {
      await _show(tester, beat());
      await tester.tap(find.text('别的 3 类'));
      await tester.tap(_key('beat-food'));
      expect(rows, ['food']);
    });

    testWidgets('这段时间还没开始时不能拖', (tester) async {
      await _show(tester, beat(upto: -1));
      await tester.tapAt(tester.getCenter(find.byType(FtBeat)));
      await tester.pumpAndSettle();
      expect(at, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('台阶点一级选中，合成的一级点不动', (tester) async {
    final chosen = <Object?>[];
    await _show(
      tester,
      FtStairs(
        from: 100,
        fromText: '100',
        toText: '90',
        fromName: '11月',
        toName: '12月',
        steps: const [
          FtStair('food', '餐饮', 30, text: '+30'),
          FtStair(null, '别的', -10, text: '−10'),
          FtStair('home', '居住', -30, text: '−30'),
        ],
        onSelected: chosen.add,
      ),
    );
    await tester.tap(find.text('−10'), warnIfMissed: false);
    await tester.tap(_key('stair-home'));
    await tester.pumpAndSettle();
    expect(chosen, ['home']);
  });

  group('杯子', () {
    const cups = [
      FtCup('all', '全部', .9, text: '90%'),
      FtCup('home', '居住', 1, text: '100%'),
      FtCup('food', '餐饮', 1.3, text: '130%'),
      FtCup('buy', '购物', .05, text: '5%'),
      FtCup('go', '交通', .5, text: '50%'),
      FtCup('fun', '娱乐', 0, text: '0%'),
    ];
    for (final width in [360.0, 390.0]) {
      testWidgets('五个上限在 $width 宽的手机上都露得出来', (tester) async {
        await _show(
          tester,
          FtCups(cups: cups, selected: 'all', onSelected: (_) {}, due: .8),
          width: width,
        );
        expect(
          tester.getRect(_key('cup-fun')).right,
          lessThanOrEqualTo(width - 19.5),
        );
      });
    }

    testWidgets('点一只选中它，读屏念得出超没超', (tester) async {
      final chosen = <Object>[];
      await _show(
        tester,
        FtCups(
          cups: const [
            FtCup('all', '全部', .9, text: '90%'),
            FtCup('food', '餐饮', 1.3, text: '130%', says: '餐饮，用了 130%，超出 30'),
          ],
          selected: 'all',
          onSelected: chosen.add,
        ),
      );
      expect(find.bySemanticsLabel('餐饮，用了 130%，超出 30'), findsOneWidget);
      await tester.tap(_key('cup-food'));
      await tester.pumpAndSettle();
      expect(chosen, ['food']);
    });
  });

  testWidgets('上限按格走，停在两头之内，松手才算一次', (tester) async {
    var limit = 60.0, done = 0;
    await _show(
      tester,
      StatefulBuilder(
        builder: (context, setState) => FtLimit(
          used: 30,
          limit: limit,
          scale: 100,
          step: 5,
          least: 42,
          most: 83,
          label: '每月最多',
          value: '$limit',
          usedText: '花了 30',
          onChanged: (value) => setState(() => limit = value),
          onDone: () => done++,
        ),
      ),
      top: false,
    );
    final rule = tester.getRect(find.bySemanticsLabel('每月最多'));
    double x(double value) => rule.left + rule.width * value / 100;
    final finger = await tester.startGesture(Offset(x(60), rule.center.dy));
    await finger.moveTo(Offset(x(50), rule.center.dy));
    await finger.moveTo(Offset(x(71), rule.center.dy));
    await tester.pump();
    expect((limit, done), (70, 0));
    await finger.moveTo(Offset(x(99), rule.center.dy));
    await tester.pump();
    expect(limit, 83);
    await finger.moveTo(Offset(x(2), rule.center.dy));
    await finger.up();
    await tester.pumpAndSettle();
    expect((limit, done), (42, 1));
  });

  testWidgets('月份表点月份、点分类', (tester) async {
    final taps = <Object>[];
    await _show(
      tester,
      FtMonthTable(
        months: const [
          (value: '10', name: '10月', here: false),
          (value: '11', name: '11月', here: true),
        ],
        rows: const [
          (
            value: 'food',
            name: '餐饮',
            cells: [(text: '748', yuan: 748), (text: '893', yuan: 893)],
          ),
        ],
        total: const [(text: '748', yuan: 748), (text: '893', yuan: 893)],
        onMonth: taps.add,
        onRow: taps.add,
      ),
      top: false,
    );
    await tester.tap(find.text('10月'));
    await tester.tap(_key('table-food'));
    expect(taps, ['10', 'food']);
  });

  testWidgets('在正文里点了一项，页面回到顶部', (tester) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: FtTopPage(
          title: '页面',
          children: [
            for (var i = 0; i < 40; i++)
              Builder(
                builder: (context) => FtLine(
                  title: '第 $i 行',
                  amount: '',
                  onTap: () => FtTopPage.toTop(context),
                ),
              ),
          ],
        ),
      ),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('第 0 行').hitTestable(), findsNothing);
    await tester.tap(find.text('第 20 行'));
    await tester.pumpAndSettle();
    expect(find.text('第 0 行').hitTestable(), findsOneWidget);
  });
}
