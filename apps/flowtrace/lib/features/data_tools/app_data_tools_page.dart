import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/money/currency_catalog.dart';
import '../../core/network/api_failure.dart';
import '../../data/attachments/attachment_transfer.dart';
import '../../data/assets/asset_config_repository.dart';
import '../../data/assets/asset_config_store.dart';
import '../../data/data_tools/data_tools_models.dart';
import '../../data/data_tools/data_tools_repository.dart';
import '../../data/data_tools/local_refresh.dart';
import '../../data/data_tools/stage_import_lease.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/sync/sync_engine.dart';
import '../../domain/assets/asset_config.dart';
import '../../ui/ui.dart';
import '../management/management_editor.dart' show managementColors;
import '../management/management_templates.dart';
import 'data_tools_page.dart';
import '../search/search_page.dart';
import 'stage_import_panel.dart';

/// Ordinary app wiring. Remote receipts do not fabricate local ledger entities;
/// the normal authorized snapshot/pull materializes confirmed business data.
class AppDataToolsPage extends StatefulWidget {
  const AppDataToolsPage({required this.app, super.key});
  final AppController app;
  @override
  State<AppDataToolsPage> createState() => _AppDataToolsPageState();
}

class _AppDataToolsPageState extends State<AppDataToolsPage> {
  final _page = GlobalKey<DataToolsPageState>();
  AppController get app => widget.app;

  /// 顶上那排柱线和“会带走几笔”用的账。
  Stream<LedgerView>? _ledger;
  String? _ledgerSpace;
  Stream<LedgerView>? _watch() {
    final space = app.space;
    if (space?.id != _ledgerSpace) {
      _ledgerSpace = space?.id;
      _ledger = space == null
          ? null
          : app.ledger.watch(
              space,
              query: const LedgerQuery(includeArchived: true),
            );
    }
    return _ledger;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    app.registerUpdateParticipant(
      this,
      route: ModalRoute.of(context),
      prepare: () async => await _page.currentState?.prepareForUpdate() ?? true,
    );
  }

  @override
  void dispose() {
    app.unregisterUpdateParticipant(this);
    super.dispose();
  }

  String? _authorityKey() {
    final owner = app.identity;
    if (!app.canSync || owner == null) return null;
    return '${app.space!.id}:${owner.serverIdentity?.syncEpoch}:'
        '${owner.clientId}:${owner.sessionGeneration}';
  }

  DataToolsLease _capture() {
    final owner = app.identity;
    if (!app.canSync || owner == null || app.preparingUpdate) {
      throw const ApiFailure('identity_changed', '请先联网登录当前资料空间。');
    }
    final captured = DataToolsLease.capture(owner);
    return DataToolsLease(
      space: captured.space,
      clientId: captured.clientId,
      epoch: captured.epoch,
      generation: captured.generation,
      supportsGroupPull: captured.supportsGroupPull,
      supportsImportHistory: captured.supportsImportHistory,
      request: captured.request,
      download: captured.download,
      isCurrent: () =>
          mounted &&
          app.canSync &&
          app.space?.id == captured.space.id &&
          captured.isCurrent(),
    );
  }

  SyncLease _sync(DataToolsLease lease) => lease.toSyncLease();

  StageImportLease _captureStage() {
    final owner = app.identity;
    if (!app.canSync || owner == null || app.preparingUpdate) {
      throw const ApiFailure('identity_changed', '请先联网登录当前资料空间。');
    }
    final captured = StageImportLease.capture(owner);
    final data = captured.data;
    return StageImportLease(
      data: DataToolsLease(
        space: data.space,
        clientId: data.clientId,
        epoch: data.epoch,
        generation: data.generation,
        supportsGroupPull: data.supportsGroupPull,
        supportsImportHistory: data.supportsImportHistory,
        request: data.request,
        download: data.download,
        isCurrent: () =>
            mounted &&
            app.canSync &&
            !app.preparingUpdate &&
            app.space?.id == data.space.id &&
            data.isCurrent(),
      ),
      sessionId: captured.sessionId,
      supportsStages: captured.supportsStages,
      capabilities: captured.capabilities,
      upload: captured.upload,
    );
  }

  /// Wait for a concurrent automatic sync without treating a busy ledger
  /// as a lost connection. Revalidate this route and identity on every wake.
  Future<T> _afterSync<T>(SyncLease lease, Future<T> Function() action) async {
    final timer = Stopwatch()..start();
    while (app.syncEngine.busy && timer.elapsed < const Duration(seconds: 45)) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      lease.check();
    }
    lease.check();
    return action();
  }

  Future<void> _refreshLedger(SyncLease lease, {bool fresh = false}) =>
      _afterSync(
        lease,
        () => app.syncEngine.pullLatest(lease, requireFreshGroup: fresh),
      );

  Future<void> _stageChanged(StageImportLease lease) async {
    lease.check();
    if (!lease.data.supportsGroupPull) {
      throw const ApiFailure('group_capability_required', '当前服务器尚未支持完整导入刷新。');
    }
    await _refreshLedger(lease.toSyncLease(), fresh: true);
    lease.check();
  }

  static String _icon(String name, String? kind) {
    for (final template in BookTemplates.values) {
      for (final category in template.categories) {
        if (category.name == name && category.kind == kind) {
          return category.icon;
        }
      }
    }
    return 'other';
  }

  /// D1: writes the categories/tags chosen as “新建” through the normal ledger
  /// path, pushes them, and returns only once the server accepted every one
  /// (no pending outbox, no rejection). The import mapping is saved after this.
  Future<void> _createResources(
    StageImportLease lease,
    List<StageImportNewResource> items,
  ) async {
    lease.check();
    final space = lease.data.space;
    const query = LedgerQuery(includeArchived: true);
    var view = await app.ledger.read(space, query: query);
    lease.check();
    final orders = <String, int>{};
    int nextOrder(String type, String scope, String? kind) => orders.update(
      '$type:$scope:$kind',
      (value) => value + 1,
      ifAbsent: () {
        var max = -1;
        for (final entity in type == 'category' ? view.categories : view.tags) {
          final parent =
              entity.payload[type == 'category' ? 'parent_id' : 'group_id'];
          final order = entity.payload['sort_order'];
          if (entity.scopeId == scope &&
              entity.payload['kind'] == kind &&
              parent == null &&
              order is int &&
              order > max) {
            max = order;
          }
        }
        return max + 1;
      },
    );
    final writes = <LedgerWrite>[
      for (final item in items)
        if (view.find(item.type, item.id) == null)
          LedgerWrite(
            entityType: item.type,
            scopeId: item.scopeId,
            entityId: item.id,
            payload: item.type == 'category'
                ? {
                    'name': item.name,
                    'kind': item.categoryKind,
                    'parent_id': null,
                    'icon': _icon(item.name, item.categoryKind),
                    'sort_order': nextOrder(
                      'category',
                      item.scopeId,
                      item.categoryKind,
                    ),
                    'archived': false,
                  }
                : {
                    'name': item.name,
                    'kind': 'tag',
                    'group_id': null,
                    'color': managementColors.first,
                    'sort_order': nextOrder('tag', item.scopeId, 'tag'),
                    'archived': false,
                  },
          ),
    ];
    if (writes.isNotEmpty) await app.ledger.saveBatch(space, writes);
    lease.check();
    const timeout = ApiFailure(
      'stage_resources_timeout',
      '新分类还没同步到服务器。检查网络后再点一次，你选好的分类都还在。',
    );
    final deadline = DateTime.now().add(const Duration(seconds: 45));
    while (true) {
      final owner = app.identity;
      if (owner == null || !app.canSync) throw timeout;
      try {
        await app.syncEngine.synchronize(SyncLease.capture(owner));
      } on ApiFailure catch (error) {
        if (error.code != 'sync_busy') throw timeout;
      } on StateError {
        // Recovery is running; wait and look again below.
      }
      lease.check();
      view = await app.ledger.read(space, query: query);
      lease.check();
      final entities = [
        for (final item in items) view.find(item.type, item.id),
      ];
      if (entities.any((e) => e == null || e.deleted || e.conflicted)) {
        throw const ApiFailure(
          'stage_resources_rejected',
          '有新分类没能保存到服务器，你选好的分类都还在。可以改选已有的分类后再试。',
        );
      }
      if (entities.every((e) => !e!.pending)) return;
      if (DateTime.now().isAfter(deadline)) throw timeout;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  Future<DataToolsCatalog> _catalog(DataToolsLease lease) async {
    lease.check();
    // A different device may already have undone a previously acknowledged
    // import. Recheck its authoritative operation metadata before skipping a
    // completed local attachment-adoption marker.
    for (final batch in await app.dataTools.list(lease.space)) {
      lease.check();
      final transfers = batch.result?.toJson()['attachment_transfers'] as List?;
      if (batch.phase == 'applied' &&
          batch.epoch == lease.epoch &&
          batch.clientId == lease.clientId &&
          transfers != null &&
          transfers.isNotEmpty) {
        await app.dataTools.refreshRemoteUndo(lease, batch.batchId);
      }
    }
    await _refreshLedger(_sync(lease));
    lease.check();
    final remaining = await DataToolsLocalRefresh(app.dataTools).reconcile(
      lease,
      adopt: (receipt, undo) => _adopt(lease, receipt, undo: undo),
    );
    lease.check();
    if (remaining > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && lease.isCurrent()) {
          showFtToast(context, '有 $remaining 次导入还在更新本机账本，稍后会自动完成。');
        }
      });
    }
    var groups = const <AssetGroup>[];
    if (app.identity?.serverIdentity?.supportsStagedImports == true) {
      final config = AssetConfigRepository(
        AssetConfigStore(app.repository),
        refreshPermissions: (sync) =>
            _afterSync(sync, () => app.syncEngine.refreshScopes(sync)),
      );
      final snapshot = await config.refresh(
        _sync(lease),
        AssetConfigSection.groups,
      );
      lease.check();
      groups = snapshot.groups;
    }
    final view = await app.ledger.read(lease.space);
    lease.check();
    return DataToolsCatalog(
      books: [
        for (final book in view.books.where(
          (item) =>
              !item.effectiveArchived &&
              !item.pending &&
              !item.conflicted &&
              view.canCreate('bill', item.id),
        ))
          DataToolsBookOption(
            id: book.id,
            name: book.name,
            currency: book.payload['currency'] as String,
            currencyScale: currencyScales[book.payload['currency']]!,
            timezone: book.payload['timezone'] as String,
          ),
      ],
      resources: [
        for (final item in [...view.accounts, ...view.categories, ...view.tags])
          // Unconfirmed local items cannot be referenced by a server import.
          if (!item.effectiveArchived && !item.pending && !item.conflicted)
            DataToolsResourceOption(
              id: item.id,
              kind: item.type,
              name: item.name,
              scopeId: item.scopeId,
              parentId: item.payload['parent_id'] as String?,
              glyph: item.payload['glyph'] as String?,
              categoryKind: item.type == 'category'
                  ? item.payload['kind'] as String?
                  : null,
            ),
        for (final item in [...view.books, ...view.bills, ...view.budgets])
          if (!item.deleted &&
              !item.effectiveArchived &&
              !item.pending &&
              !item.conflicted)
            DataToolsResourceOption(
              id: item.id,
              kind: item.type,
              name: item.name.isNotEmpty
                  ? item.name
                  : '${item.payload['occurred_at'] ?? '账单'} · ${item.id.substring(0, 8)}',
              scopeId: item.scopeId,
            ),
        for (final group in groups)
          DataToolsResourceOption(
            id: group.id,
            kind: 'account_group',
            name: group.name,
            scopeId: lease.space.userId,
          ),
      ],
    );
  }

  AttachmentLease _attachmentLease(DataToolsLease lease) {
    lease.check();
    final captured = AttachmentLease.capture(app.identity!);
    if (captured.space.id != lease.space.id ||
        captured.epoch != lease.epoch ||
        captured.clientId != lease.clientId ||
        captured.generation != lease.generation) {
      throw const ApiFailure('identity_changed', '账号有变化，请重新打开这个页面。');
    }
    return AttachmentLease(
      space: captured.space,
      epoch: captured.epoch,
      clientId: captured.clientId,
      generation: captured.generation,
      request: captured.request,
      download: captured.download,
      isCurrent: () => captured.isCurrent() && lease.isCurrent(),
    );
  }

  Future<void> _changed(
    DataToolsLease lease,
    DataImportApplied? result, {
    required bool undo,
  }) async {
    lease.check();
    var effectiveUndo = undo;
    if (result != null) {
      await app.dataTools.refreshRemoteUndo(lease, result.batchId);
      lease.check();
      final current = await app.dataTools.read(lease.space, result.batchId);
      lease.check();
      effectiveUndo = undo || current?.phase == 'undone';
    }
    await _refreshLedger(_sync(lease));
    lease.check();
    if (result == null) return;
    await DataToolsLocalRefresh(app.dataTools).acknowledge(
      lease,
      result,
      undo: effectiveUndo,
      adopt: (receipt, reversing) => _adopt(lease, receipt, undo: reversing),
    );
  }

  Future<void> _adopt(
    DataToolsLease lease,
    DataImportApplied result, {
    required bool undo,
  }) async {
    lease.check();
    final raw = result.toJson()['attachment_transfers'] as List? ?? const [];
    if (raw.isEmpty) return;
    final attachmentLease = _attachmentLease(lease);
    final transfer = await app.attachments();
    lease.check();
    for (final receipt in raw) {
      await transfer.adoptImportReceipt(
        attachmentLease,
        dataToolsObject(receipt),
        reverse: undo,
      );
      lease.check();
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: app,
    builder: (context, _) => _authorityKey() == null
        ? const FtTopPage(
            title: '导入与导出',
            figure: FtTopFigure(lead: '现在离线', text: '连上服务器才能导入或导出'),
            children: [
              FtEmpty(title: '联网并登录后才能导入或导出', message: '没做完的导入会保留，登录后可以接着做。'),
            ],
          )
        : StreamBuilder<LedgerView>(
            stream: _watch(),
            builder: (context, snapshot) => DataToolsPage(
              key: _page,
              repository: app.dataTools,
              captureLease: _capture,
              loadCatalog: _catalog,
              onMutation: _changed,
              authority: app,
              authorityKey: _authorityKey,
              hideAmounts: app.preferences.value.hideAmounts,
              preferences: app.preferences.value,
              ledger: snapshot.data,
              onViewBills: (ids) {
                final space = app.space;
                if (!mounted || space == null || _authorityKey() == null)
                  return;
                Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        SearchPage(app: app, space: space, withinIds: ids),
                  ),
                );
              },
              stageStore: app.stageImports,
              captureStageLease: _captureStage,
              refreshStageProjection: _stageChanged,
              createResources: _createResources,
              initialTab: ModalRoute.of(context)?.settings.arguments == 'export'
                  ? 1
                  : 0,
              uploadImage: (lease, bytes, mediaType) async {
                final captured = _attachmentLease(lease);
                final transfer = await app.attachments();
                lease.check();
                final staged = await transfer.repository.stage(
                  lease.space,
                  lease.epoch,
                  lease.space.userId,
                  bytes,
                  mediaType: mediaType,
                );
                lease.check();
                final uploaded = await transfer.upload(captured, staged.id);
                lease.check();
                return uploaded.id;
              },
            ),
          ),
  );
}
