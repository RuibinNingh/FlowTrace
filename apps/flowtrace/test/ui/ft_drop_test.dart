import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/ui/ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _drop = ValueKey('ft-drop');
const _held = Duration(milliseconds: 200);

class _Row extends StatefulWidget {
  const _Row({this.scrolls = false, this.count = 4});
  final bool scrolls;
  final int count;
  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  final picks = <int>[];
  final across = ScrollController(), down = ScrollController();
  int selected = 0;
  @override
  Widget build(BuildContext context) {
    final row = FtOptions<int>(
      options: [for (var i = 0; i < widget.count; i++) FtOption(i, '选项$i')],
      selected: selected,
      onSelected: (value) => setState(() {
        picks.add(value);
        selected = value;
      }),
    );
    return Scaffold(
      body: ListView(
        controller: down,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: widget.scrolls
                ? SingleChildScrollView(
                    controller: across,
                    scrollDirection: Axis.horizontal,
                    child: row,
                  )
                : row,
          ),
          for (var i = 0; i < 40; i++) Text('row $i'),
        ],
      ),
    );
  }
}

Future<T> _pump<T extends State>(
  WidgetTester tester,
  Widget home, {
  bool glass = true,
  bool still = false,
  bool steady = true,
}) async {
  tester.view.physicalSize = const Size(390, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(() async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: FtGlassHost(enabled: glass, steady: steady, child: child!),
        ),
        home: home,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  await tester.pumpAndSettle();
  return tester.state(find.byWidget(home));
}

Future<void> _frames(WidgetTester tester, [int count = 40]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets('holding brings the glass there, letting go chooses ($kind)', (
      tester,
    ) async {
      final state = await _pump<_RowState>(tester, const _Row());
      expect(find.byType(FtGlass), findsNothing, reason: 'flat at rest');

      final hold = await tester.startGesture(
        tester.getCenter(find.text('选项2')),
        kind: kind,
      );
      await tester.pump(_held);
      await _frames(tester);
      double middle() => tester.getCenter(find.byKey(_drop)).dx;
      expect(middle(), closeTo(tester.getCenter(find.text('选项2')).dx, 1));
      expect(find.byType(FtGlass), findsOneWidget, reason: 'still held');
      expect(state.picks, isEmpty, reason: 'nothing changes while held');

      final between =
          (tester.getCenter(find.text('选项2')) +
              tester.getCenter(find.text('选项3'))) /
          2;
      await hold.moveTo(between);
      await _frames(tester);
      expect(middle(), closeTo(between.dx, 1), reason: 'under the finger');

      await hold.moveTo(tester.getCenter(find.text('选项3')));
      await _frames(tester);
      expect(state.picks, isEmpty);
      await hold.up();
      await tester.pumpAndSettle();
      expect(state.picks, [3]);
      expect(middle(), closeTo(tester.getCenter(find.text('选项3')).dx, .5));
      expect(find.byType(FtGlass), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final (steady, picture, over) in [
    (true, false, false),
    (false, false, true),
    (true, true, true),
  ]) {
    testWidgets('glass passes ${over ? 'over' : 'under'} '
        '${picture ? 'a picture' : 'the options'}, steady $steady', (
      tester,
    ) async {
      await _pump<State>(
        tester,
        Scaffold(
          body: Center(
            child: FtDrop(
              selected: 0,
              picture: picture,
              onSelected: (_) {},
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < 3; i++)
                    FtDropSpot(
                      value: i,
                      child: SizedBox(
                        width: 80,
                        height: 40,
                        child: Text('项$i'),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        steady: steady,
      );
      final hold = await tester.startGesture(tester.getCenter(find.text('项2')));
      await tester.pump(_held);
      await _frames(tester);
      final glass = tester.widget<FtGlass>(find.byType(FtGlass));
      expect(glass.sources, hasLength(over ? 1 : 0));
      final order = [
        for (final element
            in find
                .byWidgetPredicate(
                  (w) => w is FtGlass || w is Text && w.data == '项2',
                )
                .evaluate())
          element.widget is FtGlass,
      ];
      expect(order, over ? [false, true] : [true, false]);
      await hold.up();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the glass sets off with the press, before anything is chosen', (
    tester,
  ) async {
    final state = await _pump<_RowState>(tester, const _Row());
    double middle() => tester.getCenter(find.byKey(_drop)).dx;
    final start = middle(), there = tester.getCenter(find.text('选项2')).dx;
    final press = await tester.startGesture(
      tester.getCenter(find.text('选项2')),
      kind: PointerDeviceKind.mouse,
    );
    await _frames(tester, 3);
    expect(middle(), greaterThan(start + 2));
    await _frames(tester, 9);
    expect(middle(), closeTo(there, 14), reason: 'there within 0.2 s');
    expect(state.picks, isEmpty);
    await press.up();
    await tester.pumpAndSettle();
    expect(state.picks, [2]);
  });

  testWidgets('a tap chooses once and a cancelled hold goes back', (
    tester,
  ) async {
    final state = await _pump<_RowState>(tester, const _Row());
    await tester.tap(find.text('选项1'));
    await tester.pumpAndSettle();
    expect(state.picks, [1]);

    final hold = await tester.startGesture(tester.getCenter(find.text('选项3')));
    await tester.pump(_held);
    await _frames(tester);
    await hold.cancel();
    await tester.pumpAndSettle();
    expect(state.picks, [1]);
    expect(
      tester.getCenter(find.byKey(_drop)).dx,
      closeTo(tester.getCenter(find.text('选项1')).dx, .5),
    );
  });

  testWidgets('a quick slide follows, a vertical one scrolls the page', (
    tester,
  ) async {
    final state = await _pump<_RowState>(tester, const _Row());
    await tester.dragFrom(
      tester.getCenter(find.text('选项0')),
      tester.getCenter(find.text('选项2')) - tester.getCenter(find.text('选项0')),
    );
    await tester.pumpAndSettle();
    expect(state.picks, [2]);
    await tester.drag(find.text('选项1'), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(state.picks, [2]);
    expect(state.down.offset, greaterThan(50));
  });

  testWidgets('a scrolling row scrolls, a hold slides and reaches the rest', (
    tester,
  ) async {
    final state = await _pump<_RowState>(
      tester,
      const _Row(scrolls: true, count: 14),
    );
    await tester.drag(find.text('选项3'), const Offset(-120, 0));
    await tester.pumpAndSettle();
    expect(state.picks, isEmpty);
    expect(state.across.offset, greaterThan(50));

    state.across.jumpTo(0);
    await tester.pump();
    final y = tester.getCenter(find.text('选项1')).dy;
    final hold = await tester.startGesture(tester.getCenter(find.text('选项1')));
    await tester.pump(_held);
    await hold.moveTo(Offset(385, y));
    await _frames(tester, 240);
    expect(
      state.across.offset,
      closeTo(state.across.position.maxScrollExtent, 1),
    );
    await hold.up();
    await tester.pumpAndSettle();
    expect(state.picks, [13]);
  });

  testWidgets('works on paper and with reduced motion', (tester) async {
    final state = await _pump<_RowState>(
      tester,
      const _Row(),
      glass: false,
      still: true,
    );
    final hold = await tester.startGesture(tester.getCenter(find.text('选项2')));
    await tester.pump(_held);
    await tester.pump();
    expect(
      tester.getCenter(find.byKey(_drop)).dx,
      closeTo(tester.getCenter(find.text('选项2')).dx, .5),
    );
    expect(find.byType(FtGlass), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
    await hold.up();
    await tester.pumpAndSettle();
    expect(state.picks, [2]);
  });

  testWidgets('in a grid only options can be held or chosen', (tester) async {
    final picks = <Object>[];
    var more = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SizedBox(
            width: 300,
            child: FtDrop(
              selected: 0,
              onSelected: picks.add,
              child: Wrap(
                children: [
                  for (var i = 0; i < 5; i++)
                    SizedBox(
                      width: 100,
                      height: 44,
                      child: FtDropSpot(value: i, child: Text('格$i')),
                    ),
                  SizedBox(
                    width: 100,
                    height: 44,
                    child: InkWell(
                      onTap: () => more++,
                      child: const Text('更多'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    var hold = await tester.startGesture(const Offset(150, 22));
    await tester.pump(_held);
    await hold.moveTo(const Offset(250, 66));
    await _frames(tester);
    await hold.up();
    await tester.pumpAndSettle();
    expect(picks, isEmpty, reason: 'let go over a cell that is no option');

    hold = await tester.startGesture(const Offset(250, 22));
    await tester.pump(_held);
    await hold.moveTo(const Offset(150, 66));
    await _frames(tester);
    await hold.up();
    await tester.pumpAndSettle();
    expect(picks, [4]);

    await tester.longPressAt(const Offset(250, 66));
    await tester.pumpAndSettle();
    expect(more, 1);
    expect(picks, [4]);
  });

  testWidgets('the drop stays on the tip when figures change midway', (
    tester,
  ) async {
    FtTraceData data(double last) =>
        FtTraceData(id: 'same', values: [0, 10, 20, last], slots: 4, upto: 3);
    final figures = ValueNotifier(data(30));
    addTearDown(figures.dispose);
    await _pump<State>(
      tester,
      Scaffold(
        body: ValueListenableBuilder(
          valueListenable: figures,
          builder: (context, value, _) => FtTrace(
            data: value,
            height: 120,
            semanticLabel: '走势',
            onPick: (_, _) {},
          ),
        ),
      ),
    );
    double bead() => tester.getCenter(find.byType(FtGlass)).dx;
    await tester.pumpAndSettle();
    final end = bead();
    figures.value = FtTraceData(
      id: 'other',
      values: const [0, 5, 9, 12],
      slots: 4,
      upto: 3,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(bead(), lessThan(end - 20), reason: 'drawn again from the start');
    figures.value = FtTraceData(
      id: 'other',
      values: const [0, 5, 9, 14],
      slots: 4,
      upto: 3,
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 345));
    expect(bead(), closeTo(end, 2));
    await tester.pumpAndSettle();
  });
}
