import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pump(WidgetTester tester, Widget child, {bool still = false}) {
  tester.view.physicalSize = const Size(390, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: Scaffold(body: Column(children: [child])),
        ),
      ),
    ),
  );
}

void main() {
  const number = Key('number');
  String shown(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(number)).data!;
  Widget figure(String lead, String value, Object? turn) => FtTopArea(
    child: FtTopFigure(
      lead: lead,
      value: value,
      text: '说明$turn',
      turn: turn,
      valueKey: number,
    ),
  );

  testWidgets('a number counts over to another category, not along the line', (
    tester,
  ) async {
    await _pump(tester, figure('花了', '5,483.80', 1));
    await tester.pumpAndSettle();
    await _pump(tester, figure('到3日', '3,000.00', 1));
    expect(shown(tester), '3,000.00');

    await _pump(tester, figure('餐饮花了', '38.05', 2));
    expect(shown(tester), '3,000.00');
    await tester.pump(const Duration(milliseconds: 80));
    final first = shown(tester);
    expect(first, matches(r'^[12],\d{3}\.\d\d$'));
    // Another choice on the way goes on from the number that is shown.
    await _pump(tester, figure('居住花了', '2,800.00', 3));
    expect(shown(tester), first);
    await tester.pumpAndSettle();
    expect(shown(tester), '2,800.00');
    expect(find.text('居住花了'), findsOneWidget);
    expect(find.text('说明3'), findsOneWidget);

    // What cannot be counted is simply replaced.
    await _pump(tester, figure('居住花了', '****', 4));
    expect(shown(tester), '****');
    await tester.pumpAndSettle();
    await _pump(tester, figure('花了', '10.00', 5), still: true);
    expect(shown(tester), '10.00');
  });

  for (final still in [false, true]) {
    testWidgets('new content waits for the old to dim (still: $still)', (
      tester,
    ) async {
      var swaps = 0;
      Widget swap(int id, String text) =>
          FtSwap(id: id, onSwap: () => swaps++, child: Text(text));
      await _pump(tester, swap(1, '旧'), still: still);
      await _pump(tester, swap(1, '旧账'), still: still);
      expect(find.text('旧账'), findsOneWidget);
      await _pump(tester, swap(2, '新'), still: still);
      expect(find.text('旧账'), findsOneWidget);
      await _pump(tester, swap(3, '更新'), still: still);
      await tester.pumpAndSettle();
      expect(find.text('更新'), findsOneWidget);
      expect(find.text('旧账'), findsNothing);
      // Without motion each change is made at once.
      expect(swaps, still ? 2 : 1);
      expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1);
    });
  }

  testWidgets('focus is marked for the keyboard, not after a click', (
    tester,
  ) async {
    await _pump(
      tester,
      FtOptions<int>(
        options: const [FtOption(1, '一'), FtOption(2, '二')],
        selected: 1,
        onSelected: (_) {},
      ),
    );
    double mark() => tester
        .widget<InkWell>(find.byType(InkWell).first)
        .overlayColor!
        .resolve({WidgetState.focused})!
        .a;
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(mark(), greaterThan(0));
    await tester.tap(find.text('二'));
    await tester.pumpAndSettle();
    expect(mark(), 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    expect(mark(), greaterThan(0));
  });

  testWidgets('a new choice at the edge of the row is brought into view', (
    tester,
  ) async {
    final across = ScrollController();
    addTearDown(across.dispose);
    Widget row(int selected) => SingleChildScrollView(
      controller: across,
      scrollDirection: Axis.horizontal,
      child: FtOptions<int>(
        options: [for (var i = 0; i < 12; i++) FtOption(i, '选项$i')],
        selected: selected,
        onSelected: (_) {},
      ),
    );
    await _pump(tester, row(0));
    await tester.pumpAndSettle();
    await _pump(tester, row(1));
    await tester.pumpAndSettle();
    expect(across.offset, 0);
    await _pump(tester, row(8));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('选项8')).right, lessThan(390 - 40));
    await _pump(tester, row(0));
    await tester.pumpAndSettle();
    expect(across.offset, 0);
  });
}
