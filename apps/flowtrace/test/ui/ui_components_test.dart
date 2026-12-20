import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/ui/ui.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  double width = 1280,
  double textScale = 1,
}) async {
  tester.view.physicalSize = Size(width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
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

void main() {
  testWidgets(
    'user swatches have a readable selection and preserve the stored value',
    (tester) async {
      var selected = false;
      await _pump(
        tester,
        Row(
          children: [
            FtColorSwatch(
              '#F2A4CB',
              selected: true,
              onTap: () => selected = true,
            ),
            const FtColorSwatch('bad'),
          ],
        ),
      );
      await tester.tap(find.byIcon(Icons.check_rounded));
      expect(selected, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
  test('glyph uses a whole grapheme', () {
    expect(FtGlyph.glyphFor('👩‍🍳餐饮'), '👩‍🍳');
    expect(FtGlyph.glyphFor('工资', 'e\u0301'), 'e\u0301');
  });
  testWidgets('action bar accepts an expanded button on wide screens', (
    tester,
  ) async {
    await _pump(
      tester,
      Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          FtActionBar(
            button: FtButton('导入 105 笔', expand: true, onPressed: () {}),
            caption: '导入后随时可以一键撤销',
          ),
        ],
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.text('导入 105 笔'), findsOneWidget);
  });

  testWidgets('pill button and meter survive narrow large text', (
    tester,
  ) async {
    await _pump(
      tester,
      Wrap(
        children: [
          FtPillButton('招商银行储蓄卡尾号一二三四', onTap: () {}),
          const SizedBox(
            width: 300,
            child: FtMeter(
              value: 1.4,
              over: true,
              left: '预算 90,071,992,547,419.93',
              right: '超出 90,071,992,547,409.93',
            ),
          ),
        ],
      ),
      width: 390,
      textScale: 1.8,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('meter draws a visible fill', (tester) async {
    await _pump(tester, const SizedBox(width: 400, child: FtMeter(value: .5)));
    final fills = tester.widgetList<FractionallySizedBox>(
      find.byType(FractionallySizedBox),
    );
    expect(fills.single.widthFactor, closeTo(.5, .001));
    final box = tester.getSize(
      find.descendant(
        of: find.byType(FractionallySizedBox),
        matching: find.byType(ColoredBox),
      ),
    );
    expect(box.height, 4);
    expect(box.width, closeTo(200, .5));
  });
}
