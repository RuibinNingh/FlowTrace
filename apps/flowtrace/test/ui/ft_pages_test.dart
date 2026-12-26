import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _show(WidgetTester tester, Widget child, {double width = 390}) {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: ListView(children: [child])),
    ),
  );
}

void main() {
  testWidgets('a lamp toggles, a fixed one does not', (tester) async {
    final toggled = <Object>[];
    await _show(
      tester,
      FtTopArea(
        child: FtLamps(
          lamps: const [
            FtLamp('read', '账单', on: true, says: '查看账单', fixed: true),
            FtLamp('write', '记账', on: false, says: '记账和修改'),
          ],
          onToggle: toggled.add,
        ),
      ),
    );
    await tester.tap(find.bySemanticsLabel('查看账单'));
    await tester.tap(find.bySemanticsLabel('记账和修改'));
    await tester.pumpAndSettle();
    expect(toggled, ['write']);
  });

  testWidgets('both ends of the stems can be dragged', (tester) async {
    var range = (0, 29);
    await _show(
      tester,
      StatefulBuilder(
        builder: (context, setState) => FtTopArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: FtStems(
              slots: 30,
              label: '哪一段日子',
              stems: [
                for (var i = 0; i < 30; i++) (slot: i, size: .5, strong: true),
              ],
              range: range,
              onRange: (from, to) => setState(() => range = (from, to)),
            ),
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(FtStems));
    await tester.dragFrom(
      Offset(box.left + 4, box.top + 30),
      Offset(box.width / 2, 0),
    );
    await tester.pumpAndSettle();
    expect(range.$1, inInclusiveRange(12, 17));
    expect(range.$2, 29);
  });

  testWidgets('a value that cannot be copied says so', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        throw PlatformException(code: 'denied');
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await _show(tester, const FtSecret(label: '邀请码', value: 'abc'));
    await tester.tap(find.text('复制'));
    await tester.pump();
    expect(find.text('没能复制，请选中文字后手动复制。'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('either side of a conflict can be kept', (tester) async {
    final kept = <String>[];
    await _show(
      tester,
      FtVersus(
        sides: [
          for (final who in ['这台设备上', '服务器上'])
            FtVersusSide(
              who: who,
              title: '午饭',
              action: '留这个',
              onTap: () => kept.add(who),
            ),
        ],
      ),
    );
    await tester.tap(find.text('服务器上'));
    expect(kept, ['服务器上']);
  });

  testWidgets('columns stand side by side only when wide', (tester) async {
    for (final (width, beside) in [(390.0, false), (1280.0, true)]) {
      await _show(
        tester,
        width: width,
        const FtSplit(
          columns: [
            [FtBlock('左', children: [])],
            [FtBlock('右', children: [])],
          ],
        ),
      );
      final left = tester.getTopLeft(find.text('左'));
      final right = tester.getTopLeft(find.text('右'));
      expect(right.dy == left.dy, beside);
    }
  });

  testWidgets('a long value leaves room for its name on a narrow phone', (
    tester,
  ) async {
    await _show(
      tester,
      width: 320,
      FtListItem(title: '文件里的分类', value: '很长很长的分类名字' * 4, onTap: () {}),
    );
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text('文件里的分类')).width, greaterThan(80));
  });
}
