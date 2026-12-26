import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/ui/gallery/ui_gallery_page.dart';
import 'package:flowtrace/ui/ui.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 390,
  double textScale = 1,
  bool dark = false,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: c!,
      ),
      home: Scaffold(body: child),
    ),
  );
  await tester.pumpAndSettle();
}

class _Line extends StatefulWidget {
  const _Line();
  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  int? mark;
  bool? done;
  @override
  Widget build(BuildContext context) => FtTopArea(
    child: FtTrace(
      data: const FtTraceData(
        id: 'november',
        slots: 10,
        upto: 4,
        values: [0, 10, 10, 30, 60],
        before: [0, 20, 40, 60, 80, 90, 90, 90, 90, 90, 95],
        limit: 120,
      ),
      height: 120,
      mark: mark,
      semanticLabel: '走势',
      describe: (slot) => slot == null ? '现在' : '第 $slot 天',
      onPick: (slot, over) => setState(() {
        mark = slot;
        done = over;
      }),
    ),
  );
}

void main() {
  testWidgets('the line is read out and stepped day by day', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, const _Line());
    final state = tester.state<_LineState>(find.byType(_Line));
    SemanticsFinder at(String value) => find.semantics.byValue(value);
    // At the end there is no later day to go to.
    expect(at('现在'), findsOne);
    expect(
      at(
        '现在',
      ).evaluate().first.getSemanticsData().hasAction(SemanticsAction.increase),
      isFalse,
    );
    tester.semantics.decrease(at('现在'));
    await tester.pumpAndSettle();
    expect(state.mark, 3);
    tester.semantics.increase(at('第 3 天'));
    await tester.pumpAndSettle();
    expect(state.mark, 4);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('dragging picks a day and never one that has not come', (
    tester,
  ) async {
    await _pump(tester, const _Line());
    final state = tester.state<_LineState>(find.byType(_Line));
    final box = tester.getRect(find.byType(FtTrace));
    final finger = await tester.startGesture(
      box.centerLeft + const Offset(20, 0),
    );
    await finger.moveBy(const Offset(40, 0));
    await finger.moveTo(box.centerLeft + Offset(box.width * .25, 0));
    await tester.pump();
    expect((state.mark, state.done), (3, false));
    await finger.moveTo(box.centerRight - const Offset(4, 0));
    await tester.pump();
    expect(state.mark, 4);
    await finger.up();
    await tester.pumpAndSettle();
    expect((state.mark, state.done), (4, true));
    await tester.tapAt(box.centerLeft + Offset(box.width * .15, 0));
    await tester.pumpAndSettle();
    expect(state.mark, 2);
  });

  test('the more it costs, the heavier it is written', () {
    int amount(double yuan) => FlowHeft.amount(yuan).value;
    expect(amount(0), FontWeight.w400.value);
    expect(amount(5), FontWeight.w400.value);
    expect(amount(5000), FontWeight.w700.value);
    for (final (less, more) in [(5.0, 60.0), (60.0, 400.0), (400.0, 3000.0)]) {
      expect(amount(more), greaterThan(amount(less)));
    }
    expect(FlowHeft.title(5000), FontWeight.w600);
  });

  testWidgets('a day with one bill fits at every text size', (tester) async {
    for (final scale in [1.0, 1.3, 1.8, 2.4]) {
      late double height;
      await _pump(
        tester,
        textScale: scale,
        Builder(
          builder: (context) {
            height = FtDayBlock.heightOf(context, 1);
            return Align(
              alignment: Alignment.topCenter,
              child: SizedBox(
                height: height,
                child: const FtDayBlock(
                  day: '25',
                  word: '星期四',
                  children: [
                    FtBillLine(
                      title: '一个很长很长很长很长很长很长的标题',
                      detail: '餐饮 / 晚餐',
                      amount: '90,071,992,547,409.93',
                      yuan: 88,
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
      expect(tester.takeException(), isNull, reason: '$scale');
    }
  });

  testWidgets('the drop sits under the option that is selected', (
    tester,
  ) async {
    var selected = 'a';
    late StateSetter update;
    await _pump(
      tester,
      Center(
        child: StatefulBuilder(
          builder: (context, set) {
            update = set;
            return FtOptions<String>(
              options: const [
                FtOption('a', '支出', key: Key('a')),
                FtOption('b', '收入，很长的一项', key: Key('b')),
              ],
              selected: selected,
              onSelected: (value) => set(() => selected = value),
            );
          },
        ),
      ),
    );
    Rect drop() => tester.getRect(find.byKey(const ValueKey('ft-drop')));
    expect(drop().center.dx, tester.getCenter(find.byKey(const Key('a'))).dx);
    await tester.tap(find.byKey(const Key('b')));
    await tester.pumpAndSettle();
    expect(selected, 'b');
    expect(drop().center.dx, tester.getCenter(find.byKey(const Key('b'))).dx);
    expect(drop().width, tester.getSize(find.byKey(const Key('b'))).width);
    update(() => selected = 'none');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ft-drop')), findsNothing);
  });

  testWidgets('form cells, choices and keypad work at large text and dark', (
    tester,
  ) async {
    final note = TextEditingController();
    addTearDown(note.dispose);
    final keys = <String>[];
    var opened = 0, submitted = 0, done = 0, again = 0, picked = 0;
    await _pump(
      tester,
      dark: true,
      textScale: 1.8,
      Column(
        children: [
          Row(
            children: [
              Expanded(
                child: FtCell(
                  key: const Key('cell'),
                  label: '日期',
                  value: '11月15日',
                  onTap: () => opened++,
                ),
              ),
              const Expanded(
                child: FtCell(
                  label: '账户',
                  empty: '不关联',
                  active: true,
                  onTap: null,
                ),
              ),
            ],
          ),
          FtInputCell(
            label: '备注',
            fieldKey: const Key('note'),
            controller: note,
            lines: 3,
            onSubmit: () => submitted++,
          ),
          FtChoice('出差', selected: true, onTap: () => picked++),
          const Spacer(),
          FtKeypad(
            onKey: keys.add,
            done: '完成',
            onDone: () => done++,
            again: '再记',
            onAgain: () => again++,
          ),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('cell')));
    await tester.tap(find.text('出差'));
    for (final key in ['1', '+', '.', '⌫', '再记', '保存']) {
      await tester.tap(find.byKey(Key('entry-key-$key')));
    }
    expect(keys, ['1', '+', '.', '⌫']);
    expect((opened, picked, again, done), (1, 1, 1, 1));
    final field = tester.getSemantics(find.byKey(const Key('note')));
    expect(field.label, startsWith('备注'), reason: '读屏要念得出这一格的名字');
    expect(field.flagsCollection.isTextField, isTrue);
    await tester.enterText(find.byKey(const Key('note')), '一\n二');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect((submitted, note.text), (1, '一\n二'));
  });

  testWidgets('every sample in the gallery fits a phone and a desktop', (
    tester,
  ) async {
    for (final (width, dark) in [(360.0, true), (1280.0, false)]) {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          home: const UiGalleryPage(),
        ),
      );
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 16; i++) {
        expect(tester.takeException(), isNull, reason: '$width 第 $i 屏');
        await tester.drag(list, const Offset(0, -700));
        // 进度示例一直在动，等不到静止。
        await tester.pump(const Duration(milliseconds: 400));
      }
      expect(tester.takeException(), isNull);
    }
  });
}
