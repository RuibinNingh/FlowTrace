import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../core/network/api_failure.dart';
import '../../data/data_tools/data_tools_models.dart';
import '../../data/data_tools/data_tools_repository.dart';
import '../../data/data_tools/export_saver.dart';
import '../../data/data_tools/stage_import_lease.dart';
import '../../data/data_tools/stage_import_store.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/preferences/app_preferences.dart';
import '../../ui/ui.dart';
import '../shared/bill_line.dart';
import '../shared/day_slots.dart';
import 'import_error_labels.dart';
import 'stage_import_panel.dart';
import 'stage_import_views.dart';

final class DataToolsBookOption {
  const DataToolsBookOption({
    required this.id,
    required this.name,
    required this.currency,
    required this.currencyScale,
    required this.timezone,
  });
  final String id, name, currency, timezone;
  final int currencyScale;
}

final class DataToolsResourceOption {
  const DataToolsResourceOption({
    required this.id,
    required this.kind,
    required this.name,
    required this.scopeId,
    this.categoryKind,
    this.parentId,
    this.glyph,
  });
  final String id, kind, name, scopeId;
  final String? categoryKind, parentId, glyph;
}

final class DataToolsCatalog {
  const DataToolsCatalog({required this.books, required this.resources});
  final List<DataToolsBookOption> books;
  final List<DataToolsResourceOption> resources;
}

typedef DataToolsMutationObserver =
    Future<void> Function(
      DataToolsLease lease,
      DataImportApplied? applied, {
      required bool undo,
    });
typedef DataToolsImageUpload =
    Future<String> Function(
      DataToolsLease lease,
      Uint8List bytes,
      String mediaType,
    );

/// 导入与导出. The import tab is the complete (staged) Qianji import; the small
/// ≤50-row flow only appears when the server cannot run staged imports.
final class DataToolsPage extends StatefulWidget {
  const DataToolsPage({
    super.key,
    required this.repository,
    required this.captureLease,
    required this.loadCatalog,
    required this.onMutation,
    required this.authority,
    required this.authorityKey,
    this.uploadImage,
    this.chooseFile,
    this.chooseImage,
    this.chooseExportDestination,
    this.stageStore,
    this.captureStageLease,
    this.refreshStageProjection,
    this.createResources,
    this.hideAmounts = false,
    this.onViewBills,
    this.initialTab = 0,
    this.ledger,
    this.preferences = const AppPreferences(),
  });
  final DataToolsRepository repository;
  final FutureOr<DataToolsLease> Function() captureLease;
  final Future<DataToolsCatalog> Function(DataToolsLease lease) loadCatalog;
  final DataToolsMutationObserver onMutation;
  final Listenable authority;
  final String? Function() authorityKey;
  final DataToolsImageUpload? uploadImage;
  final Future<XFile?> Function()? chooseFile, chooseImage;
  final Future<DataToolsExportDestination?> Function(String format)?
  chooseExportDestination;
  final StageImportStore? stageStore;
  final FutureOr<StageImportLease> Function()? captureStageLease;
  final Future<void> Function(StageImportLease)? refreshStageProjection;
  final StageImportCreateResources? createResources;
  final bool hideAmounts;
  final ValueChanged<Set<String>>? onViewBills;

  /// 0 = 导入, 1 = 导出.
  final int initialTab;

  /// 这台设备上的账，用来画“都在哪些日子”和数一数会带走几笔；没有时照样能用。
  final LedgerView? ledger;
  final AppPreferences preferences;
  @override
  State<DataToolsPage> createState() => DataToolsPageState();
}

class DataToolsPageState extends State<DataToolsPage> {
  final _stagePanel = GlobalKey<StageImportPanelState>();
  bool get _hasStages =>
      widget.stageStore != null &&
      widget.captureStageLease != null &&
      widget.refreshStageProjection != null &&
      !_stagesUnsupported;
  bool _stagesUnsupported = false;
  late int _tab = widget.initialTab.clamp(0, 1);
  DataToolsCatalog? _catalog;
  DataToolsLease? _viewLease;
  String? _authorityKey, _bookId, _fileName, _message;
  Uint8List? _fileBytes;
  ImportFileKind _kind = ImportFileKind.qianjiCsv;
  DataImportParseResult? _parsed;
  StoredDataImport? _draft;
  DataImportPreview? _preview;
  List<StoredDataImport> _pending = [];
  final _resourceMapping = <String, Map<String, String>>{};
  final _imageMapping = <String, String>{};
  final _scopeMapping = <String, String>{};
  final _exportScopes = <String>{};

  /// 导出从哪天到哪天，两头都含；null 是不限。
  String? _from, _to;
  (LedgerView, String)? _countedFor;
  List<LedgerEntity> _counted = const [];
  List<DataImportHistoryItem> _history = [];
  String? _historyCursor;
  bool _hasMore = false,
      _busy = false,
      _includeConfiguration = true,
      _embedded = false;
  String _format = 'json', _order = 'date_asc';

  /// Rejects version changes while unsaved file/mapping choices are in memory.
  /// Once staged, the complete request is already in the partitioned database.
  Future<bool> prepareForUpdate() async =>
      !_busy &&
      !widget.repository.busy &&
      !(widget.stageStore?.busy ?? false) &&
      (_fileBytes == null || _draft != null) &&
      (await _stagePanel.currentState?.prepareForUpdate() ?? true);

  @override
  void initState() {
    super.initState();
    _authorityKey = widget.authorityKey();
    widget.authority.addListener(_authorityChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    widget.authority.removeListener(_authorityChanged);
    super.dispose();
  }

  void _authorityChanged() {
    final key = widget.authorityKey();
    if (key == _authorityKey || !mounted) return;
    setState(() {
      _authorityKey = key;
      _catalog = null;
      _viewLease = null;
      _fileBytes = null;
      _fileName = null;
      _bookId = null;
      _parsed = null;
      _draft = null;
      _preview = null;
      _history = [];
      _pending = [];
      _imageMapping.clear();
      _resourceMapping.clear();
      _scopeMapping.clear();
      _exportScopes.clear();
      _from = _to = null;
      _message = '账号有变化，请重新载入。';
    });
  }

  Future<void> _run(Future<void> Function(DataToolsLease lease) action) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    DataToolsLease? lease;
    try {
      lease = await widget.captureLease();
      lease.check();
      await action(lease);
    } catch (error) {
      if (mounted && (lease == null || lease.isCurrent())) {
        setState(() {
          _message = error is ApiFailure
              ? importFailureDescription(error)
              : error is FormatException
              ? '文件没有通过核对，请检查后重试。'
              : '这一步没完成，请再试一次。';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Future<void> _load() => _run((lease) async {
    final catalog = await widget.loadCatalog(lease);
    final pending = await widget.repository.list(lease.space);
    final history = await widget.repository.history(lease);
    lease.check();
    if (!mounted) return;
    setState(() {
      _catalog = catalog;
      _viewLease = lease;
      _bookId =
          catalog.books.where((book) => book.id == _bookId).firstOrNull?.id ??
          catalog.books.firstOrNull?.id;
      _pending = pending
          .where((row) => !{'applied', 'undone'}.contains(row.phase))
          .toList();
      _history = history.items;
      _historyCursor = history.nextCursor;
      _hasMore = history.hasMore;
      if (_exportScopes.isEmpty) {
        if (_bookId != null) _exportScopes.add(_bookId!);
        _exportScopes.add(lease.space.userId);
      }
    });
  });

  DataToolsBookOption? get _book =>
      _catalog?.books.where((book) => book.id == _bookId).firstOrNull;

  Future<void> _chooseFile() {
    return _run((lease) async {
      final file =
          await (widget.chooseFile?.call() ??
              openFile(
                acceptedTypeGroups: const [
                  XTypeGroup(
                    label: '账单数据',
                    extensions: ['csv', 'xlsx', 'json'],
                  ),
                ],
              ));
      lease.check();
      if (file == null) return;
      var kind = _kind;
      final name = file.name.toLowerCase();
      if (name.endsWith('.json')) {
        kind = ImportFileKind.flowtraceJson;
      } else if (kind.isQianji && name.endsWith('.xlsx')) {
        kind = ImportFileKind.qianjiXlsx;
      } else if (kind.isQianji && name.endsWith('.csv')) {
        kind = ImportFileKind.qianjiCsv;
      }
      final length = await file.length();
      lease.check();
      const limit = dataToolsFileLimit;
      if (length < 1 || length > limit) {
        throw ApiFailure('import_file_too_large', '请选择不超过5MiB的非空数据文件。');
      }
      final bytes = await file.readAsBytes();
      lease.check();
      if (bytes.length != length) throw const FormatException('选择期间文件已变化。');
      if (!mounted) return;
      setState(() {
        _fileBytes = bytes;
        _fileName = file.name;
        _kind = kind;
        _draft = null;
        _preview = null;
        _parsed = null;
        _imageMapping.clear();
        _resourceMapping.clear();
        _scopeMapping.clear();
      });
      await _parse(lease);
    });
  }

  Future<DataImportParseResult> _parse(DataToolsLease lease) async {
    final bytes = _fileBytes;
    if (bytes == null) {
      throw const ApiFailure('import_file_required', '请先选择数据文件。');
    }
    final book = _book;
    if (_kind.isQianji && book == null) {
      throw const ApiFailure('import_book_required', '请先选择目标账本。');
    }
    final options = <String, Object?>{
      if (!_kind.isQianji) 'source_namespace': 'flowtrace-export',
      if (_kind.isQianji)
        'template_mapping': {
          'scope_id': book!.id,
          'timezone': book.timezone,
          'currency': book.currency,
          'currency_scale': book.currencyScale,
          'account_names': _resourceMapping['account'] ?? <String, String>{},
          'category_names': _resourceMapping['category'] ?? <String, String>{},
          'tag_names': _resourceMapping['tag'] ?? <String, String>{},
          'image_urls': _imageMapping,
        },
    };
    final parsed = await widget.repository.parse(
      lease,
      bytes,
      _kind,
      options: options,
    );
    lease.check();
    if (!mounted) return parsed;
    setState(() {
      _parsed = parsed;
      _preview = null;
      final ids =
          parsed.document?.rows.map((row) => row.sourceId).toSet() ??
          <String>{};
      for (final row in parsed.document?.rows ?? <DataImportRow>[]) {
        if (!ids.contains(row.scopeId) &&
            row.entityType == 'account' &&
            !_catalog!.books.any((book) => book.id == row.scopeId)) {
          _scopeMapping.putIfAbsent(row.scopeId, () => lease.space.userId);
        }
      }
    });
    return parsed;
  }

  Set<String> get _nativeImageIds => {
    for (final row in _parsed?.document?.rows ?? <DataImportRow>[])
      if (row.entityType == 'bill')
        ...(row.payload['attachment_ids'] as List? ?? []).cast<String>(),
  };

  Future<void> _pickImage(String source) => _run((lease) async {
    final upload = widget.uploadImage;
    if (upload == null) {
      throw const ApiFailure('import_image_unavailable', '原图上传尚未就绪，请稍后重试。');
    }
    final file =
        await (widget.chooseImage?.call() ??
            openFile(
              acceptedTypeGroups: const [
                XTypeGroup(
                  label: '账单原图',
                  extensions: ['png', 'jpg', 'jpeg', 'webp'],
                ),
              ],
            ));
    lease.check();
    if (file == null) return;
    if (await file.length() > 10 * 1024 * 1024) {
      throw const ApiFailure('attachment_too_large', '单张原图不能超过10MiB。');
    }
    final original = await file.readAsBytes();
    lease.check();
    final expected = _parsed?.attachmentSources
        .where((item) => item.sourceId == source)
        .firstOrNull;
    final suffix = file.name.toLowerCase().split('.').last;
    final media =
        expected?.mediaType ??
        switch (suffix) {
          'jpg' || 'jpeg' => 'image/jpeg',
          'png' => 'image/png',
          'webp' => 'image/webp',
          _ => throw const FormatException('图片类型无效。'),
        };
    if (expected != null &&
        (original.length != expected.sizeBytes ||
            sha256.convert(original).toString() != expected.sha256)) {
      throw const ApiFailure(
        'import_image_hash_mismatch',
        '所选图片与导出清单不一致，请选择原始图片。',
      );
    }
    final id = dataToolsUuid(await upload(lease, original, media));
    lease.check();
    if (!mounted) return;
    setState(() {
      _imageMapping[source] = id;
      _draft = null;
      _preview = null;
    });
  });

  Future<void> _prepare() => _run((lease) async {
    final parsed = await _parse(lease);
    final document = parsed.document;
    if (document == null) {
      throw const ApiFailure('import_mapping_required', '请完成资源选择并修正错误行。');
    }
    if (!_kind.isQianji && !_nativeImageIds.every(_imageMapping.containsKey)) {
      throw const ApiFailure('import_images_required', '请为每张账单原图选择对应文件。');
    }
    final transfers = <String, String>{};
    if (_kind.isQianji) {
      for (final id in _imageMapping.values) {
        transfers[id] = _book!.id;
      }
    } else {
      for (final entry in _imageMapping.entries) {
        final scopes = document.rows
            .where(
              (row) =>
                  row.entityType == 'bill' &&
                  (row.payload['attachment_ids'] as List? ?? []).contains(
                    entry.key,
                  ),
            )
            .map((row) => row.scopeId)
            .toSet();
        if (scopes.length != 1) throw const FormatException('一张原图的账本范围不明确。');
        transfers[entry.value] = scopes.single;
      }
    }
    final draft = await widget.repository.stage(
      lease,
      document,
      scopeMapping: _scopeMapping,
      resourceMapping: _kind.isQianji ? const {} : _imageMapping,
      attachmentTransfers: transfers,
    );
    final preview = await widget.repository.preview(lease, draft.batchId);
    lease.check();
    if (!mounted) return;
    setState(() {
      _draft = draft;
      _preview = preview;
    });
  });

  Future<void> _finishMutation(
    DataToolsLease lease,
    DataImportApplied? result, {
    required bool undo,
  }) async {
    lease.check();
    var effectiveUndo = undo;
    if (result != null) {
      final current = await widget.repository.read(lease.space, result.batchId);
      lease.check();
      effectiveUndo = undo || current?.phase == 'undone';
    }
    try {
      await widget.onMutation(lease, result, undo: effectiveUndo);
      lease.check();
      if (result != null) {
        final current = await widget.repository.read(
          lease.space,
          result.batchId,
        );
        lease.check();
        effectiveUndo = effectiveUndo || current?.phase == 'undone';
      }
      if (!mounted) return;
      setState(() {
        _message = effectiveUndo && !undo
            ? '该批次已在其他操作中撤销，本机账本已刷新。'
            : effectiveUndo
            ? '迁移已撤销，本机账本已刷新。'
            : '导入已确认，本机账本已刷新。';
      });
    } catch (_) {
      if (mounted && lease.isCurrent()) {
        setState(() {
          _message = effectiveUndo
              ? '服务端已撤销，本机同步尚未完成，请稍后同步查看。'
              : '服务端已确认导入，本机同步尚未完成，请稍后同步查看。';
        });
      }
    }
    if (!mounted || !lease.isCurrent()) return;
    final pending = await widget.repository.list(lease.space);
    final history = await widget.repository.history(lease);
    final catalog = await widget.loadCatalog(lease);
    lease.check();
    if (!mounted) return;
    setState(() {
      _catalog = catalog;
      _bookId =
          catalog.books.where((book) => book.id == _bookId).firstOrNull?.id ??
          catalog.books.firstOrNull?.id;
      _pending = pending
          .where((row) => !{'applied', 'undone'}.contains(row.phase))
          .toList();
      _history = history.items;
      _historyCursor = history.nextCursor;
      _hasMore = history.hasMore;
      _preview = null;
      _fileBytes = null;
    });
  }

  Future<void> _confirm() async {
    final draft = _draft, preview = _preview;
    if (draft == null || preview == null || !preview.canApply || _busy) return;
    final agreed = await showFtConfirm(
      context,
      title: '确认导入',
      message: '将按当前预览处理${preview.rows.length}条记录。重复来源会保留原记录，合法同额账单不会合并。',
      confirm: '确认导入',
      cancel: '返回核对',
      danger: false,
    );
    if (agreed != true || !mounted) return;
    await _run((lease) async {
      final result = await widget.repository.apply(
        lease,
        draft.batchId,
        preview,
      );
      await _finishMutation(lease, result, undo: false);
    });
  }

  Future<void> _resume(StoredDataImport draft) => _run((lease) async {
    if ({'sending', 'uncertain'}.contains(draft.phase)) {
      final result = await widget.repository.retryPending(lease, draft.batchId);
      await _finishMutation(lease, result, undo: false);
    } else {
      final preview = await widget.repository.preview(lease, draft.batchId);
      lease.check();
      if (!mounted) return;
      setState(() {
        _draft = draft;
        _preview = preview;
      });
    }
  });

  Future<void> _undo(DataImportHistoryItem item) => _run((lease) async {
    final preview = await widget.repository.undoPreview(lease, item.batchId);
    lease.check();
    if (!mounted) return;
    if (!preview.canUndo) {
      setState(() {
        _message = preview.status == 'undone'
            ? '这次导入已经撤销。'
            : '有账单或图片在导入后被改过或用过，现在不能整体撤销。';
      });
      return;
    }
    final agreed = await showFtConfirm(
      context,
      title: '撤销这次导入？',
      message: '会删除这次导入的${preview.createdCount}条记录，其他导入不受影响。',
      confirm: '撤销导入',
    );
    lease.check();
    if (agreed != true) return;
    final original = await widget.repository.read(lease.space, item.batchId);
    lease.check();
    await widget.repository.undo(lease, item.batchId);
    await _finishMutation(lease, original?.result, undo: true);
  });

  Future<void> _moreHistory() => _run((lease) async {
    final page = await widget.repository.history(lease, cursor: _historyCursor);
    lease.check();
    if (!mounted) return;
    setState(() {
      final known = _history.map((row) => row.batchId).toSet();
      _history = [
        ..._history,
        ...page.items.where((row) => !known.contains(row.batchId)),
      ];
      _historyCursor = page.nextCursor;
      _hasMore = page.hasMore;
    });
  });

  Future<void> _export() => _run((lease) async {
    if (_exportScopes.isEmpty) {
      throw const ApiFailure('export_scope_required', '请至少选择一个账本或个人账户范围。');
    }
    final from = _from, to = _to;
    final target =
        await (widget.chooseExportDestination?.call(_format) ??
            chooseDataToolsExport(_format));
    lease.check();
    if (target == null) return;
    try {
      final bytes = await widget.repository.export(lease, _format, {
        'scope_ids': _exportScopes.toList(),
        'date_from': from,
        'date_to': to,
        'order': _order,
        'include_configuration': _includeConfiguration,
        'include_images': _format == 'xlsx' && _embedded ? 'embedded' : 'links',
      });
      final status = await target.write(bytes, guard: lease.check);
      if (mounted && lease.isCurrent()) {
        setState(() {
          _message = status == DataToolsExportStatus.saved
              ? '导出文件已保存。'
              : '已发起浏览器下载，请在下载列表查看文件。';
        });
      }
    } finally {
      await target.discard();
    }
  });

  List<DataToolsResourceOption> _choices(String kind) =>
      _catalog?.resources
          .where(
            (row) =>
                row.kind == kind &&
                (row.scopeId == _bookId ||
                    kind == 'account' &&
                        row.scopeId == _viewLease?.space.userId),
          )
          .toList() ??
      [];

  Widget _field(Widget child) => FtPad(top: FlowSpace.x3, child: child);

  Widget _mappingField(DataMappingRequirement item) {
    if (item.kind == 'image') {
      return _imageField(item.sourceValue, '图片：${item.sourceValue}');
    }
    final choices = _choices(item.kind);
    final selected = _resourceMapping[item.kind]?[item.sourceValue];
    return _field(
      DropdownButtonFormField<String>(
        key: ValueKey('${item.kind}:${item.sourceValue}:$selected'),
        initialValue: choices.any((row) => row.id == selected)
            ? selected
            : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText:
              '${switch (item.kind) {
                'account' => '账户',
                'category' => '分类',
                _ => '标签',
              }}：${item.sourceValue}',
        ),
        items: [
          for (final choice in choices)
            DropdownMenuItem(
              value: choice.id,
              child: Text(choice.name, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: _busy
            ? null
            : (value) {
                if (value == null) return;
                setState(() {
                  (_resourceMapping[item.kind] ??= {})[item.sourceValue] =
                      value;
                  _draft = null;
                  _preview = null;
                });
              },
      ),
    );
  }

  Widget _imageField(String source, String label) => FtGroup(
    children: [
      FtListItem(
        title: label,
        subtitle: _imageMapping.containsKey(source) ? '图片已选好' : '请选择对应的图片',
        trailing: FtButton.quiet(
          _imageMapping.containsKey(source) ? '重选' : '选择原图',
          onPressed: _busy ? null : () => _pickImage(source),
        ),
      ),
    ],
  );

  List<Widget> _nativeScopes() {
    final document = _parsed?.document;
    if (document == null || _kind.isQianji) return [];
    final internal = document.rows.map((row) => row.sourceId).toSet();
    final scopes = document.rows
        .map((row) => row.scopeId)
        .toSet()
        .where(
          (id) =>
              !internal.contains(id) &&
              id != _viewLease?.space.userId &&
              !_catalog!.books.any((book) => book.id == id),
        );
    return [
      for (final source in scopes)
        _field(
          DropdownButtonFormField<String>(
            key: ValueKey('scope:$source:${_scopeMapping[source]}'),
            initialValue: _scopeMapping[source],
            isExpanded: true,
            decoration: const InputDecoration(labelText: '文件里的账本对应到'),
            items: [
              if (document.rows
                  .where((row) => row.scopeId == source)
                  .every((row) => row.entityType == 'account'))
                DropdownMenuItem(
                  value: _viewLease!.space.userId,
                  child: const Text('我的个人资产与账户'),
                ),
              for (final book in _catalog!.books)
                DropdownMenuItem(value: book.id, child: Text(book.name)),
            ],
            onChanged: _busy
                ? null
                : (value) {
                    if (value != null) {
                      setState(() {
                        _scopeMapping[source] = value;
                        _draft = null;
                        _preview = null;
                      });
                    }
                  },
          ),
        ),
    ];
  }

  List<Widget> _legacyImport() {
    final t = context.ft;
    final document = _draft?.document ?? _parsed?.document;
    return [
      FtGroup(
        children: [
          FtChoiceItem<ImportFileKind>(
            title: '文件格式',
            value: _kind,
            options: [
              for (final kind in ImportFileKind.values) (kind, kind.label),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() {
                    _kind = value;
                    _parsed = null;
                    _draft = null;
                    _preview = null;
                    _imageMapping.clear();
                    _resourceMapping.clear();
                    _scopeMapping.clear();
                  }),
          ),
          FtChoiceItem<String?>(
            title: '导入到',
            value: _bookId,
            options: [
              for (final book in _catalog?.books ?? <DataToolsBookOption>[])
                (book.id, book.name),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() {
                    _bookId = value;
                    _parsed = null;
                    _draft = null;
                    _preview = null;
                    _resourceMapping.clear();
                    _scopeMapping.clear();
                  }),
          ),
        ],
      ),
      if (_book != null && _kind.isQianji)
        FtPad(
          top: FlowSpace.x2,
          child: Text(
            '时间按 ${_book!.timezone} 计算，金额使用 ${_book!.currency}。',
            style: FlowText.caption.copyWith(color: t.ink2),
          ),
        ),
      FtPad(
        top: FlowSpace.x4,
        child: Align(
          alignment: Alignment.centerLeft,
          child: FtButton.quiet(
            _fileName ?? '选择数据文件',
            icon: Icons.upload_file_outlined,
            onPressed: _busy ? null : _chooseFile,
          ),
        ),
      ),
      if (_parsed != null) ...[
        for (final mapping in _parsed!.mappings) _mappingField(mapping),
        if (!_kind.isQianji) ...[
          ..._nativeScopes(),
          for (final id in _nativeImageIds)
            _imageField(id, '账单图片 ${_nativeImageIds.toList().indexOf(id) + 1}'),
        ],
      ],
      for (final error in [...?_parsed?.errors, ...?_preview?.errors])
        FtPad(
          top: FlowSpace.x2,
          child: Text(
            importErrorDescription(error),
            style: FlowText.caption.copyWith(color: t.danger),
          ),
        ),
      if (_parsed?.requestId != null)
        FtPad(
          top: FlowSpace.x1,
          child: SelectableText(
            '请求ID：${_parsed!.requestId}',
            style: FlowText.captionSmall.copyWith(color: t.ink2),
          ),
        ),
      FtPad(
        top: FlowSpace.x4,
        child: FtButton(
          '生成导入预览',
          expand: true,
          busy: _busy,
          onPressed: _fileBytes == null ? null : _prepare,
        ),
      ),
      if (document != null) ...[
        FtSectionHeader(
          '导入预览',
          caption: _preview == null
              ? '共 ${document.rows.length} 条'
              : _preview!.canApply
              ? '可以导入'
              : '有冲突，请核对',
        ),
        for (final row in document.rows) _legacyRow(row),
        FtPad(
          top: FlowSpace.x4,
          child: FtButton(
            '确认正式导入',
            expand: true,
            onPressed: _busy || _preview?.canApply != true ? null : _confirm,
          ),
        ),
      ],
      if (_pending.isNotEmpty) ...[
        const FtSectionHeader('上次没做完的导入'),
        FtGroup(
          children: [
            for (final draft in _pending)
              FtListItem(
                title: draft.document.namespace,
                subtitle: {'sending', 'uncertain'}.contains(draft.phase)
                    ? '上次的结果还没确认'
                    : '预览已保存',
                trailing: FtTextAction(
                  {'sending', 'uncertain'}.contains(draft.phase)
                      ? '再试一次'
                      : '继续预览',
                  onPressed: _busy ? null : () => _resume(draft),
                ),
              ),
          ],
        ),
      ],
      StageRecords(
        entries: _historyEntries,
        onMore: _hasMore ? _moreHistory : null,
        busy: _busy,
      ),
    ];
  }

  Widget _legacyRow(DataImportRow row) {
    final payload = row.payload;
    final amount = row.entityType == 'bill'
        ? Money.fromJson(payload['money'], positive: true)
        : null;
    final status = _preview?.rows
        .where((item) => item['source_id'] == row.sourceId)
        .firstOrNull;
    final title = row.entityType == 'bill'
        ? _billLabel(payload['bill_type'])
        : '${_entityLabel(row.entityType)} · ${payload['name'] ?? ''}';
    return FtLedgerRow(
      leading: FtGlyph.of(title, size: FtGlyphSize.small),
      title: title,
      subtitle: [
        if (payload['business_date'] is String) payload['business_date'],
        status?['status'] == 'duplicate'
            ? '已经导入过，会保留原来的'
            : status?['warning'] != null
            ? '有内容相同的其他账单，请确认不是重复'
            : '按当前选择导入',
      ].join(' · '),
      trailing: amount == null
          ? null
          : FtAmount(
              widget.hideAmounts
                  ? '••••'
                  : '${amount.currency} ${amount.display()}',
            ),
    );
  }

  List<ImportRecordEntry> get _historyEntries => [
    for (final item in _history)
      ImportRecordEntry(
        id: item.stageId ?? item.batchId,
        batchId: item.batchId,
        title:
            item.fileName ??
            item.format?.label.split('（').first ??
            item.sourceNamespace,
        time: item.createdAt,
        keptCategories: item.keptCategories,
        remoteStatus: item.status,
        count: {'applied', 'undone'}.contains(item.status)
            ? item.createdCount
            : (item.rowCount > 0 ? item.rowCount : null),
        status: importStatusLabel(item.status),
        // A remote stage needs the original file/session workflow. It must
        // never be sent through the legacy, small-batch undo command.
        onUndo: item.stageId == null && item.canUndo ? () => _undo(item) : null,
      ),
  ];

  Widget _stageImport() => StageImportPanel(
    key: _stagePanel,
    hideAmounts: widget.hideAmounts,
    onViewBills: widget.onViewBills,
    store: widget.stageStore!,
    captureLease: widget.captureStageLease!,
    authority: widget.authority,
    authorityKey: widget.authorityKey,
    chooseFile: widget.chooseFile,
    chooseImage: widget.chooseImage,
    refreshProjection: widget.refreshStageProjection == null
        ? null
        : (lease) async {
            await widget.refreshStageProjection!(lease);
            lease.check();
            final updated = await widget.loadCatalog(lease.data);
            DataImportHistoryPage? latest;
            if (lease.supports('import-history-v1')) {
              try {
                latest = await widget.repository.history(lease.data);
              } on ApiFailure {
                // A missing history page cannot invalidate a successful pull.
                lease.check();
              }
            }
            lease.check();
            if (mounted) {
              setState(() {
                _catalog = updated;
                if (latest != null) {
                  _history = latest.items;
                  _historyCursor = latest.nextCursor;
                  _hasMore = latest.hasMore;
                }
              });
              await WidgetsBinding.instance.endOfFrame;
              lease.check();
            }
          },
    createResources: widget.createResources,
    visible: _tab == 0,
    actions: [_other()],
    banner: _said(),
    history: _known,
    extraRecords: _historyEntries,
    onMoreRecords: _hasMore ? _moreHistory : null,
    onUnsupported: () => setState(() => _stagesUnsupported = true),
    uploadImage: widget.uploadImage == null
        ? null
        : (lease, bytes, mediaType) =>
              widget.uploadImage!(lease.data, bytes, mediaType),
    resources: [
      for (final resource in _catalog!.resources)
        StageImportResourceOption(
          id: resource.id,
          name: resource.name,
          kind: resource.kind,
          scopeId: resource.scopeId,
          categoryKind: resource.categoryKind,
          parentId: resource.parentId,
          glyph: resource.glyph,
        ),
    ],
    destinations: [
      for (final book in _catalog!.books)
        StageImportDestination(
          id: book.id,
          name: book.name,
          timezone: book.timezone,
          currency: book.currency,
          currencyScale: book.currencyScale,
        ),
    ],
  );

  void _toggleScope(String id, bool selected) => setState(() {
    if (selected) {
      _exportScopes.add(id);
    } else {
      _exportScopes.remove(id);
    }
  });

  // ---------- 导出 ----------

  static String _day(DateTime date) => date.toIso8601String().substring(0, 10);
  static String get _today => _day(DateTime.now());

  /// 选中的账本里已经同步的账，从新到旧。
  List<LedgerEntity> get _exportable {
    final view = widget.ledger;
    if (view == null) return const [];
    final key = (view, (_exportScopes.toList()..sort()).join());
    if (_countedFor != key) {
      _countedFor = key;
      _counted = [
        for (final bill in view.bills)
          if (!bill.pending &&
              bill.brief.day != null &&
              _exportScopes.contains(bill.scopeId))
            bill,
      ]..sort((a, b) => b.brief.day!.compareTo(a.brief.day!));
    }
    return _counted;
  }

  DaySlots? _daysOf(List<LedgerEntity> bills) {
    if (bills.isEmpty) return null;
    final last = bills.first.brief.day!;
    return DaySlots(
      bills.last.brief.day!,
      last.compareTo(_today) > 0 ? last : _today,
    );
  }

  List<FtStem> _stemsOf(
    List<LedgerEntity> bills,
    DaySlots days, {
    required bool strong,
  }) => [
    for (final bill in bills)
      (
        slot: days.of(bill.brief.day!),
        size: DaySlots.sizeOf(
          yuanOf(Money.fromJson(bill.payload['money'])),
          flat: widget.hideAmounts,
        ),
        strong: strong,
      ),
  ];

  /// 导入页还没选文件时顶上画的：账本里已有的账。
  Widget? get _known {
    final bills = [
      for (final bill in widget.ledger?.bills ?? const <LedgerEntity>[])
        if (bill.brief.day != null) bill,
    ]..sort((a, b) => b.brief.day!.compareTo(a.brief.day!));
    final days = _daysOf(bills);
    return days == null
        ? null
        : FtStems(
            slots: days.slots,
            ticks: days.ticks,
            label: '账本里已有的账',
            stems: _stemsOf(bills, days, strong: false),
          );
  }

  /// “全部”和最近两个月，月份写明是几月。
  static List<(String, String?, String?)> get _quick {
    final now = DateTime.now();
    (String, String?, String?) month(int back) {
      final first = DateTime.utc(now.year, now.month - back);
      return (
        '${first.month}月',
        _day(first),
        _day(DateTime.utc(first.year, first.month + 1, 0)),
      );
    }

    return [('全部', null, null), month(0), month(1), month(2)];
  }

  Future<void> _pickDay({required bool first}) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse((first ? _from : _to) ?? '') ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked == null || !mounted) return;
    final day = _day(DateTime.utc(picked.year, picked.month, picked.day));
    setState(() {
      if (first) {
        _from = day;
        if (_to != null && _to!.compareTo(day) < 0) _to = day;
      } else {
        _to = day;
        if (_from != null && _from!.compareTo(day) > 0) _from = day;
      }
    });
  }

  Widget _exports() {
    final bills = _exportable;
    final days = _daysOf(bills);
    bool inside(LedgerEntity bill) =>
        (_from == null || bill.brief.day!.compareTo(_from!) >= 0) &&
        (_to == null || bill.brief.day!.compareTo(_to!) <= 0);
    final chosen = bills.where(inside).toList();
    final waiting = widget.ledger == null
        ? 0
        : widget.ledger!.bills
              .where(
                (bill) => bill.pending && _exportScopes.contains(bill.scopeId),
              )
              .length;
    final quick = _quick;
    final first = _from ?? bills.lastOrNull?.brief.day;
    final last = _to ?? _today;
    return FtTopPage(
      title: '导出',
      listKey: const Key('export-page'),
      actions: [_other()],
      figure: days == null
          ? const FtTopFigure(lead: '把账带走', text: '存成文件，备份或搬去别处')
          : FtTopFigure(
              lead: '带走',
              value: '${chosen.length}',
              unit: '笔',
              text:
                  '${first == null || first.compareTo(last) > 0 ? '' : '${stageDateRange(first, last)}，'}拖两头可以改',
            ),
      picture: days == null
          ? null
          : FtStems(
              slots: days.slots,
              ticks: days.ticks,
              label: '导出哪一段日子',
              describe: (from, to) =>
                  stageDateRange(days.from(from), days.to(to)),
              stems: _stemsOf(bills, days, strong: true),
              range: (
                _from == null ? 0 : days.of(_from!),
                _to == null ? days.slots - 1 : days.of(_to!),
              ),
              onRange: (from, to) {
                if (_busy) return;
                setState(() {
                  _from = from == 0 ? null : days.from(from);
                  _to = to == days.slots - 1 ? null : days.to(to);
                });
              },
            ),
      options: FtOptions<String>(
        options: [for (final (name, _, _) in quick) FtOption(name, name)],
        selected: quick
            .where((item) => item.$2 == _from && item.$3 == _to)
            .firstOrNull
            ?.$1,
        onSelected: _busy
            ? null
            : (name) => setState(() {
                final item = quick.firstWhere((item) => item.$1 == name);
                _from = item.$2;
                _to = item.$3;
              }),
      ),
      bottom: FtActionBar(
        button: FtButton(
          chosen.isEmpty ? '导出并保存' : '导出 ${chosen.length} 笔',
          key: const Key('export-save'),
          expand: true,
          busy: _busy,
          onPressed: _export,
        ),
      ),
      children: [
        ?_said(),
        FtSplit(
          columns: [
            [
              FtBlock(
                '存成什么样',
                children: [
                  FtOptionItem<String>(
                    title: '文件',
                    value: _format,
                    options: const [
                      FtOption('json', 'JSON'),
                      FtOption('xlsx', 'Excel'),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                            _format = value;
                            if (_format == 'json') _embedded = false;
                          }),
                  ),
                  FtOptionItem<String>(
                    title: '顺序',
                    value: _order,
                    options: const [
                      FtOption('date_asc', '从早到晚'),
                      FtOption('date_desc', '从晚到早'),
                    ],
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _order = value),
                  ),
                  if (_viewLease != null)
                    FtSwitchItem(
                      title: '带上账户',
                      subtitle: '你自己的资金账户',
                      value: _exportScopes.contains(_viewLease!.space.userId),
                      onChanged: _busy
                          ? null
                          : (value) =>
                                _toggleScope(_viewLease!.space.userId, value),
                    ),
                  FtSwitchItem(
                    title: '带上账本、分类和标签设置',
                    value: _includeConfiguration,
                    onChanged: _busy
                        ? null
                        : (value) =>
                              setState(() => _includeConfiguration = value),
                  ),
                  if (_format == 'xlsx')
                    FtSwitchItem(
                      title: '图片放进表格里',
                      subtitle: '不放时留着图片链接，打开需要登录',
                      value: _embedded,
                      onChanged: _busy
                          ? null
                          : (value) => setState(() => _embedded = value),
                    ),
                  const StageSay('两种文件都是完整的原始数据，用来备份或再导入流迹。'),
                ],
              ),
            ],
            [
              FtBlock(
                '哪些账本',
                children: [
                  for (final book in _catalog?.books ?? <DataToolsBookOption>[])
                    FtSwitchItem(
                      title: book.name,
                      value: _exportScopes.contains(book.id),
                      onChanged: _busy
                          ? null
                          : (value) => _toggleScope(book.id, value),
                    ),
                ],
              ),
              FtBlock(
                '哪几天',
                children: [
                  FtListItem(
                    key: const Key('export-from'),
                    title: '从',
                    value: _from == null
                        ? '最早一笔'
                        : stageDateRange(_from, _from),
                    onTap: _busy ? null : () => _pickDay(first: true),
                  ),
                  FtListItem(
                    key: const Key('export-to'),
                    title: '到',
                    value: _to == null ? '最近一笔' : stageDateRange(_to, _to),
                    onTap: _busy ? null : () => _pickDay(first: false),
                  ),
                ],
              ),
              if (widget.ledger case final view? when chosen.isNotEmpty)
                FtBlock(
                  '会带走这些账',
                  note: chosen.length > _peek ? '最近的 $_peek 笔' : null,
                  children: [
                    for (final bill in chosen.take(_peek))
                      BillLine(
                        view: view,
                        bill: bill,
                        preferences: widget.preferences,
                        currency:
                            view.find('book', bill.scopeId)?.payload['currency']
                                as String? ??
                            'CNY',
                        dense: FlowLayout.isWide(context),
                      ),
                  ],
                ),
            ],
          ],
        ),
        if (waiting > 0) FtFoot('还有 $waiting 笔没同步，这次带不走。先去同步，再来导出。'),
      ],
    );
  }

  static const _peek = 6;

  // ---------- 页面 ----------

  /// 蓝底上的“导出”或“导入”，去另一页；两页各自记着做到哪儿了。
  Widget _other() => TextButton(
    key: const Key('data-tools-other'),
    onPressed: () => setState(() => _tab = 1 - _tab),
    style: TextButton.styleFrom(
      foregroundColor: context.ft.onTop,
      minimumSize: const Size(44, 40),
      padding: const EdgeInsets.symmetric(horizontal: FlowSpace.x2),
    ),
    child: Text(_tab == 0 ? '导出' : '导入'),
  );

  Widget? _said() => _message == null
      ? null
      : FtBanner(
          key: const Key('data-tools-message'),
          message: _message!,
          onClose: () => setState(() => _message = null),
        );

  @override
  Widget build(BuildContext context) {
    if (_catalog == null) {
      return FtTopPage(
        title: _tab == 0 ? '导入' : '导出',
        figure: _tab == 0
            ? const FtTopFigure(lead: '从钱迹搬过来', text: '先给你看一遍，点了导入才会改账本')
            : const FtTopFigure(lead: '把账带走', text: '存成文件，备份或搬去别处'),
        children: [
          ?_said(),
          if (_busy)
            const LinearProgressIndicator(minHeight: 2)
          else
            FtEmpty(
              title: '还没连上服务器',
              message: '导入和导出都要联网。连上后再试一次。',
              action: '再试一次',
              onAction: _load,
            ),
        ],
      );
    }
    return IndexedStack(
      index: _tab,
      children: [
        _hasStages
            ? _stageImport()
            : FtTopPage(
                title: '导入',
                maxWidth: FlowLayout.readable,
                actions: [_other()],
                figure: const FtTopFigure(
                  lead: '从文件导入',
                  text: '这台服务器版本较旧，一次最多 50 笔',
                ),
                picture: _known,
                children: [
                  if (_busy) const LinearProgressIndicator(minHeight: 2),
                  ?_said(),
                  ..._legacyImport(),
                ],
              ),
        _exports(),
      ],
    );
  }
}

String _entityLabel(String type) => switch (type) {
  'book' => '账本',
  'account' => '账户',
  'category' => '分类',
  'tag' => '标签',
  'budget' => '预算',
  _ => '记录',
};
String _billLabel(Object? type) => switch (type) {
  'expense' => '支出',
  'income' => '收入',
  'transfer' => '转账',
  'credit_repayment' => '信用卡还款',
  'loan_borrow' => '借入',
  'loan_lend' => '借出',
  'loan_collect' => '收债',
  'loan_repay' => '还债',
  'refund' => '退款',
  'reimbursement' => '报销入账',
  'balance_adjustment' => '余额调整',
  _ => '账单',
};
