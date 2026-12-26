import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flowtrace/core/network/api_failure.dart';
import 'package:flowtrace/data/data_tools/data_tools_models.dart';
import 'package:flowtrace/data/data_tools/data_tools_repository.dart';
import 'package:flowtrace/data/data_tools/stage_import_draft.dart';
import 'package:flowtrace/data/data_tools/stage_import_lease.dart';
import 'package:flowtrace/data/data_tools/stage_import_mapping.dart';
import 'package:flowtrace/data/data_tools/stage_import_models.dart';
import 'package:flowtrace/data/data_tools/stage_import_requirements.dart';
import 'package:flowtrace/features/data_tools/stage_import_panel.dart';
import 'package:flowtrace/ui/ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../attachments/attachment_repository_test.dart' show picture;
import '../ledger/query_fixtures.dart' show qid;
import 'stage_import_commands_test.dart' show MutationRig;
import 'stage_import_panel_test.dart' show expectPlainLanguage, frames;
import 'stage_import_requirements_test.dart'
    show requirementsHash, requirementPage;
import 'stage_import_store_test.dart' show StageRig, stageBytes;

StageImportLease delegateLease(
  StageImportLease base,
  Future<Map<String, Object?>> Function(
    String,
    String,
    Future<Map<String, Object?>> Function(),
  )
  handler, {
  Set<String> capabilities = const {},
}) => StageImportLease(
  capabilities: capabilities,
  supportsStages: base.supportsStages,
  sessionId: base.sessionId,
  upload: base.upload,
  data: DataToolsLease(
    space: base.data.space,
    clientId: base.data.clientId,
    epoch: base.data.epoch,
    supportsGroupPull: true,
    isCurrent: base.data.isCurrent,
    download: base.data.download,
    request: (method, path, {body, bodyJson, bodyBytes, contentType}) =>
        handler(
          method,
          path,
          () => base.data.request(
            method,
            path,
            body: body,
            bodyJson: bodyJson,
            bodyBytes: bodyBytes,
            contentType: contentType,
          ),
        ),
  ),
);

Map<String, Object?> jobMetadata(String action, String status, int id) => {
  'action': action,
  'job_id': qid(id),
  'stage_version': 1,
  'status': status,
  'attempt': 1,
  'error_code': status == 'failed' ? 'import_stage_changed' : null,
  'available_at': '2026-10-23T00:00:00Z',
  'lease_until': null,
};

Map<String, Object?> categoryItem(int position, String key) => {
  'position': position,
  'kind': 'category',
  'source_kind': 'name',
  'source_key': key,
  'resource_type': null,
  'first_line': position + 1,
  'attachment_source': null,
};

String? _count(WidgetTester tester) =>
    tester.widget<Text>(find.byKey(const Key('import-count'))).data;

void main() {
  late ChangeNotifier authority;
  setUp(() {
    authority = ChangeNotifier();
  });
  tearDown(() {
    authority.dispose();
  });

  Future<GlobalKey<StageImportPanelState>> mount(
    WidgetTester tester,
    StageRig source,
    StageImportLease lease, {
    Future<void> Function(StageImportLease)? refresh,
    Future<String> Function(StageImportLease, Uint8List, String)? upload,
    Future<XFile?> Function()? chooseImage,
    List<StageImportResourceOption> resources = const [],
    StageImportCreateResources? createResources,
    bool hideAmounts = false,
    ValueChanged<Set<String>>? onViewBills,
  }) async {
    await tester.binding.setSurfaceSize(const Size(1100, 1500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final key = GlobalKey<StageImportPanelState>();
    await tester.pumpWidget(
      MaterialApp(
        home: StageImportPanel(
          key: key,
          hideAmounts: hideAmounts,
          onViewBills: onViewBills,
          store: source.store,
          captureLease: () => lease,
          authority: authority,
          authorityKey: () => 'same-person',
          refreshProjection: refresh,
          uploadImage: upload,
          chooseImage: chooseImage,
          resources: resources,
          createResources: createResources,
          destinations: [
            StageImportDestination(
              id: qid(2),
              name: '合成目标账本',
              timezone: 'UTC',
              currency: 'CNY',
              currencyScale: 2,
            ),
          ],
        ),
      ),
    );
    await frames(tester, 30);
    return key;
  }

  Future<void> tapKey(WidgetTester tester, Key key, [int count = 30]) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await frames(tester, count);
  }

  FtButton button(WidgetTester tester, String key) =>
      tester.widget<FtButton>(find.byKey(Key(key)));

  for (final serverTotals in [false, true]) {
    testWidgets('整批汇总 $serverTotals 隐藏完整预览、月小计及完成金额，仅跳到服务端分配的新增账单', (
      tester,
    ) async {
      final rig = MutationRig();
      await rig.init();
      addTearDown(rig.close);
      final semantics = tester.ensureSemantics();
      Set<String>? seen;
      final jobs = <String, Map<String, Object?>>{};
      final lease = delegateLease(rig.lease, (method, path, next) async {
        final endpoint = Uri.parse(path).pathSegments.last;
        if (endpoint == 'jobs') {
          return {
            'stage_id': rig.source.stageId,
            'stage_version': 1,
            'jobs': jobs.values.toList(),
          };
        }
        if (endpoint == 'summary') {
          expect(serverTotals, isTrue);
          return {
            'stage_id': rig.source.stageId,
            'stage_version': 1,
            'preview_hash': rig.previewHash,
            'row_count': 2,
            'by_status': {'new': 1, 'duplicate': 1, 'invalid': 0},
            'by_bill_type': {
              'expense': 1,
              'income': 0,
              'refund': 0,
              'reimbursement': 0,
              'transfer': 0,
            },
            'date_range': {'first': '2026-12-01', 'last': '2026-12-01'},
            'linked_refunds': 0,
            'categories_to_create': <String>[],
            'totals': [
              {
                'currency': 'CNY',
                'currency_scale': 2,
                'expense_minor': '98765',
                'income_minor': '0',
                'refund_minor': '0',
                'reimbursement_minor': '0',
              },
            ],
          };
        }
        if (endpoint == 'rows') {
          return {
            'stage_id': rig.source.stageId,
            'stage_version': 1,
            'has_more': false,
            'next_cursor': null,
            'rows': [
              for (var i = 1; i <= 2; i++)
                {
                  'position': i,
                  'source_line': i + 1,
                  'source_id': qid(120 + i),
                  'target_entity_id': qid(130 + i),
                  'status': i == 1 ? 'new' : 'duplicate',
                  'warning': null,
                  'errors': [],
                  'row': {
                    'entity_type': 'bill',
                    'scope_id': qid(2),
                    'source_id': qid(120 + i),
                    'payload': {
                      'money': {
                        'currency': 'CNY',
                        'currency_scale': 2,
                        'amount_minor': '98765',
                      },
                      'business_date': '2026-12-01',
                      'bill_type': 'expense',
                      'note': '合成餐饮',
                    },
                  },
                },
            ],
          };
        }
        final result = await next();
        if (endpoint == rig.source.stageId) return {...result, 'row_count': 2};
        if (method == 'POST' && {'preview', 'apply'}.contains(endpoint)) {
          jobs[endpoint] = jobMetadata(
            endpoint,
            'succeeded',
            endpoint == 'preview' ? 76 : 77,
          );
        }
        return result;
      }, capabilities: {if (serverTotals) 'import-stage-summary-v1'});
      await mount(
        tester,
        rig.source,
        lease,
        refresh: (_) async {},
        hideAmounts: true,
        onViewBills: (ids) => seen = ids,
      );
      void private() {
        expect(find.textContaining('987.65', findRichText: true), findsNothing);
        expect(
          tester.getSemantics(find.byType(Scaffold)).toStringDeep(),
          isNot(contains('987.65')),
        );
        expect(find.textContaining('••••', findRichText: true), findsWidgets);
      }

      expect(find.text('导入 1 笔'), findsOneWidget);
      private();
      await tapKey(tester, const Key('import-apply'));
      expect(find.text('搬过来了'), findsOneWidget);
      expect(_count(tester), '1');
      private();
      await tapKey(tester, const Key('import-view-bills'));
      semantics.dispose();
      expect(seen, {qid(131)});
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('预览请求已到达但回执超时，会自动读取结果且不重复提交', (tester) async {
    final rig = MutationRig();
    await rig.init();
    addTearDown(rig.close);
    final lease = delegateLease(rig.lease, (method, path, next) async {
      final endpoint = Uri.parse(path).pathSegments.last;
      if (endpoint == 'jobs') {
        return {
          'stage_id': rig.source.stageId,
          'stage_version': 1,
          'jobs': [jobMetadata('preview', 'succeeded', 76)],
        };
      }
      final result = await next();
      if (endpoint == 'preview') {
        throw const ApiFailure('timeout', 'lost', offline: true);
      }
      return result;
    });
    await mount(tester, rig.source, lease);
    await frames(tester, 40);
    expect(rig.bodies['preview'], hasLength(1));
    expect(rig.bodies['apply'], isNull);
    expect(find.byKey(const Key('import-message')), findsNothing);
    expect(find.byKey(const Key('import-apply')), findsOneWidget);
  });

  for (final queuedAtOpen in [false, true]) {
    final startingPoint = queuedAtOpen ? '重开时已有预览任务' : '预览任务刚结束';
    testWidgets('$startingPoint，核对页列出来源冲突', (tester) async {
      final rig = MutationRig();
      await rig.init();
      addTearDown(rig.close);
      const rowCount = 121;
      var requested = queuedAtOpen;
      var completed = false;
      var jobReads = 0;
      var failLastPage = queuedAtOpen;
      final rowReads = <String?>[];
      final lease = delegateLease(rig.lease, (method, path, next) async {
        final uri = Uri.parse(path);
        final endpoint = uri.pathSegments.last;
        if (endpoint == 'jobs') {
          // The job may finish between the status read and the job read.
          completed = ++jobReads >= (queuedAtOpen ? 2 : 1);
          return {
            'stage_id': rig.source.stageId,
            'stage_version': 1,
            'jobs': [
              jobMetadata('preview', completed ? 'succeeded' : 'running', 76),
            ],
          };
        }
        if (endpoint == 'rows') {
          final cursor = uri.queryParameters['cursor'];
          rowReads.add(cursor);
          if (cursor != null && failLastPage) {
            failLastPage = false;
            throw const ApiFailure('timeout', 'lost', offline: true);
          }
          final first = cursor == null ? 1 : 101;
          final last = cursor == null ? 100 : rowCount;
          return {
            'stage_id': rig.source.stageId,
            'stage_version': 1,
            'rows': [
              for (var position = first; position <= last; position++)
                {
                  'position': position,
                  'source_line': position + 1,
                  'source_id': null,
                  'row': null,
                  'target_entity_id': null,
                  'status': switch (position) {
                    118 => 'source_conflict',
                    120 => 'source_modified',
                    121 => 'previously_undone',
                    _ => 'duplicate',
                  },
                  'warning': null,
                  'errors': [],
                },
            ],
            'has_more': cursor == null,
            'next_cursor': cursor == null ? 'after-100' : null,
          };
        }
        final result = await next();
        if (endpoint == 'preview') {
          requested = true;
          rig.source.status = 'parsed';
        }
        if (endpoint == rig.source.stageId) {
          return {
            ...result,
            'row_count': rowCount,
            'preview_job_id': requested ? qid(76) : null,
            'preview_hash': completed ? rig.previewHash : null,
          };
        }
        return result;
      });

      await mount(tester, rig.source, lease);
      await frames(tester, 30);
      expect(find.text('这批账单暂时无法导入'), findsOneWidget);
      expect(find.text('正在核对'), findsNothing);
      expect(find.byKey(const Key('import-apply')), findsNothing);
      expect(rig.bodies['apply'], isNull);
      if (queuedAtOpen) {
        expect(rig.bodies['preview'], isNull);
        await tester.tap(find.text('重试读取原因'));
        await frames(tester);
      } else {
        expect(rig.bodies['preview'], hasLength(1));
      }
      for (final line in [119, 121, 122]) {
        expect(find.text('第 $line 行'), findsOneWidget);
      }
      expect(find.text('第 2 行'), findsNothing);
      expect(find.textContaining('对应设置与上次不同'), findsOneWidget);
      expect(find.textContaining('被修改或删除'), findsOneWidget);
      expect(find.textContaining('上次导入已撤销'), findsOneWidget);
      expectPlainLanguage(tester);
      expect(rowReads, [null, 'after-100', if (queuedAtOpen) 'after-100']);
      final requests = rig.source.calls.length;

      await frames(tester, 40);
      expect(rig.source.calls, hasLength(requests));
      await tester.pumpWidget(const SizedBox());
      await mount(tester, rig.source, lease);
      expect(find.text('第 122 行'), findsOneWidget);
      expect(rig.bodies['preview']?.length ?? 0, queuedAtOpen ? 0 : 1);
      expect(rig.bodies['apply'], isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('旧撤销拒绝预览沿用分类并用新版本重新核对', (tester) async {
    final rig = MutationRig();
    await rig.init();
    addTearDown(rig.close);
    var previewRequests = 0;
    final jobs = <String, Map<String, Object?>>{};
    final lease = delegateLease(rig.lease, (method, path, next) async {
      final endpoint = Uri.parse(path).pathSegments.last;
      final version = rig.source.version;
      if (endpoint == 'jobs') {
        return {
          'stage_id': rig.source.stageId,
          'stage_version': version,
          'jobs': jobs.values.toList(),
        };
      }
      if (endpoint == 'rows') {
        final status = previewRequests == 0 ? 'previously_undone' : 'new';
        return {
          'stage_id': rig.source.stageId,
          'stage_version': version,
          'has_more': false,
          'next_cursor': null,
          'rows': [
            {
              'position': 1,
              'source_line': 26,
              'source_id': qid(120),
              'target_entity_id': qid(previewRequests == 0 ? 130 : 131),
              'status': status,
              'warning': null,
              'errors': [],
              'row': status == 'new'
                  ? {
                      'entity_type': 'bill',
                      'scope_id': qid(2),
                      'source_id': qid(120),
                      'payload': {
                        'money': {
                          'currency': 'CNY',
                          'currency_scale': 2,
                          'amount_minor': '1234',
                        },
                        'business_date': '2026-12-01',
                        'bill_type': 'expense',
                        'note': '撤销后重新导入',
                      },
                    }
                  : null,
            },
          ],
        };
      }
      final result = await next();
      if (method == 'POST' && endpoint == 'preview') {
        expect(version, 2);
        previewRequests++;
        jobs['preview'] = jobMetadata('preview', 'succeeded', 76);
        rig.source.status = 'ready';
      }
      if (endpoint == rig.source.stageId) {
        return {
          ...result,
          'status': previewRequests == 0 ? 'parsed' : 'ready',
          'row_count': 1,
          'preview_hash': version == 1 || previewRequests > 0
              ? rig.previewHash
              : null,
          'requirements_version': version,
          'requirements_hash': rig.emptyHash,
          'requirements_count': 0,
        };
      }
      return result;
    });

    await mount(tester, rig.source, lease);
    await frames(tester, 60);
    expect(rig.bodies['mapping'], hasLength(1));
    expect(
      stageMappingHash(
        dataToolsObject(jsonDecode(rig.bodies['mapping']!.single)['mapping']),
      ),
      rig.mappingHash,
    );
    expect(rig.bodies['preview'], hasLength(1));
    expect(find.textContaining('上次导入已撤销'), findsNothing);
    expect(find.text('要导入'), findsOneWidget);
    expect(find.byKey(const Key('import-apply')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('导入一次点击，撤销先确认，作业先完成时继续读取状态', (tester) async {
    final rig = MutationRig();
    await rig.init();
    addTearDown(rig.close);
    var projections = 0;
    String? previousStatus;
    final jobs = <String, Map<String, Object?>>{};
    final lease = delegateLease(rig.lease, (method, path, next) async {
      final endpoint = Uri.parse(path).pathSegments.last;
      if (method == 'GET' && endpoint == 'jobs') {
        return {
          'stage_id': rig.source.stageId,
          'stage_version': 1,
          'jobs': jobs.values.toList(),
        };
      }
      if (endpoint == 'rows') {
        return {
          'stage_id': rig.source.stageId,
          'stage_version': 1,
          'has_more': false,
          'next_cursor': null,
          'rows': [
            {
              'position': 1,
              'source_line': 2,
              'source_id': qid(120),
              'target_entity_id': qid(130),
              'status': 'new',
              'warning': null,
              'errors': [],
              'row': {
                'entity_type': 'bill',
                'scope_id': qid(2),
                'source_id': qid(120),
                'payload': {
                  'money': {
                    'currency': 'CNY',
                    'currency_scale': 2,
                    'amount_minor': '1234',
                  },
                  'business_date': '2026-12-01',
                  'bill_type': 'expense',
                  'note': '合成早餐',
                },
              },
            },
          ],
        };
      }
      final result = await next();
      if (endpoint == rig.source.stageId) {
        final status = previousStatus ?? result['status'];
        previousStatus = null;
        return {...result, 'row_count': 1, 'status': status};
      }
      if (method == 'POST' && {'preview', 'apply', 'undo'}.contains(endpoint)) {
        previousStatus = switch (endpoint) {
          'apply' => 'ready',
          'undo' => 'applied',
          _ => null,
        };
        jobs[endpoint] = jobMetadata(
          endpoint,
          'succeeded',
          endpoint == 'preview'
              ? 76
              : endpoint == 'apply'
              ? 77
              : 78,
        );
      }
      return result;
    });
    await mount(
      tester,
      rig.source,
      lease,
      refresh: (_) async {
        projections++;
      },
    );
    // D3: nothing to map, so the preview is requested without any tap.
    expect(rig.bodies['preview'], hasLength(1));
    expect(rig.bodies['apply'], isNull);
    expect(find.text('要导入'), findsOneWidget);
    expect(find.text('导入后随时可以撤销'), findsOneWidget);
    expect(button(tester, 'import-apply').onPressed, isNotNull);
    expectPlainLanguage(tester);

    // D2: one tap imports; there is no second dialog.
    await tester.tap(find.byKey(const Key('import-apply')));
    await tester.pump();
    expect(find.byType(AlertDialog), findsNothing);
    await frames(tester, 30);
    expect(rig.bodies['apply'], hasLength(1));
    expect(projections, 1);
    expect(find.text('搬过来了'), findsOneWidget);
    expect(_count(tester), '1');
    expectPlainLanguage(tester);

    // Undo deletes data, so it still asks first.
    await tester.tap(find.byKey(const Key('import-undo')));
    await frames(tester, 10);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('撤销这次导入？'), findsOneWidget);
    expect(rig.bodies['undo'], isNull);
    await tester.tap(find.byKey(const Key('ft-confirm')));
    await frames(tester, 30);
    expect(rig.bodies['undo'], hasLength(1));
    // The refresh sees applied, then sees undone and refreshes that projection.
    expect(projections, 3);
    expect(find.text('已移除这批新增账单'), findsOneWidget);
    expectPlainLanguage(tester);
    expect(
      await rig.source.fixture.db
          .select(rig.source.fixture.db.pendingOperations)
          .get(),
      isEmpty,
    );
    expect(
      await rig.source.fixture.db
          .select(rig.source.fixture.db.localEntities)
          .get(),
      isEmpty,
    );
    final saved = (await rig.source.store.read(
      rig.source.fixture.space,
      rig.source.stageId,
    ))!;
    await rig.source.store.verifySource(saved);
    expect(
      rig.source.calls.any((call) => call.contains('/sync/push')),
      isFalse,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('撤销确认框选“取消”不会撤销', (tester) async {
    final rig = MutationRig();
    await rig.init();
    addTearDown(rig.close);
    rig.source.status = 'applied';
    await rig.commands.refresh(rig.lease, rig.source.stageId);
    final lease = delegateLease(rig.lease, (method, path, next) async {
      if (Uri.parse(path).pathSegments.last == 'jobs') {
        return {
          'stage_id': rig.source.stageId,
          'stage_version': 1,
          'jobs': [jobMetadata('apply', 'succeeded', 77)],
        };
      }
      return next();
    });
    await mount(tester, rig.source, lease, refresh: (_) async {});
    await tapKey(tester, Key('import-record-${rig.source.stageId}'));
    expect(find.byKey(const Key('import-undo')), findsOneWidget);
    await tester.tap(find.byKey(const Key('import-undo')));
    await frames(tester, 10);
    await tester.tap(find.text('取消'));
    await frames(tester, 10);
    expect(rig.bodies['undo'], isNull);
    expect(find.byKey(const Key('import-undo')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('stage仍ready而真实apply失败，不报告成功或自动再次入队', (tester) async {
    final rig = MutationRig();
    await rig.init();
    addTearDown(rig.close);
    rig.source.status = 'ready';
    var projections = 0;
    final lease = delegateLease(rig.lease, (method, path, next) async {
      if (Uri.parse(path).pathSegments.last == 'jobs') {
        return {
          'stage_id': rig.source.stageId,
          'stage_version': 1,
          'jobs': [jobMetadata('apply', 'failed', 77)],
        };
      }
      return next();
    });
    await mount(
      tester,
      rig.source,
      lease,
      refresh: (_) async {
        projections++;
      },
    );
    expect(find.textContaining('这次导入没有完成，账本没有变化'), findsOneWidget);
    expect(button(tester, 'import-apply').onPressed, isNull);
    expect(rig.bodies['apply'], isNull);
    expect(projections, 0);
    expect(find.text('搬过来了'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  Future<void> prime(
    StageRig source,
    List<Map<String, Object?>> items, {
    bool qianji = false,
    bool paths = false,
  }) async {
    await source.init();
    await source.store.stage(
      source.lease,
      bytes: stageBytes(30),
      format: qianji ? ImportFileKind.qianjiCsv : ImportFileKind.flowtraceJson,
      mapping: qianji
          ? {
              'template_mapping': {
                'scope_id': qid(2),
                'timezone': 'UTC',
                if (paths) 'category_paths': true,
              },
            }
          : const {},
      fileName: '合成钱迹.csv',
      stageId: source.stageId,
    );
    final record = await source.coordinator.uploadAndSeal(
      source.lease,
      source.stageId,
    );
    source.status = 'parsed';
    await source.store.acceptStatus(
      source.lease,
      record,
      StageImportStatus.parse({
        ...source.statusBody(),
        'requirements_version': 1,
        'requirements_hash': requirementsHash(items),
        'requirements_count': items.length,
      }),
    );
  }

  StageImportLease requirementsLease(
    StageRig source,
    Future<Map<String, Object?>> Function(
      String,
      String,
      Future<Map<String, Object?>> Function(),
    )
    handler,
  ) => delegateLease(source.lease, (method, path, next) async {
    final endpoint = Uri.parse(path).pathSegments.last;
    if (method == 'GET' && endpoint == source.stageId) {
      return (await source.store.read(
        source.fixture.space,
        source.stageId,
      ))!.remote!.body;
    }
    if (method == 'GET' && endpoint == 'jobs') {
      return {
        'stage_id': source.stageId,
        'stage_version': source.version,
        'jobs': <Object?>[],
      };
    }
    return handler(method, path, next);
  });

  testWidgets('重新登录后：一句说明加一个按钮接着处理，之后仍需确认才撤销', (tester) async {
    final rig = MutationRig();
    await rig.init();
    addTearDown(rig.close);
    rig.source.status = 'applied';
    rig.released = true;
    await rig.commands.refresh(rig.lease, rig.source.stageId);
    final released = await rig.source.store.releaseLocalSource(
      rig.lease,
      rig.source.stageId,
    );
    final originalInput = released.stored.createBodyJson;
    final oldBinding = released.binding;
    rig.source.sessionId = qid(93);
    final lease = delegateLease(rig.lease, (method, path, next) async {
      if (Uri.parse(path).pathSegments.last == 'jobs') {
        return {
          'stage_id': rig.source.stageId,
          'stage_version': rig.source.version,
          'jobs': [],
        };
      }
      return next();
    });
    var projections = 0;
    await mount(
      tester,
      rig.source,
      lease,
      refresh: (_) async {
        projections++;
      },
    );
    await tapKey(tester, Key('import-record-${rig.source.stageId}'));
    expect(find.text('继续这次导入'), findsOneWidget);
    expectPlainLanguage(tester);
    expect(rig.bodies['reauthorize'], isNull);
    expect(
      (await rig.source.store.read(
        rig.source.fixture.space,
        rig.source.stageId,
      ))!.binding,
      oldBinding,
    );
    await tapKey(tester, const Key('import-reconnect'));
    expect(rig.bodies['reauthorize'], hasLength(1));
    final rebound = (await rig.source.store.read(
      rig.source.fixture.space,
      rig.source.stageId,
    ))!;
    expect(rebound.localReleased, isTrue);
    expect(rebound.version, 2);
    expect(rebound.binding['session_id'], qid(93));
    expect(rebound.stored.createBodyJson, originalInput);
    expect(
      await rig.source.fixture.db
          .select(rig.source.fixture.db.stageImportChunks)
          .get(),
      isEmpty,
    );
    expect(rig.bodies['apply'], isNull);
    expect(projections, 1);
    expect(find.byKey(const Key('import-undo')), findsOneWidget);
    await tester.tap(find.byKey(const Key('import-undo')));
    await frames(tester, 10);
    expect(rig.bodies['undo'], isNull);
    await tester.tap(find.byKey(const Key('ft-confirm')));
    await frames(tester, 30);
    expect(rig.bodies['undo'], hasLength(1));
    expect(find.text('已移除这批新增账单'), findsOneWidget);
    expect(projections, 2);
    expect(rig.source.createBodies, hasLength(1));
    expect(rig.source.uploaded, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('同名分类按收支匹配，重名候选留给用户选择', (tester) async {
    final source = StageRig();
    addTearDown(source.close);
    final items = [categoryItem(1, '支出 · 饮食'), categoryItem(2, '支出 · 其他')];
    await prime(source, items, qianji: true);
    final lease = requirementsLease(
      source,
      (_, path, next) async => path.contains('/requirements')
          ? requirementPage(source, items, items)
          : next(),
    );
    await mount(
      tester,
      source,
      lease,
      resources: [
        for (final entry in [
          (501, '饮食', 'expense'),
          (502, '饮食', 'income'),
          (503, '其他', 'expense'),
          (504, '其他', 'expense'),
        ])
          StageImportResourceOption(
            id: qid(entry.$1),
            name: entry.$2,
            kind: 'category',
            scopeId: qid(2),
            categoryKind: entry.$3,
          ),
      ],
    );
    final draft = (await source.store.read(
      source.fixture.space,
      source.stageId,
    ))!.mappingDraft!;
    expect(draft.choice(StageImportRequirement.parse(items[0])), qid(501));
    expect(draft.choice(StageImportRequirement.parse(items[1])), isNull);
    expect(find.text('要你选'), findsOneWidget);
    expect(find.text('其他 1 个都对好了'), findsOneWidget);
    expect(find.textContaining('同名'), findsOneWidget);
    // The button asks for the open one instead of going on.
    expect(find.byKey(const Key('import-confirm-mapping')), findsNothing);
    expect(find.byKey(const Key('import-ask')), findsOneWidget);
    expect(source.calls.any((call) => call.contains('/apply')), isFalse);

    // ⋯ holds only the three plain actions on this step.
    await tester.tap(find.byKey(const Key('import-menu')));
    await frames(tester, 10);
    final menu = tester
        .widgetList<PopupMenuItem<String>>(find.byType(PopupMenuItem<String>))
        .map((item) => (item.child as Text).data)
        .toList();
    expect(menu, ['换一个文件', '复制诊断信息', '放弃这次导入']);
    await tester.tapAt(Offset.zero);
    await frames(tester, 10);
    await tester.pumpWidget(const SizedBox());
  });

  for (final atomic in [false, true]) {
    testWidgets('缺失分类使用发布事务 $atomic，确认分类后自动预览', (tester) async {
      final source = StageRig();
      addTearDown(source.close);
      final label = atomic ? '支出 · 餐食 / 宵夜' : '支出 · 宵夜';
      final items = [categoryItem(1, '支出 · 饮食'), categoryItem(2, label)];
      await prime(source, items, qianji: true, paths: atomic);
      final hash = requirementsHash(items);
      var remote = <String, Object?>{
        ...(await source.store.read(
          source.fixture.space,
          source.stageId,
        ))!.remote!.body,
        'row_count': 0,
      };
      final mappings = <Map<String, Object?>>[];
      var previews = 0;
      final lease = delegateLease(source.lease, (method, path, next) async {
        final endpoint = Uri.parse(path).pathSegments.last;
        final version = remote['stage_version'] as int;
        if (method == 'GET' && endpoint == source.stageId) return remote;
        if (method == 'GET' && endpoint == 'jobs') {
          return {
            'stage_id': source.stageId,
            'stage_version': version,
            'jobs': <Object?>[],
          };
        }
        if (method == 'GET' && endpoint == 'requirements') {
          return {
            'stage_id': source.stageId,
            'stage_version': version,
            'requirements_hash': hash,
            'items': atomic
                ? [
                    items.first,
                    {
                      ...items.last,
                      'parent_name': '餐食',
                      'row_count': 1,
                      'totals': <Object?>[],
                    },
                  ]
                : items,
            'has_more': false,
            'next_cursor': null,
          };
        }
        if (method == 'POST' && endpoint == 'preview') {
          previews++;
          remote = {
            ...remote,
            'status': 'ready',
            'preview_hash': List.filled(64, 'b').join(),
            'preview_job_id': qid(76),
          };
          return {
            'stage_id': source.stageId,
            'stage_version': version,
            'job_id': qid(76),
            'status': 'parsed',
          };
        }
        throw StateError('unexpected $method $path');
      });
      // The mapping PUT needs its body, which the delegate does not receive.
      final created = <StageImportNewResource>[];
      final accepted = Completer<void>();
      late StageImportLease capturing;
      capturing = StageImportLease(
        supportsStages: true,
        capabilities: {
          if (atomic) ...{
            'import-create-categories-v1',
            'import-requirement-stats-v1',
            'qianji-category-path-v1',
          },
        },
        sessionId: lease.sessionId,
        upload: lease.upload,
        data: DataToolsLease(
          space: lease.data.space,
          clientId: lease.data.clientId,
          epoch: lease.data.epoch,
          supportsGroupPull: true,
          isCurrent: lease.data.isCurrent,
          download: lease.data.download,
          request: (method, path, {body, bodyJson, bodyBytes, contentType}) {
            if (method == 'PUT' && path.endsWith('/mapping')) {
              final incoming = dataToolsObject(jsonDecode(bodyJson!));
              final mapping = dataToolsObject(incoming['mapping']);
              mappings.add(mapping);
              remote = {
                ...remote,
                'stage_version': (remote['stage_version'] as int) + 1,
                'mapping_hash': stageMappingHash(mapping),
                'requirements_version': (remote['stage_version'] as int) + 1,
              };
              return Future.value(remote);
            }
            return lease.data.request(
              method,
              path,
              body: body,
              bodyJson: bodyJson,
              bodyBytes: bodyBytes,
              contentType: contentType,
            );
          },
        ),
      );
      await mount(
        tester,
        source,
        capturing,
        resources: [
          StageImportResourceOption(
            id: qid(501),
            name: '饮食',
            kind: 'category',
            scopeId: qid(2),
            categoryKind: 'expense',
          ),
        ],
        createResources: (lease, items) async {
          created.addAll(items);
          await accepted.future;
        },
      );
      final night = StageImportRequirement.parse(items[1]);
      final draft = (await source.store.read(
        source.fixture.space,
        source.stageId,
      ))!.mappingDraft!;
      final newId = draft.choice(night)!;
      expect(newId, isNot(qid(501)));
      expect(find.text('分类对好了'), findsOneWidget);
      expect(find.textContaining('会新建，'), findsWidgets);
      expect(find.text('到这一步都不会改动你的账本'), findsOneWidget);
      expectPlainLanguage(tester);

      await tester.tap(find.byKey(const Key('import-confirm-mapping')));
      await frames(tester, 20);
      if (!atomic) {
        expect(created, hasLength(1));
        expect(created.single.id, newId);
        expect(created.single.type, 'category');
        expect(created.single.name, '宵夜');
        expect(created.single.categoryKind, 'expense');
        expect(created.single.scopeId, qid(2));
        // D1: the mapping waits until the server accepted the new category.
        expect(mappings, isEmpty);
        expect(previews, 0);
        expect(find.text('正在新建分类…'), findsOneWidget);

        accepted.complete();
      } else {
        expect(created, isEmpty);
      }
      await frames(tester, 40);
      expect(mappings, hasLength(1));
      final names = dataToolsObject(
        dataToolsObject(mappings.single['template_mapping'])['category_names'],
      );
      expect(names['支出 · 饮食'], qid(501));
      expect(names[label], newId);
      if (atomic) {
        final plan = mappings.single['create_categories'] as List;
        expect(plan, hasLength(2));
        expect(plan.first['client_id'], names['支出 · 餐食']);
        expect(plan.last['name'], '宵夜');
        expect(plan.last['parent_source_key'], '支出 · 餐食');
        expect(plan.last['client_id'], newId);
      } else {
        expect(mappings.single.containsKey('create_categories'), isFalse);
      }
      // D3: the preview follows without another tap.
      expect(previews, 1);
      expect(find.byKey(const Key('import-apply')), findsOneWidget);
      if (!atomic) expect(find.textContaining('新建分类「宵夜」'), findsOneWidget);
      expect(source.calls.any((call) => call.contains('/apply')), isFalse);
      expectPlainLanguage(tester);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets('新建分类没被服务器确认：说清楚并保留选择，不保存对应', (tester) async {
    final source = StageRig();
    addTearDown(source.close);
    final items = [categoryItem(1, '支出 · 宵夜')];
    await prime(source, items, qianji: true);
    final lease = requirementsLease(
      source,
      (_, path, next) async => path.contains('/requirements')
          ? requirementPage(source, items, items)
          : throw StateError('unexpected $path'),
    );
    await mount(
      tester,
      source,
      lease,
      createResources: (_, _) async => throw const ApiFailure(
        'stage_resources_timeout',
        '新分类还没同步到服务器。检查网络后再点一次，你选好的分类都还在。',
      ),
    );
    final before = (await source.store.read(
      source.fixture.space,
      source.stageId,
    ))!.mappingDraft!;
    await tester.tap(find.byKey(const Key('import-confirm-mapping')));
    await frames(tester, 20);
    expect(find.textContaining('新分类还没同步到服务器'), findsOneWidget);
    expect(source.calls.any((call) => call.contains('/mapping')), isFalse);
    final after = (await source.store.read(
      source.fixture.space,
      source.stageId,
    ))!.mappingDraft!;
    expect(after.choices, before.choices);
    expect(find.textContaining('会新建'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('自动读取完整清单，跨页选择保存且重开仍保留', (tester) async {
    final source = StageRig();
    addTearDown(source.close);
    final items = [
      for (var index = 1; index <= 2; index++)
        {
          'position': index,
          'kind': 'scope',
          'source_kind': 'identifier',
          'source_key': qid(200 + index),
          'resource_type': 'book',
          'first_line': index + 1,
          'attachment_source': null,
        },
    ];
    await prime(source, items);
    final cursors = <String?>[];
    final lease = requirementsLease(source, (method, path, next) async {
      final uri = Uri.parse(path);
      expect(uri.path.endsWith('/requirements'), isTrue);
      final cursor = uri.queryParameters['cursor'];
      cursors.add(cursor);
      return cursor == null
          ? requirementPage(source, items, [items[0]], cursor: 'page-2')
          : requirementPage(source, items, [items[1]]);
    });
    await mount(tester, source, lease);
    expect(cursors, [null, 'page-2']);
    final first = StageImportRequirement.parse(items.first);
    final second = StageImportRequirement.parse(items.last);
    expect(find.text('要你选'), findsOneWidget);
    await tapKey(tester, ValueKey('map-${stageRequirementKey(first)}'), 10);
    await tapKey(tester, ValueKey('pick-${qid(2)}'));
    expect(find.byKey(const Key('import-confirm-mapping')), findsNothing);
    expect(
      (await source.store.read(
        source.fixture.space,
        source.stageId,
      ))!.mappingDraft!.choice(first),
      qid(2),
    );
    await tapKey(tester, ValueKey('map-${stageRequirementKey(second)}'), 10);
    await tapKey(tester, ValueKey('pick-${qid(2)}'));
    expect(
      (await source.store.read(
        source.fixture.space,
        source.stageId,
      ))!.mappingDraft!.choiceCount,
      2,
    );
    expect(button(tester, 'import-confirm-mapping').onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox());
    await mount(tester, source, lease);
    expect(cursors, [null, 'page-2', null, 'page-2']);
    expect(find.text('都对好了'), findsOneWidget);
    expect(find.textContaining('你选的'), findsNWidgets(2));
    expect(button(tester, 'import-confirm-mapping').onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('图片目标未保存阻更新，真实所选bytes传给上传接口并成对落草稿', (tester) async {
    final source = StageRig();
    addTearDown(source.close);
    final item = {
      'position': 1,
      'kind': 'image',
      'source_kind': 'identifier',
      'source_key': qid(201),
      'resource_type': null,
      'first_line': 2,
      'attachment_source': null,
    };
    final items = [item];
    await prime(source, items);
    final lease = requirementsLease(
      source,
      (method, path, next) async => requirementPage(source, items, items),
    );
    var uploads = 0;
    final key = await mount(
      tester,
      source,
      lease,
      chooseImage: () async => XFile.fromData(picture(), path: '实际选择.png'),
      upload: (_, bytes, mime) async {
        uploads++;
        expect(bytes, picture());
        expect(mime, 'image/png');
        return qid(90);
      },
    );
    final requirement = StageImportRequirement.parse(item);
    final itemKey = stageRequirementKey(requirement);
    await tapKey(tester, ValueKey('image-book:$itemKey'), 10);
    await tapKey(tester, ValueKey('pick-book-${qid(2)}'));
    expect(await key.currentState!.prepareForUpdate(), isFalse);
    await tapKey(tester, ValueKey('image-pick:$itemKey'));
    expect(uploads, 1);
    expect(await key.currentState!.prepareForUpdate(), isTrue);
    final saved = (await source.store.read(
      source.fixture.space,
      source.stageId,
    ))!.mappingDraft!;
    expect(saved.mapping['resource_mapping'], {qid(201): qid(90)});
    expect(saved.mapping['attachment_transfers'], {qid(90): qid(2)});
    expect(saved.choice(requirement), qid(90));
    expect(button(tester, 'import-confirm-mapping').onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox());
  });
}
