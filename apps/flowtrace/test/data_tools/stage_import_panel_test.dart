import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flowtrace/data/data_tools/stage_import_lease.dart';
import 'package:flowtrace/data/data_tools/data_tools_models.dart';
import 'package:flowtrace/features/data_tools/stage_import_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'stage_import_store_test.dart' show StageRig, stageBytes;
import '../ledger/query_fixtures.dart' show qid;

/// Words that belong to the implementation, not to the person importing.
const technicalWords = [
  '暂存',
  '解析',
  '资源',
  '授权',
  '释放',
  '原件',
  '错误码',
  '任务ID',
  '请求ID',
  'stage',
  '批次',
];

/// Every piece of text currently on screen (Text and Text.rich).
List<String> visibleTexts(WidgetTester tester) => [
  for (final widget in tester.widgetList<RichText>(find.byType(RichText)))
    widget.text.toPlainText(),
];

void expectPlainLanguage(WidgetTester tester) {
  final offending = [
    for (final text in visibleTexts(tester))
      if (technicalWords.any(text.contains)) text,
  ];
  expect(offending, isEmpty, reason: '主流程界面不应出现技术词');
}

/// Reading and busy states animate forever; step frames instead of settling.
Future<void> frames(WidgetTester tester, [int count = 20]) async {
  for (var frame = 0; frame < count; frame++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  late StageRig rig;
  late ChangeNotifier authority;
  var authorityKey = 'original';
  setUp(() async {
    rig = StageRig();
    await rig.init();
    authority = ChangeNotifier();
    authorityKey = 'original';
  });
  tearDown(() async {
    authority.dispose();
    await rig.close();
  });

  Future<GlobalKey<StageImportPanelState>> mount(
    WidgetTester tester, {
    Future<XFile?> Function()? chooseFile,
    StageImportLease? captured,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1100, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = GlobalKey<StageImportPanelState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StageImportPanel(
            key: key,
            store: rig.store,
            captureLease: () => captured ?? rig.lease,
            authority: authority,
            authorityKey: () => authorityKey,
            chooseFile: chooseFile,
            destinations: [
              StageImportDestination(
                id: qid(2),
                name: '合成目标账本',
                timezone: 'Asia/Shanghai',
                currency: 'CNY',
                currencyScale: 2,
              ),
            ],
          ),
        ),
      ),
    );
    await frames(tester);
    return key;
  }

  testWidgets('选择文件先完整落本机，再自动上传读取，不写账单', (tester) async {
    await mount(
      tester,
      // Native cross_file ignores `name`; supplying its synthetic path makes
      // this fixture represent a real picker result without touching a file.
      chooseFile: () async =>
          XFile.fromData(stageBytes(25), path: '合成导出.csv', name: '合成导出.csv'),
    );
    expect(find.text('把钱迹的账单搬进流迹'), findsOneWidget);
    expect(find.text('合成目标账本'), findsOneWidget);
    expectPlainLanguage(tester);
    await tester.tap(find.byKey(const Key('import-choose-file')));
    await frames(tester, 30);
    expect(find.text('正在读取…'), findsOneWidget);
    expectPlainLanguage(tester);
    final records = await rig.store.list(rig.fixture.space);
    expect(records, hasLength(1));
    expect(records.single.stored.fileName, '合成导出.csv');
    expect(records.single.stored.format, 'qianji_csv');
    expect((records.single.createBody['mapping'] as Map)['template_mapping'], {
      'scope_id': qid(2),
      'timezone': 'Asia/Shanghai',
      'currency': 'CNY',
      'currency_scale': 2,
    });
    await rig.store.verifySource(records.single);
    // Uploading starts on its own (the synthetic server only knows its fixed
    // stage id, so this randomly named one stops at the first status read).
    expect(
      rig.calls.any((call) => call.contains(records.single.stageId)),
      isTrue,
    );
    expect(rig.calls.any((call) => call.contains('/apply')), isFalse);
    expect(
      await rig.fixture.db.select(rig.fixture.db.pendingOperations).get(),
      isEmpty,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('回到页面自动继续上传，只显示真实读取进度，不出现导入成功', (tester) async {
    await rig.stage(stageBytes(25));
    await mount(tester);
    await frames(tester, 30);
    expect(find.text('正在读取…'), findsOneWidget);
    expect(find.textContaining('已导入'), findsNothing);
    expect(find.text('导入完成'), findsNothing);
    expect(rig.calls.any((call) => call.endsWith('/seal')), isTrue);
    expect(
      await rig.fixture.db.select(rig.fixture.db.localEntities).get(),
      isEmpty,
    );
    expect(rig.calls.any((call) => call.contains('/sync/')), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('读取中自适应轮询：先快后停，页面不可见时不再请求', (tester) async {
    await rig.stage(stageBytes(25));
    final key = await mount(tester);
    await frames(tester, 10);
    final before = rig.calls.where((c) => c.startsWith('GET')).length;
    // Half a second later the next status read happens (fast phase).
    await tester.pump(const Duration(milliseconds: 600));
    await frames(tester, 2);
    final after = rig.calls.where((c) => c.startsWith('GET')).length;
    expect(after, greaterThan(before));
    key.currentState!.flow.setVisible(false);
    final hidden = rig.calls.length;
    await tester.pump(const Duration(seconds: 3));
    expect(rig.calls.length, hidden);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('未协商stage能力：明确说明，不发出任何请求', (tester) async {
    await rig.stage(stageBytes(25));
    final original = rig.lease;
    var unsupported = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StageImportPanel(
            store: rig.store,
            captureLease: () => StageImportLease(
              data: original.data,
              sessionId: original.sessionId,
              upload: original.upload,
            ),
            authority: authority,
            authorityKey: () => authorityKey,
            onUnsupported: () => unsupported++,
          ),
        ),
      ),
    );
    await frames(tester);
    expect(find.text('这台服务器还不支持从钱迹导入'), findsOneWidget);
    expect(find.byKey(const Key('import-choose-file')), findsNothing);
    expect(unsupported, 1);
    expect(rig.calls, isEmpty);
  });

  testWidgets('重复选择同一文件和账本复用进度，不新增导入尝试', (tester) async {
    final key = await mount(tester);
    for (var attempt = 0; attempt < 2; attempt++) {
      final saved = key.currentState!.stageSource(
        bytes: stageBytes(25),
        fileName: '合成原件.csv',
        format: ImportFileKind.qianjiCsv,
        destinationId: qid(2),
      );
      await frames(tester);
      expect(await saved, isTrue);
    }
    expect(await rig.store.list(rig.fixture.space), hasLength(1));
    expect(rig.calls, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('选择期间拒更新，取消后可更新；切身份清视图保原文件', (tester) async {
    await rig.stage(stageBytes(25));
    final chooser = Completer<XFile?>();
    final key = await mount(tester, chooseFile: () => chooser.future);
    await tester.tap(find.byKey(const Key('import-menu')));
    await frames(tester, 6);
    await tester.tap(find.text('换一个文件'));
    await frames(tester, 6);
    await tester.tap(find.byKey(const Key('import-choose-file')));
    await tester.pump();
    expect(await key.currentState!.prepareForUpdate(), isFalse);
    chooser.complete(null);
    await frames(tester);
    expect(await key.currentState!.prepareForUpdate(), isTrue);
    authorityKey = 'new-account';
    authority.notifyListeners();
    await frames(tester);
    expect(find.text('合成钱迹.csv'), findsNothing);
    expect(find.textContaining('账号有变化'), findsOneWidget);
    expect(await rig.store.list(rig.fixture.space), hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });
}
