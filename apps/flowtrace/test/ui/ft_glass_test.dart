import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:drift/native.dart';
import 'package:flowtrace/app/app_theme.dart';
import 'package:flowtrace/data/local/app_database.dart';
import 'package:flowtrace/data/local/local_repository.dart';
import 'package:flowtrace/data/preferences/labs_controller.dart';
import 'package:flowtrace/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

const _items = [
  FtNavItem('流水'),
  FtNavItem('统计'),
  FtNavItem('资产'),
  FtNavItem('我的'),
];

class _Shell extends StatefulWidget {
  const _Shell({required this.onAdd});
  final VoidCallback onAdd;
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> {
  final _link = FtGlassLink();
  int selected = 0;
  int? picked;
  @override
  Widget build(BuildContext context) => Scaffold(
    extendBody: true,
    body: FtGlassSource(
      link: _link,
      child: FtNavShift(
        index: selected,
        child: ListView(
          children: [
            Text('page $selected picked $picked ${context.glass.name}'),
            FtMenuButton<int>(
              tooltip: '更多',
              onSelected: (value) => setState(() => picked = value),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 7, child: Text('编辑')),
                PopupMenuItem(value: 8, enabled: false, child: Text('不可用')),
              ],
            ),
            FtButton(
              '弹层',
              onPressed: () => showFtSheet<void>(
                context,
                title: '选择账户',
                builder: (_) => const Text('弹层内容'),
              ),
            ),
            for (var i = 0; i < 40; i++) Text('row $i'),
          ],
        ),
      ),
    ),
    bottomNavigationBar: FtNavBar(
      behind: _link,
      items: _items,
      selected: selected,
      onSelected: (value) => setState(() => selected = value),
      onAdd: widget.onAdd,
    ),
  );
}

Future<_ShellState> _pump(
  WidgetTester tester, {
  bool glass = true,
  bool still = false,
  bool contrast = false,
  double width = 390,
  ValueNotifier<bool>? steady,
  VoidCallback? onAdd,
}) async {
  final keep = steady ?? ValueNotifier(true);
  if (steady == null) addTearDown(keep.dispose);
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.runAsync(() async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: still, highContrast: contrast),
          child: ValueListenableBuilder(
            valueListenable: keep,
            builder: (_, steady, page) => RepaintBoundary(
              key: _screen,
              child: FtGlassHost(enabled: glass, steady: steady, child: page!),
            ),
            child: child,
          ),
        ),
        home: _Shell(onAdd: onAdd ?? () {}),
      ),
    );
    // The shader is read from the asset bundle.
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });
  await tester.pumpAndSettle();
  return tester.state(find.byType(_Shell));
}

const _screen = ValueKey('screen');

/// The pixels of [area] as they are on the screen now.
Future<List<int>> _pixels(WidgetTester tester, Rect area) async {
  final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(_screen));
  return (await tester.runAsync(() async {
    final image = await box.toImage();
    final ByteData bytes = (await image.toByteData(
      format: ui.ImageByteFormat.rawRgba,
    ))!;
    final width = image.width;
    image.dispose();
    return [
      for (var y = area.top.ceil(); y < area.bottom.floor(); y++)
        for (var x = area.left.ceil(); x < area.right.floor(); x++)
          bytes.getUint32((y * width + x) * 4),
    ];
  }))!;
}

void main() {
  for (final steady in [true, false]) {
    testWidgets(
      'the drop ${steady ? 'leaves the add button alone' : 'bends the add button'}',
      (tester) async {
        final keep = ValueNotifier(steady);
        addTearDown(keep.dispose);
        await _pump(tester, steady: keep);
        // The square that fits into the round button.
        final plus = tester.getRect(find.byIcon(Icons.add_rounded)).deflate(9);
        final before = await _pixels(tester, plus);
        expect(before.toSet().length, greaterThan(2), reason: 'a real picture');

        // Held next to the button, the drop reaches over its half.
        final hold = await tester.startGesture(
          tester.getCenter(find.text('统计')),
        );
        await hold.moveTo(plus.center - const Offset(14, 0));
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(find.byType(FtGlass), findsNWidgets(2));
        final during = await _pixels(tester, plus);
        expect(during, steady ? equals(before) : isNot(equals(before)));
        await hold.cancel();
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('changing how the drop passes shows it once', (tester) async {
    final keep = ValueNotifier(true);
    addTearDown(keep.dispose);
    final shell = await _pump(tester, steady: keep);
    keep.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(FtGlass), findsNWidgets(2), reason: 'on its way');
    await tester.pumpAndSettle();
    expect(find.byType(FtGlass), findsOneWidget);
    expect(shell.selected, 0, reason: 'nothing is chosen by it');
  });

  testWidgets('switched off, navigation is paper and nothing is captured', (
    tester,
  ) async {
    final shell = await _pump(tester, glass: false);
    expect(find.byType(FtGlass), findsNothing);
    expect(find.byType(BackdropFilter), findsNothing);
    await tester.tap(find.text('统计'));
    await tester.pumpAndSettle();
    expect(shell.selected, 1);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.byType(FtGlass), findsNothing);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(shell.picked, 7);
  });

  testWidgets('the drop follows a tap, a drag and skips the add button', (
    tester,
  ) async {
    var added = 0;
    final shell = await _pump(tester, onAdd: () => added++);
    expect(find.textContaining('liquid'), findsOneWidget);
    expect(find.byType(FtGlass), findsOneWidget);

    await tester.tap(find.text('我的'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 60));
    expect(find.byType(FtGlass), findsNWidgets(2), reason: 'lens in flight');
    expect(shell.selected, 3);
    await tester.pumpAndSettle();
    expect(find.byType(FtGlass), findsOneWidget, reason: 'settled again');

    final hold = await tester.startGesture(tester.getCenter(find.text('我的')));
    await tester.pump(const Duration(milliseconds: 100));
    await hold.moveTo(tester.getCenter(find.byIcon(Icons.add_rounded)));
    await tester.pump(const Duration(milliseconds: 100));
    await hold.moveBy(const Offset(-12, 0));
    await hold.up();
    await tester.pumpAndSettle();
    expect(shell.selected, 1, reason: 'the nearest page, never the button');
    expect(added, 0);

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pumpAndSettle();
    expect(added, 1);
    expect(shell.selected, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('glass is drawn again only when what is behind it changes', (
    tester,
  ) async {
    final link = FtGlassLink();
    final below = ValueNotifier(0), away = ValueNotifier(0);
    final list = ScrollController();
    addTearDown(below.dispose);
    addTearDown(away.dispose);
    addTearDown(list.dispose);
    Widget count(ValueNotifier<int> value) => RepaintBoundary(
      child: ValueListenableBuilder(
        valueListenable: value,
        builder: (_, n, _) => SizedBox(height: 60, child: Text('$n')),
      ),
    );
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          builder: (_, child) => FtGlassHost(enabled: true, child: child!),
          home: Stack(
            children: [
              FtGlassSource(
                link: link,
                child: Material(
                  child: ListView(
                    controller: list,
                    children: [
                      count(away),
                      const SizedBox(height: 540),
                      count(below),
                      const SizedBox(height: 900),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: 20,
                top: 590,
                width: 200,
                height: 60,
                child: FtGlass(
                  style: FlowGlass.nav,
                  radius: 30,
                  sources: [link],
                ),
              ),
            ],
          ),
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    Future<int> drawnBy(VoidCallback change) async {
      final before = FtGlass.drawn;
      change();
      await tester.pump();
      return FtGlass.drawn - before;
    }

    expect(await drawnBy(() => away.value++), 0, reason: 'far above it');
    expect(await drawnBy(() => below.value++), 1, reason: 'right behind it');
    expect(await drawnBy(() => list.jumpTo(30)), 1, reason: 'scrolled');
    expect(
      await drawnBy(tester.binding.scheduleFrame),
      0,
      reason: 'nothing changed',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('a cancelled touch leaves the page as it was', (tester) async {
    final shell = await _pump(tester);
    final hold = await tester.startGesture(tester.getCenter(find.text('资产')));
    await tester.pump(const Duration(milliseconds: 100));
    await hold.cancel();
    await tester.pumpAndSettle();
    expect(shell.selected, 0);
  });

  testWidgets('reduced motion goes straight to the new page', (tester) async {
    final shell = await _pump(tester, still: true);
    await tester.tap(find.text('资产'));
    await tester.pump();
    expect(shell.selected, 2);
    expect(find.byType(FtGlass), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('screen readers can use and tell apart the floating tabs', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final shell = await _pump(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('统计')),
      matchesSemantics(
        label: '统计',
        isButton: true,
        hasSelectedState: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
      ),
    );
    tester.semantics.tap(find.semantics.byLabel('统计'));
    await tester.pumpAndSettle();
    expect(shell.selected, 1);
    handle.dispose();
  });

  testWidgets('menus and sheets work on glass and the bar steps aside', (
    tester,
  ) async {
    final shell = await _pump(tester);
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.byType(FtGlass), findsNWidgets(2));
    await tester.tap(find.text('不可用'));
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(shell.picked, 7);

    await tester.tap(find.text('弹层'));
    await tester.pumpAndSettle();
    expect(find.text('弹层内容'), findsOneWidget);
    expect(ftOpenSheets.value, 1);
    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(ftOpenSheets.value, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wide windows keep sheets on paper', (tester) async {
    await _pump(tester, width: 1200);
    await tester.tap(find.text('弹层'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(ftOpenSheets.value, 0);
    expect(
      find.descendant(of: find.byType(Dialog), matching: find.byType(FtGlass)),
      findsNothing,
    );
  });

  testWidgets('high contrast paints solid surfaces', (tester) async {
    await _pump(tester, contrast: true);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('the switch is on, kept apart and never blocks starting', () async {
    final database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    final repository = LocalRepository(database);
    final labs = LabsController(repository);
    await labs.initialize();
    expect(labs.glass, isTrue);
    expect(labs.steady, isTrue);
    await labs.setGlass(false);
    expect(await repository.readSetting('app.preferences.v1'), isNull);

    final again = LabsController(repository);
    await again.initialize();
    expect(again.glass, isFalse);
    expect(again.steady, isTrue);

    // Either switch keeps what the other one says.
    await again.setSteady(false);
    await again.setGlass(true);
    final both = LabsController(repository);
    await both.initialize();
    expect((both.glass, both.steady), (true, false));

    // Saved by a version that only knew the first one.
    await repository.writeSetting(LabsController.settingKey, '{"glass":true}');
    final older = LabsController(repository);
    await older.initialize();
    expect((older.glass, older.steady), (true, true));

    await repository.writeSetting(LabsController.settingKey, '{broken');
    final broken = LabsController(repository);
    await broken.initialize();
    expect(broken.glass, isFalse);
  });
}
