import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/network/api_failure.dart';
import '../../core/money/money.dart';
import '../../data/data_tools/data_tools_models.dart';
import '../../data/data_tools/stage_import_coordinator.dart';
import '../../data/data_tools/stage_import_commands.dart';
import '../../data/data_tools/stage_import_draft.dart';
import '../../data/data_tools/stage_import_lease.dart';
import '../../data/data_tools/stage_import_jobs.dart';
import '../../data/data_tools/stage_import_models.dart';
import '../../data/data_tools/stage_import_mutation_models.dart';
import '../../data/data_tools/stage_import_requirements.dart';
import '../../data/data_tools/stage_import_source_books.dart';
import '../../data/data_tools/stage_import_store.dart';
import 'import_error_labels.dart';

final class StageImportDestination {
  const StageImportDestination({
    required this.id,
    required this.name,
    required this.timezone,
    required this.currency,
    required this.currencyScale,
  });
  final String id, name, timezone, currency;
  final int currencyScale;
}

final class StageImportResourceOption {
  const StageImportResourceOption({
    required this.id,
    required this.name,
    required this.kind,
    required this.scopeId,
    this.categoryKind,
  });
  final String id, name, kind, scopeId;
  final String? categoryKind;
}

/// The source is committed before uploading. The panel displays actual stage
/// and job metadata; a parse result never implies a financial import succeeded.
class StageImportPanel extends StatefulWidget {
  const StageImportPanel({
    super.key,
    required this.store,
    required this.captureLease,
    required this.authority,
    required this.authorityKey,
    this.chooseFile,
    this.destinations = const [],
    this.resources = const [],
    this.refreshProjection,
    this.uploadImage,
    this.chooseImage,
  });
  final StageImportStore store;
  final FutureOr<StageImportLease> Function() captureLease;
  final Listenable authority;
  final String? Function() authorityKey;
  final Future<XFile?> Function()? chooseFile;
  final List<StageImportDestination> destinations;
  final List<StageImportResourceOption> resources;
  final StageProjectionRefresh? refreshProjection;
  final Future<String> Function(StageImportLease, Uint8List, String)?
  uploadImage;
  final Future<XFile?> Function()? chooseImage;
  @override
  State<StageImportPanel> createState() => StageImportPanelState();
}

class StageImportPanelState extends State<StageImportPanel> {
  late final StageImportCoordinator _coordinator = StageImportCoordinator(
    widget.store,
  );
  late final StageImportCommands _commands = StageImportCommands(
    widget.store,
    refreshProjection:
        widget.refreshProjection ??
        (_) async {
          throw const ApiFailure(
            'stage_projection_unavailable',
            '资料同步尚未就绪，服务器回执已保留，请稍后刷新。',
          );
        },
  );
  ImportFileKind _format = ImportFileKind.qianjiCsv;
  List<StageImportRecord> _records = [];
  StageImportRecord? _selected;
  StageImportRequirementsReader? _reader;
  StageImportRequirementsPage? _requirements;
  final _requirementPages = <StageImportRequirementsPage>[];
  int _reviewPage = 0;
  StageImportMappingDraft? _draft;
  StageImportSourceBooksReader? _sourceBooksReader;
  StageImportSourceBooksPage? _sourceBooksPage;
  StageImportRowsPage? _previewPage;
  StageImportJobs? _jobs;
  int _previewPosition = 0;
  final _imageBooks = <String, String>{};
  String? _userScope;
  String? _message, _authorityKey;
  String? _destinationId;
  bool _busy = false, _supported = false;
  Future<void>? _initialLoad;
  Timer? _pollTimer;
  final _autoMatchAttempts = <String>{};
  int _generation = 0;

  Future<bool> prepareForUpdate() async =>
      !_busy && !widget.store.busy && !_hasPendingImageBook;

  String? _savedImageBook(StageImportRequirement item) {
    final proofs = _draft?.value['images'];
    final proof = proofs == null
        ? null
        : dataToolsObject(proofs)[stageRequirementKey(item)];
    return proof == null
        ? null
        : dataToolsObject(proof)['target_book_id'] as String?;
  }

  bool get _hasPendingImageBook => _imageBooks.entries.any((entry) {
    final proofs = _draft?.value['images'];
    final proof = proofs == null ? null : dataToolsObject(proofs)[entry.key];
    return proof == null ||
        dataToolsObject(proof)['target_book_id'] != entry.value;
  });

  void _clearDetail() {
    _reader = null;
    _requirements = null;
    _requirementPages.clear();
    _reviewPage = 0;
    _draft = null;
    _sourceBooksReader = null;
    _sourceBooksPage = null;
    _previewPage = null;
    _previewPosition = 0;
    _jobs = null;
    _imageBooks.clear();
  }

  @override
  void initState() {
    super.initState();
    _authorityKey = widget.authorityKey();
    _destinationId = widget.destinations.firstOrNull?.id;
    widget.authority.addListener(_authorityChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initialLoad = _load();
    });
  }

  @override
  void didUpdateWidget(covariant StageImportPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.destinations.any((item) => item.id == _destinationId)) {
      _destinationId = widget.destinations.firstOrNull?.id;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    widget.authority.removeListener(_authorityChanged);
    super.dispose();
  }

  void _authorityChanged() {
    final key = widget.authorityKey();
    if (key == _authorityKey || !mounted) {
      return;
    }
    _generation++;
    _pollTimer?.cancel();
    _pollTimer = null;
    setState(() {
      _authorityKey = key;
      _records = [];
      _selected = null;
      _clearDetail();
      _autoMatchAttempts.clear();
      _message = '账号或资料空间已变化。原始文件仍保留在原资料空间。';
      _supported = false;
    });
  }

  Future<void> _run(Future<void> Function(StageImportLease) action) async {
    if (_busy) {
      return;
    }
    final generation = _generation;
    setState(() {
      _busy = true;
      _message = null;
    });
    StageImportLease? lease;
    try {
      lease = await widget.captureLease();
      lease.check();
      if (mounted && generation == _generation) {
        setState(() {
          _supported = lease!.supportsStages;
          _userScope = lease.data.space.userId;
        });
      }
      await action(lease);
    } catch (error) {
      if (mounted &&
          generation == _generation &&
          (lease == null || lease.data.isCurrent())) {
        setState(() {
          _message = error is ApiFailure
              ? importFailureDescription(error)
              : error is FormatException
              ? '文件或回执未通过校验，请保留原件并重新核对。'
              : '操作未完成。已保存的原始文件与上传位置仍保留，可再次继续。';
        });
      }
    } finally {
      if (mounted &&
          generation == _generation &&
          lease != null &&
          lease.data.isCurrent()) {
        try {
          await _showRecords(lease);
        } catch (_) {
          // Preserve the original action message; a local read failure never
          // turns a confirmed remote operation into a fabricated success.
        }
      }
      if (mounted) {
        setState(() {
          _busy = false;
        });
        _syncPolling();
      }
    }
  }

  bool get _needsPolling {
    final status = _selected?.remote?.status;
    return _selected?.batchId != null &&
        (const {
              'uploaded',
              'parsing',
              'previewing',
              'applying',
              'undoing',
            }.contains(status) ||
            _jobs?.active == true);
  }

  void _syncPolling() {
    if (!mounted || !_needsPolling) {
      _pollTimer?.cancel();
      _pollTimer = null;
      return;
    }
    _pollTimer ??= Timer.periodic(const Duration(seconds: 2), (_) {
      if (!mounted || _busy || !_needsPolling) {
        _syncPolling();
        return;
      }
      _refresh(automatic: true);
    });
  }

  Future<void> _showRecords(StageImportLease lease, {String? selectId}) async {
    final rows = await widget.store.list(lease.data.space);
    lease.check();
    if (!mounted) {
      return;
    }
    setState(() {
      _records = rows;
      final id = selectId ?? _selected?.stageId;
      _selected =
          rows.where((row) => row.stageId == id).firstOrNull ??
          rows.where((row) => !row.localReleased).firstOrNull ??
          rows.firstOrNull;
    });
  }

  Future<void> _load() => _run((lease) async {
    await _showRecords(lease);
    if (_selected?.batchId != null) {
      await _refreshWithLease(lease);
    } else {
      await _maybeAutoMatch(lease);
    }
  });

  /// Reuses a file already selected in the small-import view. Only the existing
  /// durable stage writer receives the bytes; this never uploads or applies.
  Future<bool> stageSource({
    required Uint8List bytes,
    required String fileName,
    required ImportFileKind format,
    String? destinationId,
    bool uploadImmediately = false,
  }) async {
    await _initialLoad;
    if (!mounted) return false;
    var saved = false;
    await _run((lease) async {
      if (format.isQianji &&
          !widget.destinations.any((item) => item.id == destinationId)) {
        throw const ApiFailure(
          'stage_destination_required',
          '请先选择目标账本，再保存钱迹原件。',
        );
      }
      setState(() {
        _format = format;
        if (destinationId != null) _destinationId = destinationId;
      });
      await _saveSource(lease, bytes, fileName);
      saved = true;
      if (uploadImmediately) await _uploadWithLease(lease);
    });
    return saved;
  }

  Future<void> _choose() => _run((lease) async {
    final destination = widget.destinations
        .where((item) => item.id == _destinationId)
        .firstOrNull;
    if (_format.isQianji && destination == null) {
      throw const ApiFailure('stage_destination_required', '请先选择目标账本，再保存钱迹原件。');
    }
    final file =
        await (widget.chooseFile?.call() ??
            openFile(
              acceptedTypeGroups: const [
                XTypeGroup(label: '账单数据', extensions: ['csv', 'xlsx', 'json']),
              ],
            ));
    lease.check();
    if (file == null) {
      return;
    }
    final length = await file.length();
    if (length < 1 || length > stageImportSourceLimit) {
      throw const ApiFailure('stage_file_too_large', '请选择不超过50MiB的非空数据文件。');
    }
    final bytes = await file.readAsBytes();
    lease.check();
    if (bytes.length != length) {
      throw const FormatException('选择期间文件已变化。');
    }
    // File extensions determine the selected Qianji container, matching the
    // ordinary picker without changing an explicitly chosen FlowTrace format.
    if (file.name.toLowerCase().endsWith('.json')) {
      setState(() => _format = ImportFileKind.flowtraceJson);
    } else if (_format.isQianji) {
      setState(() {
        if (file.name.toLowerCase().endsWith('.xlsx')) {
          _format = ImportFileKind.qianjiXlsx;
        } else if (file.name.toLowerCase().endsWith('.csv')) {
          _format = ImportFileKind.qianjiCsv;
        }
      });
    }
    await _saveSource(lease, bytes, file.name);
    await _uploadWithLease(lease);
  });

  Future<void> _saveSource(
    StageImportLease lease,
    Uint8List bytes,
    String fileName,
  ) async {
    lease.check();
    if (bytes.isEmpty || bytes.length > stageImportSourceLimit) {
      throw const ApiFailure('stage_file_too_large', '请选择不超过50MiB的非空数据文件。');
    }
    final destination = widget.destinations
        .where((item) => item.id == _destinationId)
        .firstOrNull;
    if (_format.isQianji && destination == null) {
      throw const ApiFailure('stage_destination_required', '请先选择目标账本，再保存钱迹原件。');
    }
    final digest = sha256.convert(bytes).toString();
    final existing = (await widget.store.list(lease.data.space)).where((row) {
      final template = dataToolsObject(
        row.createBody['mapping'],
      )['template_mapping'];
      return row.stored.sourceSha256 == digest &&
          row.stored.format == _format.wire &&
          !row.localReleased &&
          row.remote?.sourceReleased != true &&
          !{'cancelled', 'expired', 'undone'}.contains(row.remote?.status) &&
          (!_format.isQianji ||
              template != null &&
                  dataToolsObject(template)['scope_id'] == destination!.id);
    }).firstOrNull;
    final saved =
        existing ??
        await widget.store.stage(
          lease,
          bytes: bytes,
          format: _format,
          fileName: fileName,
          mapping: _format.isQianji
              ? {
                  'template_mapping': {
                    'scope_id': destination!.id,
                    'timezone': destination.timezone,
                    'currency': destination.currency,
                    'currency_scale': destination.currencyScale,
                  },
                }
              : const {},
        );
    await _showRecords(lease, selectId: saved.stageId);
    if (mounted && lease.data.isCurrent()) {
      setState(() {
        _clearDetail();
        _message = existing == null ? '文件已保存，正在准备读取账单。' : '已找到这个文件上次的进度，将继续处理。';
      });
    }
  }

  Future<void> _upload() => _run(_uploadWithLease);

  Future<void> _uploadWithLease(StageImportLease lease) async {
    final id = _selected!.stageId;
    if (_selected!.remote == null || _selected!.remote?.status == 'uploading') {
      await _coordinator.uploadAndSeal(lease, id);
    } else {
      await _commands.refresh(lease, id);
    }
    await _showRecords(lease, selectId: id);
    await _maybeAutoMatch(lease);
    if (_selected?.remote?.status == 'ready' && _previewPage == null) {
      await _previewRowsWithLease(lease);
    }
  }

  Future<void> _refresh({bool automatic = false}) => _run(_refreshWithLease);

  Future<void> _refreshWithLease(StageImportLease lease) async {
    final previous = _selected!, id = previous.stageId;
    await _commands.refresh(lease, id);
    await _showRecords(lease, selectId: id);
    final jobs = await _commands.jobs(lease, id);
    if (mounted) {
      setState(() {
        if (_selected!.version != previous.version ||
            _selected!.remote?.body['requirements_hash'] !=
                previous.remote?.body['requirements_hash']) {
          _clearDetail();
        }
        _jobs = jobs;
      });
    }
    await _maybeAutoMatch(lease);
    if (_selected?.remote?.status == 'ready' && _previewPage == null) {
      await _previewRowsWithLease(lease);
    }
  }

  String? _sameNameTarget(StageImportRequirement item) {
    if (item.sourceKind == 'identifier') {
      final matches = widget.resources
          .where(
            (option) =>
                option.id == item.sourceKey &&
                (item.resourceType == null || option.kind == item.resourceType),
          )
          .toList();
      return matches.length == 1 ? matches.single.id : null;
    }
    if (item.sourceKind != 'name' || item.kind == 'image') return null;
    final source = item.sourceKey.trim();
    final names = <String>{source};
    final separator = source.lastIndexOf(' · ');
    if (separator > 0) names.add(source.substring(separator + 3).trim());
    final matches = _options(
      item,
    ).entries.where((entry) => names.contains(entry.value.trim())).toList();
    return matches.length == 1 ? matches.single.key : null;
  }

  StageImportMappingDraft _draftFor(
    StageImportRecord record,
    StageImportRequirementsReader reader,
  ) {
    var draft = _draft ?? record.mappingDraft;
    if (draft == null || !draft.matches(record.version, reader.hash)) {
      final previous = record.mappingDraft;
      final mapping =
          previous != null &&
              previous.desiredHash == record.remote?.body['mapping_hash']
          ? previous.mapping
          : dataToolsObject(record.createBody['mapping']);
      draft = StageImportMappingDraft.create(
        version: record.version,
        requirementsHash: reader.hash,
        mapping: mapping,
      );
      if (previous != null &&
          previous.desiredHash == record.remote?.body['mapping_hash']) {
        draft = StageImportMappingDraft.parse({
          ...draft.body,
          'choices': previous.choices,
          if (previous.body['images'] != null)
            'images': previous.body['images'],
        });
      }
    }
    return draft;
  }

  Future<void> _maybeAutoMatch(StageImportLease lease) async {
    final selected = _selected;
    final remote = selected?.remote;
    final count = remote?.body['requirements_count'];
    if (selected == null ||
        remote == null ||
        remote.status != 'parsed' ||
        count is! int ||
        count < 0 ||
        remote.body['requirements_version'] != selected.version ||
        remote.sourceReleased) {
      return;
    }
    final key = '${selected.stageId}:${selected.version}';
    if (!_autoMatchAttempts.add(key)) return;
    try {
      await _autoMatchWithLease(lease, automatic: true);
    } catch (_) {
      _autoMatchAttempts.remove(key);
      rethrow;
    }
  }

  Future<void> _autoMatch() =>
      _run((lease) => _autoMatchWithLease(lease, automatic: false));

  Future<void> _autoMatchWithLease(
    StageImportLease lease, {
    required bool automatic,
  }) async {
    final selected = _selected;
    if (selected == null) return;
    final record = await widget.store.require(lease, selected.stageId);
    final reader =
        _reader ?? StageImportRequirementsReader(widget.store, record);
    var draft = _draftFor(record, reader);
    var page = _requirements;
    final alreadyRead = reader.complete;
    var matched = 0;
    var unresolved = reader.complete
        ? (reader.count - draft.choiceCount).clamp(0, reader.count)
        : 0;
    if (mounted) {
      setState(() {
        _draft = draft;
      });
    }
    while (!reader.complete) {
      page = await reader.next(lease);
      _requirementPages.add(page);
      for (final item in page.items) {
        if (draft.choice(item) != null) continue;
        final target = _sameNameTarget(item);
        if (target == null) {
          unresolved++;
          continue;
        }
        draft = draft.withChoice(item, target);
        matched++;
      }
      draft = draft.withPage(page);
    }
    if (alreadyRead) {
      for (final loaded in _requirementPages) {
        for (final item in loaded.items) {
          if (draft.choice(item) != null) continue;
          final target = _sameNameTarget(item);
          if (target != null) {
            draft = draft.withChoice(item, target);
            matched++;
          }
        }
      }
      unresolved = (reader.count - draft.choiceCount).clamp(0, reader.count);
    }
    await widget.store.saveMappingDraft(lease, record.stageId, draft);
    lease.check();
    if (!mounted) return;
    setState(() {
      _reader = reader;
      _requirements = page;
      _reviewPage = _requirementPages.indexWhere(
        (page) => page.items.any((item) => draft.choice(item) == null),
      );
      if (_reviewPage < 0) _reviewPage = 0;
      if (_requirementPages.isNotEmpty) {
        _requirements = _requirementPages[_reviewPage];
      }
      _draft = draft;
    });
    if (unresolved == 0 &&
        reader.complete &&
        reader.count > 0 &&
        record.remote?.body['mapping_hash'] is String &&
        draft.desiredHash != record.remote?.body['mapping_hash']) {
      await _commands.changeMapping(
        lease,
        record.stageId,
        draft.mapping,
        reader,
      );
      await _showRecords(lease, selectId: record.stageId);
      if (mounted) {
        setState(() {
          _clearDetail();
          _message = '已找到对应分类，正在检查账单，请稍候。';
        });
      }
      await _maybeAutoMatch(lease);
    } else if (mounted) {
      setState(() {
        _message = unresolved == 0
            ? '分类已核对，可以检查导入结果了。'
            : '已匹配$matched项，还有$unresolved项需要你选择。请在下方选择流迹中对应的分类或账户。';
      });
    }
  }

  Future<void> _nextRequirements() => _run((lease) async {
    if (_hasPendingImageBook) {
      throw const ApiFailure(
        'stage_image_choice_pending',
        '请先完成原图上传并保存所属账本，或放弃尚未保存的选择。',
      );
    }
    final record = await widget.store.require(lease, _selected!.stageId);
    final reader =
        _reader ?? StageImportRequirementsReader(widget.store, record);
    final page = await reader.next(lease);
    _requirementPages.add(page);
    _reviewPage = _requirementPages.length - 1;
    lease.check();
    var draft = _draft ?? record.mappingDraft;
    if (draft == null || !draft.matches(record.version, reader.hash)) {
      final previous = record.mappingDraft;
      final mapping =
          previous != null &&
              previous.desiredHash == record.remote?.body['mapping_hash']
          ? previous.mapping
          : dataToolsObject(record.createBody['mapping']);
      draft = StageImportMappingDraft.create(
        version: record.version,
        requirementsHash: reader.hash,
        mapping: mapping,
      );
      if (previous != null &&
          previous.desiredHash == record.remote?.body['mapping_hash']) {
        draft = StageImportMappingDraft.parse({
          ...draft.body,
          'choices': previous.choices,
          if (previous.body['images'] != null)
            'images': previous.body['images'],
        });
      }
    }
    draft = draft.withPage(page);
    await widget.store.saveMappingDraft(lease, record.stageId, draft);
    if (!mounted) {
      return;
    }
    setState(() {
      _reader = reader;
      _requirements = page;
      _draft = draft;
    });
  });

  Future<void> _chooseResource(StageImportRequirement item, String target) =>
      _run((lease) async {
        final draft = _draft!.withChoice(item, target);
        await widget.store.saveMappingDraft(lease, _selected!.stageId, draft);
        lease.check();
        if (mounted) {
          setState(() {
            _draft = draft;
          });
        }
      });

  Future<void> _sourceBooks() => _run((lease) async {
    final record = await widget.store.require(lease, _selected!.stageId);
    final reader =
        _sourceBooksReader ??
        StageImportSourceBooksReader(widget.store, record);
    final page = await reader.next(lease);
    lease.check();
    if (mounted) {
      setState(() {
        _sourceBooksReader = reader;
        _sourceBooksPage = page;
      });
    }
  });

  Future<void> _chooseOriginal(StageImportRequirement item) => _run((
    lease,
  ) async {
    final upload = widget.uploadImage;
    if (upload == null) {
      throw const ApiFailure('stage_image_unavailable', '原图上传尚未就绪，请稍后重试。');
    }
    final template = _draft!.mapping['template_mapping'];
    final destination = item.sourceKind == 'name'
        ? dataToolsObject(template)['scope_id'] as String
        : _imageBooks[stageRequirementKey(item)] ?? _savedImageBook(item);
    if (destination == null) {
      throw const ApiFailure('stage_image_book_required', '请先明确选择这张原图所属的账本。');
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
    if (file == null) {
      return;
    }
    final length = await file.length();
    if (length < 1 || length > 10 * 1024 * 1024) {
      throw const ApiFailure('attachment_too_large', '请选择不超过10MiB的原图。');
    }
    final bytes = await file.readAsBytes();
    lease.check();
    final expected = item.attachment;
    final media =
        expected?.mediaType ??
        switch (file.name.toLowerCase().split('.').last) {
          'png' => 'image/png',
          'jpg' || 'jpeg' => 'image/jpeg',
          'webp' => 'image/webp',
          _ => throw const FormatException('图片类型无效。'),
        };
    if (bytes.length != length ||
        expected != null &&
            (expected.sizeBytes != bytes.length ||
                expected.sha256 != sha256.convert(bytes).toString())) {
      throw const ApiFailure('stage_image_mismatch', '所选原图与导出清单不一致，请选择原始图片。');
    }
    final uploaded = dataToolsUuid(await upload(lease, bytes, media));
    lease.check();
    final draft = _draft!.withImageChoice(
      item,
      uploadedId: uploaded,
      targetBookId: destination,
      selectedBytes: bytes,
      mediaType: media,
    );
    await widget.store.saveMappingDraft(lease, _selected!.stageId, draft);
    if (mounted) {
      setState(() {
        _draft = draft;
      });
    }
  });

  bool get _allSelected =>
      !_hasPendingImageBook &&
      _reader?.complete == true &&
      _draft != null &&
      _selected?.stageId == _reader?.record.stageId &&
      _selected?.version == _reader?.record.version &&
      _draft!.matches(
        _selected!.version,
        _selected!.remote?.body['requirements_hash'] as String?,
      ) &&
      _draft!.choiceCount == _reader!.count &&
      (_requirements?.items.every((item) => _draft!.choice(item) != null) ??
          false);

  Future<void> _saveMapping() => _run((lease) async {
    if (!_allSelected) {
      throw const ApiFailure(
        'stage_mapping_incomplete',
        '请完整核对每页资源并完成全部选择，再保存。',
      );
    }
    await _commands.changeMapping(
      lease,
      _selected!.stageId,
      _draft!.mapping,
      _reader!,
    );
    await _showRecords(lease);
    if (mounted) {
      setState(() {
        _clearDetail();
        _message = '选择已保存，正在检查账单。进度会自动更新。';
      });
    }
    await _maybeAutoMatch(lease);
  });

  Future<void> _preview() => _run((lease) async {
    await _commands.requestPreview(lease, _selected!.stageId, _reader!);
    await _showRecords(lease);
    if (mounted) {
      setState(() {
        _previewPage = null;
        _previewPosition = 0;
        _message = '正在检查导入结果，完成后会自动显示。';
      });
    }
    final jobs = await _commands.jobs(lease, _selected!.stageId);
    lease.check();
    if (mounted) setState(() => _jobs = jobs);
    if (_selected?.remote?.status == 'ready') {
      await _previewRowsWithLease(lease);
    }
  });

  Future<void> _previewRows() => _run(_previewRowsWithLease);

  Future<void> _previewRowsWithLease(StageImportLease lease) async {
    final record = await widget.store.require(lease, _selected!.stageId);
    final page = await _commands.rows(
      lease,
      record.stageId,
      version: record.version,
      cursor: _previewPage?.nextCursor,
      after: _previewPosition,
    );
    lease.check();
    if (mounted) {
      setState(() {
        _previewPage = page;
        _previewPosition = page.rows.lastOrNull?.position ?? 0;
      });
    }
  }

  Future<bool> _confirm(String title, String detail, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(detail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action),
            ),
          ],
        ),
      ) ??
      false;

  Future<void> _apply() => _run((lease) async {
    final record = await widget.store.require(lease, _selected!.stageId);
    final jobs = await _commands.jobs(lease, record.stageId);
    if (jobs.active || jobs.forAction('apply') != null) {
      throw const ApiFailure(
        'stage_job_exists',
        '服务器已有导入任务，请刷新查看实际结果；不会重复提交或自动重排。',
      );
    }
    if (await _confirm(
      '确认导入',
      '将“${record.stored.fileName}”的${record.remote!.rowCount}行作为一个批次处理。'
          '服务器会再次核对资源、权限和预览；成功后同步最新资料。',
      '确认导入整个批次',
    )) {
      await _commands.apply(
        lease,
        record.stageId,
        version: record.version,
        previewHash: record.remote!.previewHash!,
      );
      await _showRecords(lease);
    }
  });
  Future<void> _undo() => _run((lease) async {
    final record = await widget.store.require(lease, _selected!.stageId);
    final jobs = await _commands.jobs(lease, record.stageId);
    if (jobs.active || jobs.forAction('undo') != null) {
      throw const ApiFailure(
        'stage_job_exists',
        '服务器已有撤销任务，请刷新查看实际结果；不会重复提交或自动重排。',
      );
    }
    if (await _confirm(
      '确认撤销',
      '撤销“${record.stored.fileName}”的这次正式导入。'
          '已有后续修改或新引用时，服务器会拒绝整个撤销。',
      '确认撤销这个批次',
    )) {
      await _commands.undo(
        lease,
        record.stageId,
        version: record.version,
        batchId: record.batchId!,
      );
      await _showRecords(lease);
    }
  });
  Future<void> _releaseServer() => _run((lease) async {
    final record = await widget.store.require(lease, _selected!.stageId);
    if (await _confirm(
      '释放服务器原件',
      '删除“${record.stored.fileName}”在服务器的原始文件与解析清单。'
          '正式账目和撤销记录保留。本机原件暂时保留。',
      '确认释放服务器原件',
    )) {
      await _commands.releaseSource(lease, record.stageId);
      await _showRecords(lease);
    }
  });
  Future<void> _releaseLocal() => _run((lease) async {
    if (await _confirm(
      '释放本机原件',
      '删除当前资料空间内这份本机原始文件副本。'
          '正式账目、操作记录和已有独立恢复备份保留。',
      '确认释放本机副本',
    )) {
      await widget.store.releaseLocalSource(lease, _selected!.stageId);
      await _showRecords(lease);
    }
  });
  Future<void> _reauthorize() => _run((lease) async {
    final plan = await _commands.inspectReauthorization(
      lease,
      _selected!.stageId,
    );
    if (plan.metadata.status == 'cancelled' ||
        plan.metadata.expired &&
            !{'applied', 'undoing', 'undone'}.contains(plan.metadata.status)) {
      throw const ApiFailure(
        'stage_reauthorization_unavailable',
        '这份暂存已取消或过期。原文件保持，可明确放弃暂存并释放副本；正式导入不会重做。',
      );
    }
    if (await _confirm(
      '重新授权继续处理',
      '已核对服务器原件与本机“${plan.record.stored.fileName}”一致。'
          '使用当前登录继续处理，原资源预览将重新核对；原正式导入不会重复执行。',
      '明确重新授权',
    )) {
      await _commands.confirmReauthorization(lease, plan);
      await _showRecords(lease);
      if (mounted) {
        setState(() {
          _clearDetail();
          _message = '已续接当前登录，请刷新状态后重新核对资源或正式撤销。';
        });
      }
    }
  });

  Future<void> _discard() => _run((lease) async {
    final plan = await _commands.inspectReauthorization(
      lease,
      _selected!.stageId,
    );
    if (await _confirm(
      '放弃这次暂存',
      '将“${plan.record.stored.fileName}”未正式导入的服务器暂存与本机原件副本删除。'
          '原始选择和操作记录、已有独立恢复备份保留。正式处理中或已发布的批次不能执行此操作。',
      '确认放弃并释放两处原件',
    )) {
      await _commands.discard(lease, plan);
      await _showRecords(lease);
      if (mounted) {
        setState(() {
          _clearDetail();
          _message = '已确认取消暂存并释放本机原件；原登录绑定与操作历史保持。';
        });
      }
    }
  });

  Map<String, String> _options(StageImportRequirement item) {
    final result = <String, String>{};
    if (item.kind == 'scope') {
      if (item.resourceType == 'user' && _userScope != null) {
        result[_userScope!] = '当前个人范围';
      } else if (item.resourceType == 'book') {
        for (final book in widget.destinations) {
          result[book.id] = book.name;
        }
      }
    } else {
      final kind = item.sourceKind == 'name' ? item.kind : item.resourceType;
      final template = _draft?.mapping['template_mapping'];
      final targetScope = template == null
          ? null
          : dataToolsObject(template)['scope_id'];
      for (final option in widget.resources) {
        if (option.kind != kind) {
          continue;
        }
        if (kind == 'category' && item.sourceKind == 'name') {
          final expected = item.sourceKey.startsWith('收入 · ')
              ? 'income'
              : item.sourceKey.startsWith('支出 · ')
              ? 'expense'
              : null;
          if (expected != null &&
              option.categoryKind != null &&
              option.categoryKind != expected) {
            continue;
          }
        }
        if (item.sourceKind == 'name' &&
            option.scopeId != targetScope &&
            !(kind == 'account' && option.scopeId == _userScope)) {
          continue;
        }
        result[option.id] = option.name;
      }
    }
    return result;
  }

  Widget _resourceField(StageImportRequirement item) {
    if (item.kind == 'image') {
      return _imageField(item);
    }
    final options = _options(item);
    final selected = _draft?.choice(item);
    final label = item.sourceKind == 'name'
        ? '${_kindLabel(item.kind)}：${item.sourceKey}'
        : '${_kindLabel(item.resourceType ?? item.kind)} · 原文件第${item.firstLine}行';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: DropdownButtonFormField<String>(
        key: ValueKey('${stageRequirementKey(item)}:$selected'),
        initialValue: options.containsKey(selected) ? selected : null,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: label,
          helperText: options.isEmpty
              ? '这个账本还没有可用的${_kindLabel(item.kind)}。请先到设置中添加，再返回刷新。'
              : selected == null
              ? '请选择流迹中对应的${_kindLabel(item.kind)}'
              : '已选择，会记住这次选择',
          helperMaxLines: 3,
        ),
        items: [
          for (final entry in options.entries)
            DropdownMenuItem(value: entry.key, child: Text(entry.value)),
        ],
        onChanged: _busy
            ? null
            : (value) {
                if (value != null) _chooseResource(item, value);
              },
      ),
    );
  }

  Widget _imageField(StageImportRequirement item) {
    final chosen = _draft?.choice(item);
    final targets = <String, String>{
      for (final book in widget.destinations) book.id: '现有账本：${book.name}',
      for (final book in _sourceBooksPage?.items ?? <StageImportSourceBook>[])
        book.sourceId: '原文件账本：${book.name}',
    };
    final previousBook = _savedImageBook(item);
    final selectedBook = _imageBooks[stageRequirementKey(item)] ?? previousBook;
    if (selectedBook != null && !targets.containsKey(selectedBook)) {
      targets[selectedBook] = '上次选择的原文件账本（可重新核对）';
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              item.sourceKind == 'name'
                  ? '原图：${item.sourceKey}'
                  : '原图 · 原文件第${item.firstLine}行',
            ),
            Text(
              item.attachment == null
                  ? '没有原图校验清单，请本人选择对应图片；不会自动访问原链接。'
                  : '将核对所选原图的内容、大小和格式。',
            ),
            if (item.sourceKind == 'identifier')
              DropdownButtonFormField<String>(
                key: ValueKey(
                  'image-book:${stageRequirementKey(item)}:$selectedBook',
                ),
                initialValue: selectedBook,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '明确选择这张原图所属的账本'),
                items: [
                  for (final entry in targets.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: _busy
                    ? null
                    : (value) {
                        if (value != null) {
                          setState(() {
                            _imageBooks[stageRequirementKey(item)] = value;
                          });
                        }
                      },
              ),
            if (item.sourceKind == 'identifier')
              Wrap(
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: _busy || _sourceBooksReader?.complete == true
                        ? null
                        : _sourceBooks,
                    child: Text(
                      _sourceBooksReader == null ? '读取原文件内账本' : '下一页原文件账本',
                    ),
                  ),
                ],
              ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _chooseOriginal(item),
              icon: const Icon(Icons.image),
              label: Text(chosen == null ? '选择并上传原图' : '重新选择原图'),
            ),
            if (chosen != null) const Text('原图已上传并保存选择。修改所属账本后，请重新选择原图完成保存。'),
            if (_imageBooks.containsKey(stageRequirementKey(item)))
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _imageBooks.remove(stageRequirementKey(item));
                      }),
                child: const Text('放弃尚未保存的所属账本选择'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _previewRow(StageImportPreviewRow item) {
    final row = item.row;
    final amount = row?.entityType == 'bill'
        ? Money.fromJson(row!.payload['money'], positive: true)
        : null;
    return ListTile(
      title: Text(
        '原文件第${item.sourceLine}行 · ${switch (item.status) {
          'new' => '待新增',
          'duplicate' => '已有相同来源',
          'parsed' => '等待预览',
          'invalid' => '需要处理',
          _ => '来源需要核对',
        }}',
      ),
      subtitle: Text(
        item.errors.isNotEmpty
            ? item.errors.map(importErrorDescription).join('\n')
            : row == null
            ? '请核对原文件。'
            : row.entityType == 'bill'
            ? '${row.payload['business_date']} · ${_billLabel(row.payload['bill_type'])}'
            : '${_kindLabel(row.entityType)}${row.payload['name'] == null ? '' : '：${row.payload['name']}'}',
      ),
      trailing: amount == null
          ? null
          : Text('${amount.currency} ${amount.display()}'),
    );
  }

  Widget _surface(List<Widget> children) => Card(
    margin: const EdgeInsets.only(bottom: 16),
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  int get _step {
    final status = _selected?.remote?.status;
    if ({
      'ready',
      'applying',
      'applied',
      'undoing',
      'undone',
    }.contains(status)) {
      return 2;
    }
    return status == 'parsed' || status == 'previewing' ? 1 : 0;
  }

  Widget _steps() => Row(
    children: [
      for (var i = 0; i < 3; i++) ...[
        if (i > 0) const Expanded(child: Divider(indent: 8, endIndent: 8)),
        Column(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: i <= _step
                  ? Theme.of(context).colorScheme.primaryContainer
                  : Theme.of(context).colorScheme.surfaceContainerHighest,
              child: i < _step
                  ? const Icon(Icons.check, size: 18)
                  : Text('${i + 1}', style: const TextStyle(fontSize: 13)),
            ),
            const SizedBox(height: 6),
            Text(
              ['选择文件', '核对分类', '确认导入'][i],
              style: TextStyle(
                fontWeight: i == _step ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
      ],
    ],
  );

  String get _guidance {
    final remote = _selected?.remote;
    if (remote == null) return '文件已保存在本机。点击下方按钮继续读取，稍后会让你确认。';
    return switch (remote.status) {
      'uploading' => '正在上传文件，完成后会自动读取账单。',
      'uploaded' || 'parsing' => '正在读取账单，请稍候。进度会自动更新。',
      'parsed' =>
        _allSelected
            ? remote.errorCount == 0
                  ? '分类已核对。下一步检查账单，确认前不会写入账本。'
                  : '选择已完成，点击下方按钮检查账单。'
            : '账单已读取。请把下方的钱迹分类对应到流迹分类，同一分类只需选择一次。',
      'previewing' => '正在检查重复账单、金额和退款关联，请稍候。',
      'ready' => '检查已完成。请核对下方账单，确认后才会加入账本。',
      'applying' => '正在导入，请稍候。请勿重复提交。',
      'applied' =>
        _selected!.state['projection_version'] == _selected!.version
            ? '导入完成，账本已更新。'
            : '导入已完成，账本同步尚未完成。请刷新重试。',
      'undoing' => '正在撤销本次导入，请稍候。',
      'undone' => '本次导入已撤销。',
      'failed' => '这一步没有完成，文件和已选分类已保留。请展开处理详情查看原因。',
      'cancelled' || 'expired' => '这次导入已结束。可以重新选择原文件开始。',
      _ => '请刷新以继续查看进度。',
    };
  }

  Widget _nextAction(StageImportRecord selected) {
    final remote = selected.remote;
    final status = remote?.status;
    if (_needsPolling) return const SizedBox.shrink();
    String label;
    VoidCallback? action;
    if (remote == null || status == 'uploading') {
      label = '继续读取文件';
      action = selected.localReleased ? null : _upload;
    } else if (status == 'parsed') {
      label = _allSelected
          ? remote.errorCount > 0
                ? _draft?.desiredHash != remote.body['mapping_hash']
                      ? '保存选择并继续'
                      : '查看需要处理的账单'
                : '下一步：检查账单'
          : '请先完成上方选择';
      action = !_allSelected
          ? null
          : remote.errorCount > 0
          ? _draft?.desiredHash != remote.body['mapping_hash']
                ? _saveMapping
                : _previewRows
          : _preview;
    } else if (status == 'ready') {
      label = '确认导入 ${remote.rowCount} 条账单';
      action =
          remote.errorCount == 0 &&
              remote.previewHash != null &&
              _jobs != null &&
              !_jobs!.active &&
              _jobs!.forAction('apply') == null
          ? _apply
          : null;
    } else if (status == 'applied' || status == 'undone') {
      return TextButton.icon(
        onPressed: _busy ? null : () => _refresh(),
        icon: const Icon(Icons.refresh),
        label: const Text('刷新账本状态'),
      );
    } else {
      label = '刷新并继续';
      action = selected.batchId == null ? null : () => _refresh();
    }
    return FilledButton.icon(
      onPressed: _busy || !_supported ? null : action,
      icon: Icon(status == 'ready' ? Icons.check : Icons.arrow_forward),
      label: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Text(label),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 880),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '把钱迹账单导入流迹',
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            const Text('直接选择钱迹导出的文件，核对后一次导入。'),
            const SizedBox(height: 24),
            _steps(),
            const SizedBox(height: 24),
            if (_busy || _needsPolling) const LinearProgressIndicator(),
            if (_message != null &&
                !{
                  'ready',
                  'applied',
                  'undone',
                }.contains(_selected?.remote?.status))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(_message!),
              ),
            if (!_supported)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('当前服务器不支持此导入流程，请检查连接或更新服务器。原文件仍保留。'),
              ),
            if (_selected == null)
              _surface([
                Text(
                  '1. 选择要导入的账本',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  key: ValueKey('destination:$_destinationId'),
                  initialValue: _destinationId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '导入到'),
                  items: [
                    for (final target in widget.destinations)
                      DropdownMenuItem(
                        value: target.id,
                        child: Text(target.name),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _destinationId = value),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _busy ? null : _choose,
                  icon: const Icon(Icons.upload_file),
                  label: const Text('选择账单文件'),
                ),
                const SizedBox(height: 8),
                const Text('支持钱迹 Excel、CSV，最大 50 MB。选择后自动上传并读取，确认前不会导入账单。'),
              ]),
            if (_selected case final selected?) ...[
              _surface([
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.description_outlined),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        selected.stored.fileName,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('导入到：${_destinationName(selected)}'),
                const SizedBox(height: 16),
                Text(
                  _statusLabel(selected.remote?.status),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(_guidance),
                if (selected.remote?.rowCount case final int count
                    when count > 0) ...[
                  const SizedBox(height: 12),
                  Text(
                    '已识别 $count 条账单',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
                if (_needsPolling)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text('正在处理，完成后会自动更新。'),
                  ),
              ]),
              if (_requirements != null &&
                  _reader!.count > 0 &&
                  {'parsed', 'failed'}.contains(selected.remote?.status))
                _surface([
                  Text(
                    '2. 核对分类与账户',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '共 ${_reader!.count} 项，已选择 ${_draft?.choiceCount ?? 0} 项。找不到同名分类时，可以选择合适的已有分类。',
                  ),
                  const SizedBox(height: 8),
                  for (final item in _requirements!.items) _resourceField(item),
                  if (_requirementPages.length > 1)
                    Row(
                      children: [
                        TextButton(
                          onPressed: _busy || _reviewPage == 0
                              ? null
                              : () => setState(() {
                                  _reviewPage--;
                                  _requirements =
                                      _requirementPages[_reviewPage];
                                }),
                          child: const Text('上一页分类'),
                        ),
                        Expanded(
                          child: Center(
                            child: Text(
                              '${_reviewPage + 1} / ${_requirementPages.length}',
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed:
                              _busy ||
                                  _reviewPage + 1 >= _requirementPages.length
                              ? null
                              : () => setState(() {
                                  _reviewPage++;
                                  _requirements =
                                      _requirementPages[_reviewPage];
                                }),
                          child: const Text('下一页分类'),
                        ),
                      ],
                    ),
                ]),
              if (selected.remote?.status == 'parsed' &&
                  _requirements == null &&
                  !_busy)
                TextButton(
                  onPressed: _autoMatch,
                  child: const Text('显示需要核对的分类'),
                ),
              _nextAction(selected),
              const SizedBox(height: 8),
              if (selected.remote?.status == 'ready')
                const Text(
                  '重复来源会自动跳过。点击后还会请你作最后确认。',
                  textAlign: TextAlign.center,
                ),
              if (_previewPage case final page?) ...[
                const Divider(),
                Text(
                  '逐行预览（共${_selected?.remote?.rowCount ?? 0}行，当前页${page.rows.length}行）',
                ),
                for (final item in page.rows) _previewRow(item),
                if (page.hasMore)
                  TextButton(
                    onPressed: _busy ? null : _previewRows,
                    child: const Text('继续查看账单'),
                  ),
                if (!page.hasMore) const Text('逐行预览已到末页。'),
              ],

              const SizedBox(height: 16),
              ExpansionTile(
                title: const Text('处理详情与恢复'),
                children: [
                  if (selected.remote case final remote?)
                    Text(_parseSummary(remote)),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton(
                        onPressed:
                            _busy || !_supported || selected.localReleased
                            ? null
                            : _upload,
                        child: const Text('继续上传与解析'),
                      ),
                      OutlinedButton(
                        onPressed:
                            _busy || !_supported || selected.batchId == null
                            ? null
                            : _refresh,
                        child: const Text('立即刷新'),
                      ),
                      if ({
                            'parsed',
                            'ready',
                          }.contains(selected.remote?.status) &&
                          selected.remote?.body['requirements_count'] is int &&
                          (selected.remote?.body['requirements_count'] as int) >
                              0)
                        OutlinedButton.icon(
                          onPressed: _busy ? null : _autoMatch,
                          icon: const Icon(Icons.auto_fix_high),
                          label: const Text('自动匹配同名资源'),
                        ),
                      OutlinedButton(
                        onPressed:
                            _busy ||
                                !_supported ||
                                selected.remote?.body['requirements_version'] !=
                                    selected.version ||
                                _reader?.complete == true
                            ? null
                            : _nextRequirements,
                        child: Text(_reader == null ? '查看原始资源清单' : '下一页原始资源'),
                      ),
                      if (_reader != null)
                        TextButton(
                          onPressed: _busy || _hasPendingImageBook
                              ? null
                              : () {
                                  setState(() {
                                    _reader = null;
                                    _requirements = null;
                                    _requirementPages.clear();
                                    _reviewPage = 0;
                                  });
                                },
                          child: const Text('从首重新核对资源（选择保留）'),
                        ),
                    ],
                  ),
                  if (_jobs case final jobs?) ...[
                    const SizedBox(height: 12),
                    const Text('处理进度'),
                    if (jobs.jobs.isEmpty) const Text('当前没有已提交任务。'),
                    for (final job in jobs.jobs)
                      ListTile(
                        dense: true,
                        title: Text(
                          '${_actionLabel(job.action)}：${_jobLabel(job.status)}',
                        ),
                        subtitle: Text(
                          job.status == 'failed'
                              ? '${importErrorReason(job.errorCode ?? 'request_failed')}\n错误码：${job.errorCode ?? 'request_failed'}\n任务ID：${job.jobId}'
                              : job.status == 'retry_wait'
                              ? '服务器等待按原任务重试，页面会自动刷新。'
                              : job.status == 'succeeded'
                              ? '任务已完成；正式结果以文件状态及同步后的资料为准。'
                              : '尝试次数：${job.attempt}',
                        ),
                      ),
                  ],
                  if (selected.remote?.status == 'applied')
                    Text(
                      selected.state['projection_version'] == selected.version
                          ? '已导入并同步最新资料。'
                          : '服务器已导入，请点击“立即刷新”同步最新资料。',
                    ),
                  if (selected.remote?.status == 'undone')
                    Text(
                      selected.state['projection_version'] == selected.version
                          ? '已撤销并同步最新资料。'
                          : '服务器已撤销，请点击“立即刷新”同步最新资料。',
                    ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed:
                            _busy ||
                                !_supported ||
                                selected.remote?.sourceReleased == true ||
                                !{
                                  'parsed',
                                  'ready',
                                  'failed',
                                }.contains(selected.remote?.status) ||
                                !_allSelected ||
                                _jobs?.active == true
                            ? null
                            : _saveMapping,
                        child: const Text('保存资源选择并重新解析'),
                      ),
                      OutlinedButton(
                        onPressed:
                            _busy ||
                                !_supported ||
                                !_allSelected ||
                                !{
                                  'parsed',
                                  'ready',
                                }.contains(selected.remote?.status) ||
                                selected.remote?.errorCount != 0 ||
                                _jobs?.active == true
                            ? null
                            : _preview,
                        child: const Text('生成完整导入预览'),
                      ),
                      OutlinedButton(
                        onPressed:
                            _busy ||
                                !_supported ||
                                selected.remote?.sourceReleased == true ||
                                selected.remote == null ||
                                selected.remote!.rowCount == 0 ||
                                _previewPage != null && !_previewPage!.hasMore
                            ? null
                            : _previewRows,
                        child: Text(
                          _previewPage == null ? '查看逐行预览' : '下一页逐行预览',
                        ),
                      ),
                      FilledButton(
                        onPressed:
                            _busy ||
                                !_supported ||
                                selected.remote?.status != 'ready' ||
                                selected.remote?.errorCount != 0 ||
                                selected.remote?.previewHash == null ||
                                _jobs == null ||
                                _jobs!.active ||
                                _jobs!.forAction('apply') != null
                            ? null
                            : _apply,
                        child: const Text('确认正式导入'),
                      ),
                      OutlinedButton(
                        onPressed:
                            _busy ||
                                !_supported ||
                                selected.remote?.status != 'applied' ||
                                _jobs == null ||
                                _jobs!.active ||
                                _jobs!.forAction('undo') != null
                            ? null
                            : _undo,
                        child: const Text('撤销这次正式导入'),
                      ),
                    ],
                  ),
                  if (selected.remote?.status == 'ready' && _jobs == null)
                    const Text('页面会自动刷新任务状态；也可以点击“立即刷新”后核对预览。'),
                  ExpansionTile(
                    title: const Text('原件、续接与清理'),
                    children: [
                      const Padding(
                        padding: EdgeInsets.all(12),
                        child: Text(
                          '退出登录或更换会话后，原件仍保留。'
                          '必须本人明确重新授权；已取消或过期的未发布暂存可单独放弃，不会自动重做导入。',
                        ),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton(
                            onPressed:
                                _busy ||
                                    !_supported ||
                                    selected.localReleased &&
                                        !{
                                          'applied',
                                          'undoing',
                                          'undone',
                                        }.contains(selected.remote?.status) ||
                                    selected.batchId == null
                                ? null
                                : _reauthorize,
                            child: const Text('核对原件并重新授权'),
                          ),
                          OutlinedButton(
                            onPressed:
                                _busy ||
                                    !_supported ||
                                    selected.remote?.sourceReleased == true ||
                                    !{
                                      'applied',
                                      'undoing',
                                      'undone',
                                    }.contains(selected.remote?.status)
                                ? null
                                : _releaseServer,
                            child: const Text('释放服务器原件'),
                          ),
                          OutlinedButton(
                            onPressed:
                                _busy ||
                                    selected.localReleased ||
                                    !(selected.remote?.sourceReleased == true ||
                                        selected.remote?.status == 'cancelled')
                                ? null
                                : _releaseLocal,
                            child: const Text('释放本机原件副本'),
                          ),
                          OutlinedButton(
                            onPressed:
                                _busy ||
                                    !_supported ||
                                    selected.localReleased ||
                                    selected.batchId == null ||
                                    {
                                      'applying',
                                      'applied',
                                      'undoing',
                                      'undone',
                                    }.contains(selected.remote?.status)
                                ? null
                                : _discard,
                            child: const Text('放弃暂存并释放原件'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _selected = null;
                        _clearDetail();
                      }),
                child: const Text('选择其他文件或账本'),
              ),
            ],
            ExpansionTile(
              title: Text('之前的导入（${_records.length}）'),
              subtitle: const Text('可以接着上次的进度继续，不必重复选择文件'),
              children: [
                if (_records.isEmpty) const ListTile(title: Text('还没有导入记录')),
                for (final row in _records)
                  ListTile(
                    selected: row.stageId == _selected?.stageId,
                    title: Text(row.stored.fileName),
                    subtitle: Text(
                      '${_sizeLabel(row.stored.expectedBytes)} · ${_statusLabel(row.remote?.status)}',
                    ),
                    onTap: _busy
                        ? null
                        : () {
                            if (_hasPendingImageBook) return;
                            setState(() {
                              _selected = row;
                              _clearDetail();
                            });
                            _refresh();
                          },
                  ),
              ],
            ),
            ExpansionTile(
              title: const Text('其他文件格式'),
              children: [
                DropdownButtonFormField<ImportFileKind>(
                  key: ValueKey('stage-format:${_format.wire}'),
                  initialValue: _format,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '原始文件格式'),
                  items: [
                    for (final kind in ImportFileKind.values)
                      DropdownMenuItem(
                        value: kind,
                        child: Text(
                          kind.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _busy
                      ? null
                      : (value) {
                          if (value != null) setState(() => _format = value);
                        },
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  String _destinationName(StageImportRecord record) {
    final raw =
        record.mappingDraft?.mapping ??
        dataToolsObject(record.createBody['mapping']);
    final template = raw['template_mapping'];
    final id = template == null ? null : dataToolsObject(template)['scope_id'];
    return widget.destinations
            .where((book) => book.id == id)
            .firstOrNull
            ?.name ??
        '按文件中的账本对应关系';
  }
}

String _statusLabel(String? status) => switch (status) {
  null => '尚未上传',
  'uploading' => '正在上传',
  'uploaded' => '等待解析',
  'parsing' => '正在解析',
  'parsed' => '核对分类与账户',
  'previewing' => '正在预览',
  'ready' => '预览完成，等待确认',
  'applying' => '正在导入',
  'applied' => '服务器已导入',
  'undoing' => '正在撤销',
  'undone' => '服务器已撤销',
  'failed' => '处理失败，原件保留',
  'cancelled' => '已取消',
  'expired' => '暂存已过期',
  _ => '请点击立即刷新',
};

String _parseSummary(StageImportStatus remote) {
  final requirements = remote.body['requirements_count'];
  if (remote.status == 'parsed' &&
      requirements is int &&
      requirements > 0 &&
      remote.errorCount > 0) {
    return '解析行数：${remote.rowCount}；待匹配资源：$requirements项（不是上传失败）';
  }
  if (remote.errorCount > 0) {
    return '解析行数：${remote.rowCount}；需处理：${remote.errorCount}项';
  }
  return '解析行数：${remote.rowCount}；需要处理：0项';
}

String _kindLabel(String kind) => switch (kind) {
  'account' => '账户',
  'category' => '分类',
  'tag' => '标签',
  'image' => '原图',
  'scope' => '账本或个人范围',
  'resource' => '资源',
  'book' => '账本',
  'user' => '个人范围',
  'bill' => '账单',
  'budget' => '预算',
  'account_group' => '账户分组',
  _ => '引用',
};
String _billLabel(Object? kind) => switch (kind) {
  'expense' => '支出',
  'income' => '收入',
  'transfer' => '转账',
  'refund' => '退款',
  'reimbursement' => '报销回款',
  _ => '账单',
};
String _actionLabel(String action) => switch (action) {
  'parse' => '原件解析',
  'preview' => '导入预览',
  'apply' => '正式导入',
  _ => '正式撤销',
};
String _jobLabel(String status) => switch (status) {
  'pending' => '已排队',
  'running' => '正在执行',
  'retry_wait' => '等待原任务重试',
  'succeeded' => '已完成',
  'failed' => '执行失败',
  _ => '已取消',
};
String _sizeLabel(int bytes) {
  if (bytes < 1024) return '$bytes 字节';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MiB';
}
