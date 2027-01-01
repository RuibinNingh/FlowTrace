import 'dart:async';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/money/money.dart';
import '../../core/network/api_failure.dart';
import '../../data/data_tools/data_tools_models.dart';
import '../../data/data_tools/stage_import_commands.dart';
import '../../data/data_tools/stage_import_coordinator.dart';
import '../../data/data_tools/stage_import_draft.dart';
import '../../data/data_tools/stage_import_jobs.dart';
import '../../data/data_tools/stage_import_lease.dart';
import '../../data/data_tools/stage_import_models.dart';
import '../../data/data_tools/stage_import_mutation_models.dart';
import '../../data/data_tools/stage_import_requirements.dart';
import '../../data/data_tools/stage_import_source_books.dart';
import '../../data/data_tools/stage_import_store.dart';
import '../../data/data_tools/stage_import_summary.dart';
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
    this.parentId,
    this.glyph,
  });
  final String id, name, kind, scopeId;
  final String? categoryKind, parentId, glyph;
}

/// A category or tag the user chose to create during the mapping step (D1).
/// [id] is generated on the client and already stored in the mapping draft;
/// the ledger entity is only written when the user confirms the mapping.
final class StageImportNewResource {
  const StageImportNewResource({
    required this.id,
    required this.type,
    required this.scopeId,
    required this.name,
    this.categoryKind,
  });
  final String id, type, scopeId, name;
  final String? categoryKind;
}

/// Creates [items] in the ledger (skipping ids that already exist locally),
/// pushes them, and completes only once the server has accepted every one of
/// them. Throws an [ApiFailure] with a plain-language message otherwise.
typedef StageImportCreateResources =
    Future<void> Function(
      StageImportLease lease,
      List<StageImportNewResource> items,
    );

/// What the import screen shows. Derived from the stage status and local
/// progress; never from a guess about what the server did.
enum StageImportStep {
  loading,
  unsupported,
  choose,
  reading,
  problems,
  mapping,
  checking,
  preview,
  applying,
  done,
  undoing,
  undone,
  reconnect,
}

enum StageMatch { same, similar, create, user, missing }

final class StageMappingRow {
  const StageMappingRow({
    required this.item,
    required this.name,
    required this.match,
    this.categoryKind,
    this.target,
    this.targetName,
  });
  final StageImportRequirement item;

  /// Name as written in the source file (without the 支出/收入 prefix).
  final String name;
  final String? categoryKind;
  final String? target, targetName;
  final StageMatch match;
}

final class StageProblem {
  const StageProblem({
    required this.code,
    required this.reason,
    this.line,
    this.field,
  });
  final int? line;
  final String? field;
  final String code, reason;
}

/// Prefer a verified full preview cut. Fall back to complete row pages.
final class StagePreviewTotals {
  int rows = 0, newCount = 0, duplicates = 0, problems = 0, refunds = 0;
  int expenseCount = 0, incomeCount = 0;
  Money? expense, income;
  bool mixedCurrency = false;
  String? firstDate, lastDate;

  StageBatchSummary? batch;
  void useSummary(StageBatchSummary value) {
    batch = value;
    rows = value.counts.values.fold(0, (n, c) => n + c);
    newCount = value.counts['new']!;
    duplicates = value.counts['duplicate']!;
    problems = value.counts['invalid']!;
    expenseCount = value.types['expense']!;
    incomeCount = value.types['income']!;
    refunds = value.types['refund']! + value.types['reimbursement']!;
    firstDate = value.firstDate;
    lastDate = value.lastDate;
  }

  void add(StageImportPreviewRow item) {
    if (batch != null) return;
    rows++;
    final status = item.status;
    if (status == 'duplicate') {
      duplicates++;
      return;
    }
    if ({'invalid', 'source_conflict', 'source_modified'}.contains(status)) {
      problems++;
      return;
    }
    newCount++;
    final row = item.row;
    if (row == null || row.entityType != 'bill') return;
    final payload = row.payload;
    final date = payload['business_date'];
    if (date is String) {
      if (firstDate == null || date.compareTo(firstDate!) < 0) firstDate = date;
      if (lastDate == null || date.compareTo(lastDate!) > 0) lastDate = date;
    }
    final type = payload['bill_type'];
    Money? money;
    try {
      money = Money.fromJson(payload['money'], positive: true);
    } catch (_) {
      money = null;
    }
    Money? sum(Money? total) {
      if (money == null) return total;
      if (total == null) return money;
      try {
        return total.plus(money);
      } catch (_) {
        mixedCurrency = true;
        return total;
      }
    }

    if (type == 'expense') {
      expenseCount++;
      expense = sum(expense);
    } else if (type == 'income') {
      incomeCount++;
      income = sum(income);
    } else if (type == 'refund' || type == 'reimbursement') {
      refunds++;
    }
  }
}

final class StageImportSummary {
  const StageImportSummary({
    required this.count,
    this.expense,
    this.income,
    this.created = const [],
    this.batch,
  });
  final int count;
  final Money? expense, income;
  final List<String> created;
  final StageBatchSummary? batch;
}

const _readingStatuses = {'uploading', 'uploaded', 'parsing'};
const _reauthorizationCodes = {
  'stage_reauthorization_required',
  'import_stage_reauthorization_required',
};

/// UI-free state machine for the staged (complete) Qianji import.
///
/// - Uploads automatically after a file is chosen, polls adaptively
///   (500 ms for the first 10 s of a status, then 1.5 s; paused while hidden).
/// - Reads the full requirement list and pre-fills choices: same name, a single
///   close name, otherwise a new category/tag with the source name (D1).
/// - Requests the preview automatically once the mapping is confirmed (D3).
/// - Never applies, undoes or discards without an explicit user call.
class StageImportFlow extends ChangeNotifier {
  StageImportFlow({
    required this.store,
    required this.captureLease,
    StageProjectionRefresh? refreshProjection,
    this.chooseFile,
    this.chooseImage,
    this.uploadImage,
    this.createResources,
    List<StageImportDestination> destinations = const [],
    List<StageImportResourceOption> resources = const [],
  }) : _destinations = destinations,
       _resources = resources,
       _destinationId = destinations.firstOrNull?.id {
    coordinator = StageImportCoordinator(store);
    commands = StageImportCommands(
      store,
      refreshProjection:
          refreshProjection ??
          (_) async {
            throw const ApiFailure(
              'stage_projection_unavailable',
              '账本还在更新，请稍后再看。',
            );
          },
    );
  }

  final StageImportStore store;
  final FutureOr<StageImportLease> Function() captureLease;
  final Future<XFile?> Function()? chooseFile, chooseImage;
  final Future<String> Function(StageImportLease, Uint8List, String)?
  uploadImage;
  final StageImportCreateResources? createResources;
  late final StageImportCoordinator coordinator;
  late final StageImportCommands commands;

  static const fastPoll = Duration(milliseconds: 500);
  static const slowPoll = Duration(milliseconds: 1500);
  static const fastWindow = Duration(seconds: 10);
  static const previewTotalsLimit = 2000;
  static const _uuid = Uuid();

  List<StageImportDestination> _destinations;
  List<StageImportResourceOption> _resources;
  final _created = <StageImportResourceOption>[];
  bool _atomicCategories = false;
  bool _reviewCategories = false;
  final _newKinds = <String, String>{};
  String? _destinationId;
  ImportFileKind? _manualFormat;
  ImportFileKind _format = ImportFileKind.qianjiCsv;

  List<StageImportRecord> _records = [];
  StageImportRecord? _selected;
  StageImportRequirementsReader? _reader;
  List<StageImportRequirement> _items = [];
  StageImportMappingDraft? _draft;
  StageImportSourceBooksReader? _sourceBooksReader;
  StageImportSourceBooksPage? _sourceBooksPage;
  final _imageBooks = <String, String>{};
  StageImportJobs? _jobs;

  final List<StageImportPreviewRow> _previewRows = [];
  final _previewBySource = <String, StageImportPreviewRow>{};
  StagePreviewTotals _totals = StagePreviewTotals();
  int? _previewVersion;
  String? _previewCursor;
  bool _previewHasMore = false;

  List<StageProblem>? _problems;
  int? _problemsVersion;
  String? _problemsCursor;
  int _problemsAfter = 0;
  bool _problemDetailsFailed = false;

  final _confirmed = <String>{};
  final _previewRequested = <String>{};
  final _undonePreviewRetried = <String>{};
  final _summaries = <String, StageImportSummary>{};
  final _createdNames = <String, List<String>>{};

  String? _userScope, _message, _notice, _busyLabel, _lastFailure;
  bool _busy = false, _loaded = false, _supported = false, _disposed = false;
  bool _reconnect = false, _reconnectBlocked = false, _visible = true;
  int _generation = 0;
  Timer? _pollTimer;
  DateTime? _pollSince;
  String? _pollStatus;
  int _transientFailures = 0;
  bool get canRetryStatus => _transientFailures > 0 && _selected != null;
  Future<void> retryStatus() => _run(_tick);

  // ---------------------------------------------------------------- getters

  bool get busy => _busy;
  String? get busyLabel => _busy ? _busyLabel : null;
  bool get loaded => _loaded;
  bool get supported => _supported;
  String? get message => _message;
  String? get notice => _notice;
  List<StageImportRecord> get records => _records;
  StageImportRecord? get selected => _selected;
  StageImportStatus? get remote => _selected?.remote;
  List<StageImportDestination> get destinations => _destinations;
  StageImportDestination? get destination =>
      _destinations.where((d) => d.id == _destinationId).firstOrNull;
  ImportFileKind? get manualFormat => _manualFormat;
  ImportFileKind get format => _format;
  StageImportJobs? get jobs => _jobs;
  List<StageImportPreviewRow> get previewRows => _previewRows;
  StagePreviewTotals get totals => _totals;
  bool get previewHasMore => _previewHasMore;
  bool get previewComplete =>
      _previewVersion != null && (_totals.batch != null || !_previewHasMore);
  List<StageProblem> get problems => _problems ?? const [];
  bool get moreProblems => _problemsCursor != null && problems.length < 200;
  bool get problemDetailsFailed => _problemDetailsFailed;
  bool get reconnectBlocked => _reconnectBlocked;
  StageImportSourceBooksPage? get sourceBooksPage => _sourceBooksPage;
  bool get sourceBooksComplete => _sourceBooksReader?.complete == true;
  bool get polling => _pollTimer != null;

  StageImportPreviewRow? previewSource(String sourceId) =>
      _previewBySource[sourceId];

  bool get hasPendingImageBook => _imageBooks.entries.any((entry) {
    final proofs = _draft?.value['images'];
    final proof = proofs == null ? null : dataToolsObject(proofs)[entry.key];
    return proof == null ||
        dataToolsObject(proof)['target_book_id'] != entry.value;
  });

  StageImportStep get step {
    if (!_loaded) return StageImportStep.loading;
    if (!_supported) return StageImportStep.unsupported;
    final record = _selected;
    if (record == null) return StageImportStep.choose;
    if (_reconnect) return StageImportStep.reconnect;
    final remote = record.remote;
    final status = remote?.status;
    if (remote == null || _readingStatuses.contains(status)) {
      return _confirmed.contains(record.stageId)
          ? StageImportStep.checking
          : StageImportStep.reading;
    }
    switch (status) {
      case 'parsed':
        if (previewRejected) return StageImportStep.problems;
        if (remote.body['preview_job_id'] != null) {
          return StageImportStep.checking;
        }
        if (!_requirementsReady(record) ||
            _reader?.complete != true ||
            _reader!.record.version != record.version) {
          return _confirmed.contains(record.stageId)
              ? StageImportStep.checking
              : StageImportStep.reading;
        }
        if (_reader!.count > 0 && !mappingSaved) return StageImportStep.mapping;
        if (remote.errorCount > 0) return StageImportStep.problems;
        return StageImportStep.checking;
      case 'previewing':
        return StageImportStep.checking;
      case 'ready':
        return StageImportStep.preview;
      case 'applying':
        return StageImportStep.applying;
      case 'applied':
        return StageImportStep.done;
      case 'undoing':
        return StageImportStep.undoing;
      case 'undone':
        return StageImportStep.undone;
      case 'failed':
        return StageImportStep.problems;
    }
    return StageImportStep.choose;
  }

  /// FtStepBar index: 0 选择文件, 1 核对分类, 2 确认导入, 3 完成.
  int get stepIndex => switch (step) {
    StageImportStep.mapping || StageImportStep.checking => 1,
    StageImportStep.problems when previewRejected => 1,
    StageImportStep.preview || StageImportStep.applying => 2,
    StageImportStep.done ||
    StageImportStep.undoing ||
    StageImportStep.undone => 3,
    _ => 0,
  };

  bool get mappingSaved {
    final draft = _draft, reader = _reader, record = _selected;
    return !_reviewCategories &&
        draft != null &&
        reader != null &&
        record != null &&
        reader.complete &&
        draft.choiceCount == reader.count &&
        draft.desiredHash == record.remote?.body['mapping_hash'];
  }

  bool get canApply {
    final remote = this.remote, jobs = _jobs;
    return !_busy &&
        step == StageImportStep.preview &&
        _previewVersion == _selected?.version &&
        _previewRows.isNotEmpty &&
        remote != null &&
        remote.errorCount == 0 &&
        remote.previewHash != null &&
        jobs != null &&
        !jobs.active &&
        jobs.forAction('apply') == null &&
        !allDuplicate;
  }

  bool get applyFailed =>
      step == StageImportStep.preview &&
      _jobs?.forAction('apply')?.status == 'failed';

  bool get allDuplicate =>
      previewComplete && _totals.rows > 0 && _totals.newCount == 0;

  bool get canUndo {
    final jobs = _jobs;
    return !_busy &&
        remote?.status == 'applied' &&
        jobs != null &&
        !jobs.active &&
        jobs.forAction('undo') == null;
  }

  bool get canDiscard {
    final record = _selected;
    return record != null &&
        record.batchId != null &&
        !record.localReleased &&
        !{
          'applying',
          'applied',
          'undoing',
          'undone',
          'cancelled',
        }.contains(record.remote?.status);
  }

  bool get previewFailed {
    final job = _jobs?.forAction('preview');
    return step == StageImportStep.checking && job?.status == 'failed';
  }

  // A completed preview can block publication without adding validation errors.
  bool get previewRejected =>
      remote?.status == 'parsed' && remote?.previewHash != null;

  StageImportSummary? get summary {
    final record = _selected;
    if (record == null) return null;
    return _summaries[record.stageId];
  }

  List<String> get createdCategoryNames =>
      _createdNames[_selected?.stageId] ?? const [];

  bool includesCategoryPlan(StageImportRecord? record) =>
      (record?.mappingDraft?.mapping['create_categories'] as List?)
          ?.isNotEmpty ==
      true;

  String? get destinationName {
    final record = _selected;
    if (record == null) return destination?.name;
    final raw =
        record.mappingDraft?.mapping ??
        dataToolsObject(record.createBody['mapping']);
    final template = raw['template_mapping'];
    final id = template == null ? null : dataToolsObject(template)['scope_id'];
    return _destinations.where((book) => book.id == id).firstOrNull?.name;
  }

  String? resourceGlyph(String? id) => id == null
      ? null
      : _resources.where((item) => item.id == id).firstOrNull?.glyph;

  String? resourceName(String? id) {
    if (id == null) return null;
    for (final option in [..._resources, ..._created]) {
      if (option.id == id) return option.name;
    }
    final mapping = _selected?.mappingDraft?.mapping;
    for (final planned
        in (mapping?['create_categories'] as List? ?? const [])) {
      final item = dataToolsObject(planned);
      if (item['client_id'] == id) return item['name'] as String;
    }
    return null;
  }

  // ------------------------------------------------------------ lifecycle

  void updateCatalog({
    required List<StageImportDestination> destinations,
    required List<StageImportResourceOption> resources,
  }) {
    _destinations = destinations;
    _resources = resources;
    if (!destinations.any((item) => item.id == _destinationId)) {
      _destinationId = destinations.firstOrNull?.id;
    }
    _created.removeWhere((item) => resources.any((r) => r.id == item.id));
  }

  void setVisible(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    _schedulePoll();
  }

  Future<void> start() => _run((lease) async {
    await _reloadRecords(lease);
    _selected = _records.where(_inProgress).firstOrNull;
    if (_selected != null) {
      await _refreshSelected(lease);
      await _advance(lease);
    }
  });

  void resetForAuthority() {
    _generation++;
    _cancelPoll();
    _records = [];
    _selected = null;
    _clearDetail();
    _confirmed.clear();
    _created.clear();
    _createdNames.clear();
    _summaries.clear();
    _newKinds.clear();
    _previewRequested.clear();
    _undonePreviewRetried.clear();
    _reconnect = false;
    _loaded = false;
    _busy = false;
    _message = null;
    _notice = '账号有变化，请重新登录后继续。之前的导入还留在原来的账号里。';
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _cancelPoll();
    super.dispose();
  }

  void dismissMessage() {
    _message = null;
    _notice = null;
    _notify();
  }

  // ---------------------------------------------------------------- choose

  void setDestination(String id) {
    if (_busy || !_destinations.any((d) => d.id == id)) return;
    _destinationId = id;
    _notify();
  }

  /// `null` returns to automatic detection.
  void setManualFormat(ImportFileKind? kind) {
    _manualFormat = kind;
    _notify();
  }

  ImportFileKind detectFormat(String fileName) {
    final name = fileName.toLowerCase();
    final manual = _manualFormat;
    if (manual != null && !manual.isQianji) {
      if (name.endsWith('.json')) return ImportFileKind.flowtraceJson;
      if (name.endsWith('.xlsx')) return ImportFileKind.flowtraceXlsx;
      if (name.endsWith('.csv')) return ImportFileKind.flowtraceCsv;
      return manual;
    }
    if (name.endsWith('.json')) return ImportFileKind.flowtraceJson;
    if (name.endsWith('.xlsx')) return ImportFileKind.qianjiXlsx;
    if (name.endsWith('.csv')) return ImportFileKind.qianjiCsv;
    return manual ?? ImportFileKind.qianjiCsv;
  }

  Future<void> choose() => _run((lease) async {
    if (_destinations.isEmpty) {
      throw const ApiFailure('stage_destination_required', '先建一个账本，再导入。');
    }
    final file =
        await (chooseFile?.call() ??
            openFile(
              acceptedTypeGroups: const [
                XTypeGroup(label: '账单文件', extensions: ['csv', 'xlsx', 'json']),
              ],
            ));
    lease.check();
    if (file == null) return;
    final length = await file.length();
    if (length < 1 || length > stageImportSourceLimit) {
      throw const ApiFailure('stage_file_too_large', '请选择不超过 50 MB 的文件。');
    }
    final bytes = await file.readAsBytes();
    lease.check();
    if (bytes.length != length) {
      throw const ApiFailure('stage_file_changed', '文件在选择时发生了变化，请重新选择。');
    }
    _format = detectFormat(file.name);
    await _saveSource(lease, bytes, file.name);
    await _advance(lease);
  });

  /// Reuses bytes the caller already read. Never applies.
  Future<bool> stageSource({
    required Uint8List bytes,
    required String fileName,
    required ImportFileKind format,
    String? destinationId,
    bool uploadImmediately = false,
  }) async {
    var saved = false;
    await _run((lease) async {
      if (format.isQianji &&
          !_destinations.any((item) => item.id == destinationId)) {
        throw const ApiFailure('stage_destination_required', '先选择要导入到哪个账本。');
      }
      _format = format;
      if (destinationId != null) _destinationId = destinationId;
      await _saveSource(lease, bytes, fileName);
      saved = true;
      if (uploadImmediately) await _advance(lease);
    });
    return saved;
  }

  Future<void> _saveSource(
    StageImportLease lease,
    Uint8List bytes,
    String fileName,
  ) async {
    lease.check();
    if (bytes.isEmpty || bytes.length > stageImportSourceLimit) {
      throw const ApiFailure('stage_file_too_large', '请选择不超过 50 MB 的文件。');
    }
    final destination = this.destination;
    if (_format.isQianji && destination == null) {
      throw const ApiFailure('stage_destination_required', '先选择要导入到哪个账本。');
    }
    final digest = sha256.convert(bytes).toString();
    final existing = (await store.list(lease.data.space)).where((row) {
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
        await store.stage(
          lease,
          bytes: bytes,
          format: _format,
          fileName: fileName,
          mapping: _format.isQianji
              ? {
                  'template_mapping': {
                    'scope_id': destination!.id,
                    if (lease.supports('qianji-category-path-v1') &&
                        lease.supports('import-create-categories-v1') &&
                        lease.supports('import-requirement-stats-v1'))
                      'category_paths': true,
                    'timezone': destination.timezone,
                    'currency': destination.currency,
                    'currency_scale': destination.currencyScale,
                  },
                }
              : const {},
        );
    lease.check();
    _clearDetail();
    _notice = null;
    _reconnect = false;
    _selected = saved;
    await _reloadRecords(lease);
  }

  /// 换一个文件: leaves the current import untouched (it stays in 导入记录).
  void startOver() {
    if (_busy) return;
    _cancelPoll();
    _selected = null;
    _reconnect = false;
    _reconnectBlocked = false;
    _message = null;
    _clearDetail();
    _notify();
  }

  Future<void> resume(StageImportRecord record) {
    if (_busy) return Future.value();
    _selected = record;
    _reconnect = false;
    _reconnectBlocked = false;
    _clearDetail();
    return _run((lease) async {
      await _refreshSelected(lease);
      await _advance(lease);
    });
  }

  // --------------------------------------------------------------- mapping

  List<StageMappingRow> get mappingRows => [
    for (final item in _items) _row(item),
  ];

  int get unresolvedCount =>
      mappingRows.where((row) => row.match == StageMatch.missing).length;

  bool get mappingComplete =>
      _reader?.complete == true &&
      _draft != null &&
      _draft!.choiceCount == _reader!.count &&
      !hasPendingImageBook &&
      unresolvedCount == 0;

  StageMappingRow _row(StageImportRequirement item) {
    final kind = _categoryKind(item);
    final name = _sourceName(item);
    final target = _draft?.choice(item);
    if (target == null) {
      return StageMappingRow(
        item: item,
        name: name,
        categoryKind: kind,
        match: StageMatch.missing,
      );
    }
    if (item.kind == 'image') {
      return StageMappingRow(
        item: item,
        name: name,
        categoryKind: kind,
        target: target,
        match: StageMatch.user,
      );
    }
    final options = optionsFor(item);
    final known = options[target];
    if (known == null) {
      final plannedKind = kind ?? _newKinds[target];
      final creatable =
          item.sourceKind == 'name' &&
          (item.kind == 'tag' ||
              item.kind == 'category' && plannedKind != null);
      return StageMappingRow(
        item: item,
        name: name,
        categoryKind: plannedKind,
        target: creatable ? target : null,
        targetName: creatable ? name : null,
        match: creatable ? StageMatch.create : StageMatch.missing,
      );
    }
    final match = known.trim() == name.trim()
        ? StageMatch.same
        : _similar(item).length == 1 && _similar(item).single == target
        ? StageMatch.similar
        : StageMatch.user;
    return StageMappingRow(
      item: item,
      name: name,
      categoryKind: kind,
      target: target,
      targetName: known,
      match: match,
    );
  }

  static String? _categoryKind(StageImportRequirement item) {
    if (item.kind != 'category' || item.sourceKind != 'name') return null;
    if (item.sourceKey.startsWith('收入 · ')) return 'income';
    if (item.sourceKey.startsWith('支出 · ')) return 'expense';
    return null;
  }

  String _sourceName(StageImportRequirement item) {
    if (item.sourceKind != 'name') {
      return switch (item.resourceType ?? item.kind) {
        'book' => '文件里的账本',
        'user' => '个人账户',
        'image' => '账单图片',
        _ => '文件里的项目',
      };
    }
    final key = item.sourceKey;
    for (final prefix in ['支出 · ', '收入 · ']) {
      if (key.startsWith(prefix)) {
        final value = key.substring(prefix.length);
        if (item.kind != 'category' || !_hasCategoryPaths) return value;
        return value.replaceAll('%2F', '/').replaceAll('%25', '%');
      }
    }
    return key;
  }

  bool get _hasCategoryPaths {
    final template = _draft?.mapping['template_mapping'];
    return template != null &&
        dataToolsObject(template)['category_paths'] == true;
  }

  /// Existing choices for one requirement: id → name.
  Map<String, String> optionsFor(StageImportRequirement item) {
    final result = <String, String>{};
    if (item.kind == 'scope') {
      if (item.resourceType == 'user' && _userScope != null) {
        result[_userScope!] = '我的个人账户';
      } else if (item.resourceType == 'book') {
        for (final book in _destinations) {
          result[book.id] = book.name;
        }
      }
      return result;
    }
    final kind = item.sourceKind == 'name' ? item.kind : item.resourceType;
    final template = _draft?.mapping['template_mapping'];
    final targetScope = template == null
        ? null
        : dataToolsObject(template)['scope_id'];
    final expected = _categoryKind(item);
    for (final option in [..._resources, ..._created]) {
      if (option.kind != kind) continue;
      if (kind == 'category' &&
          expected != null &&
          option.categoryKind != null &&
          option.categoryKind != expected) {
        continue;
      }
      if (item.sourceKind == 'name' &&
          option.scopeId != targetScope &&
          !(kind == 'account' && option.scopeId == _userScope)) {
        continue;
      }
      final parent = option.parentId;
      final parentName = parent == null ? null : resourceName(parent);
      result[option.id] = parentName == null
          ? option.name
          : '$parentName / ${option.name}';
    }
    return result;
  }

  List<String> _sameName(StageImportRequirement item) {
    if (item.sourceKind == 'identifier') {
      return _resources
          .where(
            (option) =>
                option.id == item.sourceKey &&
                (item.resourceType == null || option.kind == item.resourceType),
          )
          .map((option) => option.id)
          .toList();
    }
    if (item.sourceKind != 'name' || item.kind == 'image') return const [];
    if (item.kind == 'category' && _hasCategoryPaths) {
      final source = _sourceName(item).trim().toLowerCase();
      return optionsFor(item).entries
          .where((e) {
            final resource = _resources.where((r) => r.id == e.key).firstOrNull;
            return (resource?.parentId == null) == (item.parentName == null) &&
                e.value.trim().toLowerCase() == source;
          })
          .map((e) => e.key)
          .toList();
    }
    final source = item.sourceKey.trim();
    final names = <String>{source};
    final separator = source.lastIndexOf(' · ');
    if (separator > 0) names.add(source.substring(separator + 3).trim());
    return optionsFor(item).entries
        .where((entry) => names.contains(entry.value.trim()))
        .map((entry) => entry.key)
        .toList();
  }

  /// Close names: one contains the other (at least two characters each).
  List<String> _similar(StageImportRequirement item) {
    if (item.sourceKind != 'name' || item.kind == 'image') return const [];
    if (item.kind == 'category' && _hasCategoryPaths) return const [];
    final source = _sourceName(item).trim();
    if (source.runes.length < 2) return const [];
    return optionsFor(item).entries
        .where((entry) {
          final name = entry.value.trim();
          return name != source &&
              name.runes.length >= 2 &&
              (name.contains(source) || source.contains(name));
        })
        .map((entry) => entry.key)
        .toList();
  }

  /// Options shown in the “相近” group of the picker.
  List<String> similarFor(StageImportRequirement item) => _similar(item);

  bool canCreate(StageImportRequirement item) =>
      (createResources != null ||
          _atomicCategories && item.kind == 'category') &&
      item.sourceKind == 'name' &&
      (item.kind == 'category' || item.kind == 'tag');

  String? _autoTarget(StageImportRequirement item) {
    if (item.kind == 'image') return null;
    final same = _sameName(item);
    if (same.length == 1) return same.single;
    if (same.length > 1) return null;
    final similar = _similar(item);
    if (similar.length == 1) return similar.single;
    if (canCreate(item) &&
        (item.kind == 'tag' || _categoryKind(item) != null)) {
      return _uuid.v4();
    }
    return null;
  }

  Future<void> pick(StageImportRequirement item, String target) =>
      _run((lease) async {
        final draft = _draft!.withChoice(item, target);
        await store.saveMappingDraft(lease, _selected!.stageId, draft);
        lease.check();
        _draft = draft;
      });

  /// Chooses “新建「X」”. [kind] is only needed when the file does not say
  /// whether the category is income or expense.
  Future<void> pickNew(StageImportRequirement item, {String? kind}) {
    final id = _uuid.v4();
    if (kind != null) _newKinds[id] = kind;
    return pick(item, id);
  }

  void setImageBook(StageImportRequirement item, String bookId) {
    _imageBooks[stageRequirementKey(item)] = bookId;
    _notify();
  }

  void clearImageBook(StageImportRequirement item) {
    _imageBooks.remove(stageRequirementKey(item));
    _notify();
  }

  String? imageBook(StageImportRequirement item) =>
      _imageBooks[stageRequirementKey(item)] ?? _savedImageBook(item);

  String? _savedImageBook(StageImportRequirement item) {
    final proofs = _draft?.value['images'];
    final proof = proofs == null
        ? null
        : dataToolsObject(proofs)[stageRequirementKey(item)];
    return proof == null
        ? null
        : dataToolsObject(proof)['target_book_id'] as String?;
  }

  Future<void> loadSourceBooks() => _run((lease) async {
    final record = await store.require(lease, _selected!.stageId);
    final reader =
        _sourceBooksReader ?? StageImportSourceBooksReader(store, record);
    final page = await reader.next(lease);
    lease.check();
    _sourceBooksReader = reader;
    _sourceBooksPage = page;
  });

  Future<void> chooseOriginal(StageImportRequirement item) =>
      _run((lease) async {
        final upload = uploadImage;
        if (upload == null) {
          throw const ApiFailure('stage_image_unavailable', '现在还不能添加图片，请稍后再试。');
        }
        final template = _draft!.mapping['template_mapping'];
        final destination = item.sourceKind == 'name'
            ? dataToolsObject(template)['scope_id'] as String
            : imageBook(item);
        if (destination == null) {
          throw const ApiFailure('stage_image_book_required', '先选择这张图片属于哪个账本。');
        }
        final file =
            await (chooseImage?.call() ??
                openFile(
                  acceptedTypeGroups: const [
                    XTypeGroup(
                      label: '账单图片',
                      extensions: ['png', 'jpg', 'jpeg', 'webp'],
                    ),
                  ],
                ));
        lease.check();
        if (file == null) return;
        final length = await file.length();
        if (length < 1 || length > 10 * 1024 * 1024) {
          throw const ApiFailure('attachment_too_large', '图片不能超过 10 MB。');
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
              _ => throw const ApiFailure(
                'stage_image_type',
                '请选择 PNG、JPG 或 WebP 图片。',
              ),
            };
        if (bytes.length != length ||
            expected != null &&
                (expected.sizeBytes != bytes.length ||
                    expected.sha256 != sha256.convert(bytes).toString())) {
          throw const ApiFailure(
            'stage_image_mismatch',
            '这张图片和导出文件里记录的不一致，请选择原来的图片。',
          );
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
        await store.saveMappingDraft(lease, _selected!.stageId, draft);
        _draft = draft;
      });

  /// Build the private stage intent once. A retry after a lost response must
  /// retain the same parent UUIDs as the frozen PUT, even after a restart.
  StageImportMappingDraft _planCategories(
    List<StageMappingRow> rows,
    String scope,
  ) {
    final draft = _draft!;
    final mapping = draft.mapping;
    final template = dataToolsObject(mapping['template_mapping']);
    final oldNames = dataToolsObject(template['category_names'] ?? {});
    final previous = <String, String>{
      for (final value in mapping['create_categories'] as List? ?? const [])
        dataToolsObject(value)['source_key'] as String:
            dataToolsObject(value)['client_id'] as String,
    };
    final names = <String, Object?>{
      for (final row in rows)
        if (row.item.kind == 'category' && row.item.sourceKind == 'name')
          row.item.sourceKey: oldNames[row.item.sourceKey],
    };
    final categories = <String, Map<String, Object?>>{};
    void plan(String key, String name, String kind, String id, String? parent) {
      if (name.trim().isEmpty || name.trim().runes.length > 80) {
        throw const ApiFailure(
          'stage_category_parent',
          '新分类名称需在 1 到 80 个字以内，请改选已有分类。',
        );
      }
      names[key] = id;
      categories[key] = {
        'source_key': key,
        'name': name.trim(),
        'kind': kind,
        'client_id': id,
        'parent_source_key': parent,
      };
    }

    for (final row in rows) {
      if (row.item.kind != 'category' || row.match != StageMatch.create) {
        continue;
      }
      final key = row.item.sourceKey, kind = row.categoryKind!;
      final parent = row.item.parentName;
      String? parentKey;
      var name = row.name;
      if (parent != null) {
        parentKey = key.substring(0, key.indexOf(' / '));
        name = row.name.substring(parent.length + 3);
        if (!names.containsKey(parentKey)) {
          final existing = _resources
              .where(
                (r) =>
                    r.kind == 'category' &&
                    r.scopeId == scope &&
                    r.categoryKind == kind &&
                    r.parentId == null &&
                    r.name.trim().toLowerCase() == parent.trim().toLowerCase(),
              )
              .toList();
          if (existing.length > 1) {
            throw const ApiFailure(
              'stage_category_parent',
              '有多个同名的一级分类，请为子分类选择已有的对应项。',
            );
          }
          if (existing.isNotEmpty) {
            names[parentKey] = existing.single.id;
          } else {
            plan(
              parentKey,
              parent,
              kind,
              previous[parentKey] ?? _uuid.v4(),
              null,
            );
          }
        }
      }
      plan(key, name, kind, row.target!, parentKey);
    }
    if (categories.isEmpty && previous.isEmpty) return draft;
    template['category_names'] = names;
    mapping['template_mapping'] = template;
    mapping.remove('create_categories');
    if (categories.isNotEmpty) {
      mapping['create_categories'] = [
        for (final cat in categories.values)
          if (cat['parent_source_key'] == null) cat,
        for (final cat in categories.values)
          if (cat['parent_source_key'] != null) cat,
      ];
    }
    return StageImportMappingDraft.parse({...draft.body, 'mapping': mapping});
  }

  /// A concurrent device can create the same category while this screen is
  /// open. Only suggest a unique local match, awaiting explicit confirmation.
  Future<void> _reviewConflict(StageImportLease lease) async {
    _reviewCategories = true;
    final pending = mappingRows
        .where((row) => row.match == StageMatch.create)
        .toList();
    await commands.refreshProjection(lease);
    lease.check();
    var draft = _draft!;
    for (final row in pending) {
      if (row.item.kind != 'category') continue;
      final matches = _sameName(row.item);
      if (matches.length == 1) {
        draft = draft.withChoice(row.item, matches.single);
      }
    }
    await store.saveMappingDraft(lease, _selected!.stageId, draft);
    _draft = draft;
  }

  /// With the capability, only tags need the legacy create-and-sync path.
  Future<void> confirmMapping() => _run((lease) async {
    _requireNetwork();
    if (!mappingComplete) {
      throw const ApiFailure('stage_mapping_incomplete', '还有没选好的项目，选好后再继续。');
    }
    final record = _selected!;
    final template = dataToolsObject(_draft!.mapping['template_mapping'] ?? {});
    final scope = template['scope_id'] as String?;
    final planned = <StageImportNewResource>[];
    final rows = mappingRows;
    if (scope != null && _atomicCategories) {
      final draft = _planCategories(rows, scope);
      await store.saveMappingDraft(lease, record.stageId, draft);
      lease.check();
      _draft = draft;
    }
    for (final row in rows) {
      if (row.item.kind == 'category' && _atomicCategories) continue;
      if (row.match != StageMatch.create || scope == null) continue;
      if (planned.any((item) => item.id == row.target)) continue;
      planned.add(
        StageImportNewResource(
          id: row.target!,
          type: row.item.kind,
          scopeId: scope,
          name: row.name,
          categoryKind: row.categoryKind,
        ),
      );
    }
    if (planned.isNotEmpty) {
      final create = createResources;
      if (create == null) {
        throw const ApiFailure(
          'stage_resources_unavailable',
          '现在还不能新建分类，请先选择已有的分类。',
        );
      }
      _busyLabel = '正在新建分类…';
      _notify();
      await create(lease, planned);
      lease.check();
      for (final item in planned) {
        _created.add(
          StageImportResourceOption(
            id: item.id,
            name: item.name,
            kind: item.type,
            scopeId: item.scopeId,
            categoryKind: item.categoryKind,
          ),
        );
      }
      _createdNames[record.stageId] = [
        for (final item in planned)
          if (item.type == 'category') item.name,
      ];
    }
    _busyLabel = '正在保存…';
    _notify();
    _confirmed.add(record.stageId);
    try {
      await commands.changeMapping(
        lease,
        record.stageId,
        _draft!.mapping,
        _reader!,
      );
    } on ApiFailure catch (error) {
      if (error.code == 'import_category_conflict') {
        await _reviewConflict(lease);
      }
      rethrow;
    }
    await _reloadRecords(lease);
    _clearDetail();
    await _advance(lease);
  });

  // --------------------------------------------------------------- preview

  Future<void> loadMorePreview() {
    if (!_previewHasMore || _busy) return Future.value();
    return _run(_nextPreviewPage, quiet: true);
  }

  Future<void> retryPreview() => _run((lease) async {
    _previewRequested.remove('${_selected!.stageId}:${_selected!.version}');
    await _requestPreview(lease);
  });

  /// One tap imports (D2). The server re-checks the preview hash.
  Future<void> apply() => _run((lease) async {
    _requireNetwork();
    final record = await store.require(lease, _selected!.stageId);
    final jobs = await commands.jobs(lease, record.stageId);
    _jobs = jobs;
    if (jobs.active || jobs.forAction('apply') != null) {
      throw const ApiFailure('stage_job_exists', '这次导入已经在处理了，请稍等。');
    }
    _busyLabel = '正在导入…';
    _notify();
    final totals = _totals;
    _summaries[record.stageId] = StageImportSummary(
      count: previewComplete ? totals.newCount : record.remote!.rowCount,
      expense: previewComplete && !totals.mixedCurrency ? totals.expense : null,
      income: previewComplete && !totals.mixedCurrency ? totals.income : null,
      created: _createdNames[record.stageId] ?? const [],
      batch: totals.batch,
    );
    _selected = await commands.apply(
      lease,
      record.stageId,
      version: record.version,
      previewHash: record.remote!.previewHash!,
    );
    await _reloadRecords(lease);
    await _refreshJobs(lease);
  });

  /// The server rewrites source IDs. Only the confirmed target IDs identify
  /// this batch. Never substitute a date range, which may include other bills.
  Future<Set<String>?> importedBillIds() async {
    final record = _selected;
    if (record == null || step != StageImportStep.done || _busy) return null;
    final generation = _generation;
    Set<String>? result;
    await _run((lease) async {
      final ids = <String>{};
      void collect(Iterable<StageImportPreviewRow> rows) {
        for (final row in rows) {
          if (row.status != 'new' || row.row?.entityType != 'bill') continue;
          final target = row.value['target_entity_id'];
          if (target is! String) throw const FormatException('缺少账单编号');
          ids.add(target);
        }
      }

      var after = 0;
      String? cursor;
      if (_previewVersion == record.version) {
        collect(_previewRows);
        after = _previewRows.lastOrNull?.position ?? 0;
        cursor = _previewCursor;
      }
      while (after < record.remote!.rowCount) {
        final page = await commands.rows(
          lease,
          record.stageId,
          version: record.version,
          after: after,
          cursor: cursor,
        );
        lease.check();
        if (generation != _generation || _selected?.stageId != record.stageId) {
          return;
        }
        collect(page.rows);
        after = page.rows.last.position;
        cursor = page.nextCursor;
      }
      lease.check();
      result = Set.unmodifiable(ids);
    });
    return generation == _generation &&
            _selected?.stageId == record.stageId &&
            step == StageImportStep.done
        ? result
        : null;
  }

  /// Call only after the user confirmed (undo deletes data).
  Future<void> undo([StageImportRecord? target]) => _run((lease) async {
    _requireNetwork();
    if (target != null && target.stageId != _selected?.stageId) {
      _selected = target;
      _clearDetail();
    }
    final record = await store.require(lease, _selected!.stageId);
    final jobs = await commands.jobs(lease, record.stageId);
    _jobs = jobs;
    if (jobs.active || jobs.forAction('undo') != null) {
      throw const ApiFailure('stage_job_exists', '撤销已经在处理了，请稍等。');
    }
    _busyLabel = '正在撤销…';
    _notify();
    _selected = await commands.undo(
      lease,
      record.stageId,
      version: record.version,
      batchId: record.batchId!,
    );
    await _reloadRecords(lease);
    await _refreshJobs(lease);
  });

  /// Call only after the user confirmed. Leaves the ledger untouched.
  Future<void> discard() => _run((lease) async {
    _requireNetwork();
    final plan = await commands.inspectReauthorization(
      lease,
      _selected!.stageId,
    );
    await commands.discard(lease, plan);
    _selected = null;
    _reconnect = false;
    _reconnectBlocked = false;
    _clearDetail();
    _notice = '已放弃这次导入，账本没有变化。';
  });

  /// The single action shown when the login changed since the file was sent.
  Future<void> reconnect() => _run((lease) async {
    _requireNetwork();
    final plan = await commands.inspectReauthorization(
      lease,
      _selected!.stageId,
    );
    if (plan.metadata.status == 'cancelled' ||
        plan.metadata.expired &&
            !{'applied', 'undoing', 'undone'}.contains(plan.metadata.status)) {
      _reconnectBlocked = true;
      throw const ApiFailure(
        'stage_reconnect_expired',
        '这次导入已经过期，不能接着处理了。可以放弃它，再重新选择文件。',
      );
    }
    await commands.confirmReauthorization(lease, plan);
    _reconnect = false;
    _clearDetail();
    await _reloadRecords(lease);
    await _refreshSelected(lease);
    await _advance(lease);
  });

  // ------------------------------------------------------------ diagnostics

  String get diagnostics {
    final record = _selected;
    final remote = record?.remote;
    final lines = <String>[
      '流迹导入诊断',
      '步骤：${step.name}',
      if (record != null) ...[
        '文件：${record.stored.fileName}（${record.stored.expectedBytes} 字节，${record.stored.format}）',
        'stage_id：${record.stageId}',
        'batch_id：${record.batchId ?? '-'}',
        '本机版本：${record.version}，本机副本已清理：${record.localReleased}',
      ],
      if (remote != null)
        '服务器状态：${remote.status}，行数 ${remote.rowCount}，问题 ${remote.errorCount}，'
            '需要对应 ${remote.body['requirements_count'] ?? 0}',
      for (final job in _jobs?.jobs ?? const <StageImportJobMetadata>[])
        '任务 ${job.action}：${job.status}，第 ${job.attempt} 次'
            '${job.errorCode == null ? '' : '，错误码 ${job.errorCode}'}，job_id ${job.jobId}',
      if (_lastFailure != null) '最近一次失败：$_lastFailure',
    ];
    return lines.join('\n');
  }

  String get problemsText {
    final record = _selected;
    return [
      '流迹导入问题清单',
      if (record != null) '文件：${record.stored.fileName}',
      for (final problem in problems)
        '${problem.line == null ? '整个文件' : '第 ${problem.line} 行'}'
            '${problem.field == null ? '' : ' · ${problem.field}'}'
            ' · ${problem.reason}（${problem.code}）',
      if (previewRejected && (_problemsCursor != null || problemDetailsFailed))
        '这份清单只包含已读取的问题。',
      '',
      diagnostics,
    ].join('\n');
  }

  // -------------------------------------------------------------- internals

  bool _inProgress(StageImportRecord record) {
    if (record.localReleased && record.remote == null) return false;
    final status = record.remote?.status;
    if (status == null) return !record.localReleased;
    if ({'applied', 'undone'}.contains(status)) {
      return record.state['projection_version'] != record.version;
    }
    return {
      'uploading',
      'uploaded',
      'parsing',
      'parsed',
      'previewing',
      'ready',
      'applying',
      'undoing',
    }.contains(status);
  }

  bool _requirementsReady(StageImportRecord record) =>
      record.remote?.body['requirements_version'] == record.version;

  void _requireNetwork() {
    if (!_supported) {
      throw const ApiFailure('stage_unsupported', '这台服务器暂时不支持这种导入方式。');
    }
  }

  void _clearDetail() {
    _reader = null;
    _items = [];
    _draft = null;
    _reviewCategories = false;
    _sourceBooksReader = null;
    _sourceBooksPage = null;
    _imageBooks.clear();
    _jobs = null;
    _transientFailures = 0;
    _previewRows.clear();
    _previewBySource.clear();
    _totals = StagePreviewTotals();
    _previewVersion = null;
    _previewCursor = null;
    _previewHasMore = false;
    _problems = null;
    _problemsVersion = null;
    _problemsCursor = null;
    _problemsAfter = 0;
    _problemDetailsFailed = false;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _run(
    Future<void> Function(StageImportLease lease) action, {
    bool quiet = false,
  }) async {
    if (_busy || _disposed) return;
    final generation = _generation;
    _busy = true;
    _busyLabel = null;
    if (!quiet) {
      _message = null;
      _transientFailures = 0;
    }
    _notify();
    StageImportLease? lease;
    try {
      lease = await captureLease();
      lease.check();
      if (generation != _generation) return;
      _supported = lease.supportsStages;
      _atomicCategories = lease.supports('import-create-categories-v1');
      _userScope = lease.data.space.userId;
      _loaded = true;
      await action(lease);
      if (generation == _generation && _transientFailures > 0) {
        _transientFailures = 0;
        _message = null;
      }
    } catch (error, stack) {
      if (generation == _generation &&
          (lease == null || lease.data.isCurrent())) {
        _fail(error, stack);
        // An accepted job may outlive its HTTP response. Re-read the
        // authoritative stage, never auto-submit an apply or undo.
        if (_selected?.batchId != null &&
            error is ApiFailure &&
            (error.offline ||
                (error.status ?? 0) >= 500 ||
                const {
                  'group_pending',
                  'sync_busy',
                  'stage_projection_pending',
                }.contains(error.code))) {
          _transientFailures++;
          _message = _transientFailures < 4
              ? '正在重新连接，稍后会自动更新进度。'
              : '暂时无法更新进度，请检查网络后重试。';
        } else {
          _transientFailures = 0;
        }
      }
    } finally {
      if (generation == _generation) {
        if (lease != null && lease.data.isCurrent()) {
          try {
            await _reloadRecords(lease);
          } catch (_) {
            // A failed local read never turns a remote result into success.
          }
        }
        _busy = false;
        _busyLabel = null;
        _notify();
        _schedulePoll();
      }
    }
  }

  void _fail(Object error, [StackTrace? stack]) {
    // A refusal with its own explanation on the page is not a fault.
    if (error is! ApiFailure || error.offline || (error.status ?? 0) >= 500) {
      store.onProblem?.call(step: 'upload', error: error, stack: stack);
    }
    if (error is ApiFailure) {
      final request = ApiFailure.sanitizedRequestId(error.requestId);
      _lastFailure =
          '${error.code}${error.status == null ? '' : ' HTTP ${error.status}'}'
          '${request == null ? '' : ' request_id $request'}';
      if (_reauthorizationCodes.contains(error.code)) {
        _reconnect = true;
        return;
      }
    } else {
      _lastFailure = error is FormatException
          ? 'format: ${error.message}'
          : error.runtimeType.toString();
    }
    _message = _plainFailure(error);
  }

  static String _plainFailure(Object error) {
    if (error is! ApiFailure) {
      return error is FormatException
          ? '文件或服务器的回复没有通过核对。请换一个文件，或稍后再试。'
          : '这一步没完成，你选好的都还在。再试一次？';
    }
    if (error.offline) return '没有连上服务器。检查网络后再试一次，你选好的都还在。';
    return switch (error.code) {
      'stage_file_too_large' ||
      'stage_file_changed' ||
      'stage_destination_required' ||
      'stage_job_exists' ||
      'stage_image_unavailable' ||
      'stage_image_book_required' ||
      'stage_image_type' ||
      'stage_image_mismatch' ||
      'attachment_too_large' ||
      'stage_mapping_incomplete' ||
      'stage_resources_unavailable' ||
      'stage_resources_timeout' ||
      'stage_resources_rejected' ||
      'stage_reconnect_expired' ||
      'stage_unsupported' => error.message,
      'import_category_conflict' => '账本已有同名分类，请核对更新后的分类再继续。',
      'import_category_plan_invalid' => '分类名称或层级不合适，请改选已有分类。',
      'stage_category_parent' => error.message,
      'sync_busy' => '正在同步账本，请稍后再试。',
      'identity_changed' => '账号有变化，请重新登录后继续。',
      'stage_preview_changed' => '账单有变化，请再看一眼后导入。',
      'stage_projection_pending' ||
      'group_pending' ||
      'stage_projection_unavailable' => '服务器已经处理好了，账本还在更新，稍后会自动刷新。',
      'stage_capacity_exceeded' ||
      'stage_space_full' ||
      'stage_source_limit' => '本机保存的导入文件太多了。请先放弃不需要的导入，再选择文件。',
      _ => '这一步没完成，你选好的都还在。再试一次？',
    };
  }

  Future<void> _reloadRecords(StageImportLease lease) async {
    final rows = await store.list(lease.data.space);
    lease.check();
    _records = rows;
    final id = _selected?.stageId;
    if (id != null) {
      _selected = rows.where((row) => row.stageId == id).firstOrNull;
    }
  }

  Future<void> _refreshJobs(StageImportLease lease) async {
    final record = _selected;
    if (record == null || record.batchId == null) return;
    _jobs = await commands.jobs(lease, record.stageId);
  }

  Future<void> _refreshSelected(StageImportLease lease) async {
    final previous = _selected;
    if (previous == null || previous.batchId == null || !_supported) return;
    var record = await coordinator.refresh(lease, previous.stageId);
    final status = record.remote?.status;
    if ({'applied', 'undone'}.contains(status) &&
        record.state['projection_version'] != record.version) {
      record = await commands.refresh(lease, previous.stageId);
    }
    if (record.version != previous.version ||
        record.remote?.body['requirements_hash'] !=
            previous.remote?.body['requirements_hash']) {
      _clearDetail();
    }
    _selected = record;
    if ((status == 'parsed' && record.remote?.body['preview_job_id'] != null) ||
        {
          'previewing',
          'ready',
          'applying',
          'applied',
          'undoing',
          'failed',
        }.contains(status)) {
      await _refreshJobs(lease);
    }
  }

  Future<void> _tick(StageImportLease lease) async {
    await _refreshSelected(lease);
    await _advance(lease);
  }

  /// Moves forward on its own wherever no decision is needed (D3).
  Future<void> _advance(StageImportLease lease) async {
    final record = _selected;
    if (record == null || !_supported || _reconnect) return;
    final remote = record.remote;
    if (remote == null || remote.status == 'uploading') {
      if (record.localReleased) return;
      _selected = await coordinator.uploadAndSeal(lease, record.stageId);
      await _reloadRecords(lease);
      return;
    }
    if ((remote.sourceReleased || remote.status == 'cancelled') &&
        !record.localReleased) {
      // Automatic housekeeping (D4): allowed once the server copy is gone.
      try {
        _selected = await store.releaseLocalSource(lease, record.stageId);
      } catch (_) {
        // Kept for a later visit; never blocks the visible result.
      }
    }
    switch (remote.status) {
      case 'parsed':
        if (previewRejected) {
          await _loadProblems(lease);
          final onlyUndone =
              problems.isNotEmpty &&
              problems.every((problem) => problem.code == 'previously_undone');
          if (onlyUndone &&
              _requirementsReady(record) &&
              _undonePreviewRetried.add(record.stageId)) {
            if (_reader?.complete != true ||
                _reader!.record.version != record.version) {
              await _loadRequirements(lease);
            }
            final draft = _draft!;
            if (draft.desiredHash != remote.body['mapping_hash']) return;
            // Posting the same preview again replays the previous job. Saving
            // the exact mapping advances the version and queues a fresh parse.
            _selected = await commands.changeMapping(
              lease,
              record.stageId,
              draft.mapping,
              _reader!,
            );
            _confirmed.add(record.stageId);
            _clearDetail();
          }
          return;
        }
        if (!_requirementsReady(record)) return;
        if (_reader?.complete != true ||
            _reader!.record.version != record.version) {
          await _loadRequirements(lease);
        }
        if (_reader!.count == 0 || mappingSaved) {
          if (remote.errorCount > 0) {
            await _loadProblems(lease);
          } else if (remote.body['preview_job_id'] == null) {
            await _requestPreview(lease);
          }
        }
      case 'ready':
        if (_previewVersion != record.version) await _loadPreview(lease);
      case 'failed':
        await _loadProblems(lease);
      case 'cancelled' || 'expired':
        _selected = null;
        _clearDetail();
        _notice = '上次的导入已过期，请重新选择文件。';
    }
  }

  Future<void> _loadRequirements(StageImportLease lease) async {
    final record = await store.require(lease, _selected!.stageId);
    final reader = StageImportRequirementsReader(store, record);
    var draft = _draftFor(record, reader);
    final items = <StageImportRequirement>[];
    while (!reader.complete) {
      final page = await reader.next(lease);
      items.addAll(page.items);
      draft = draft.withPage(page);
    }
    _reader = reader;
    _draft = draft;
    if (lease.supports('import-requirement-stats-v1')) {
      items.sort((a, b) {
        final count = (b.rowCount ?? 0).compareTo(a.rowCount ?? 0);
        return count != 0 ? count : a.position.compareTo(b.position);
      });
    }
    _items = items;
    for (final value
        in draft.mapping['create_categories'] as List? ?? const []) {
      final category = dataToolsObject(value);
      _newKinds[category['client_id'] as String] = category['kind'] as String;
    }
    for (final item in items) {
      if (draft.choice(item) != null) continue;
      final target = _autoTarget(item);
      if (target != null) draft = draft.withChoice(item, target);
    }
    await store.saveMappingDraft(lease, record.stageId, draft);
    lease.check();
    _draft = draft;
    _selected = await store.require(lease, record.stageId);
  }

  StageImportMappingDraft _draftFor(
    StageImportRecord record,
    StageImportRequirementsReader reader,
  ) {
    var draft = _draft ?? record.mappingDraft;
    if (draft != null && draft.matches(record.version, reader.hash)) {
      return draft;
    }
    final previous = record.mappingDraft;
    final reuse =
        previous != null &&
        previous.desiredHash == record.remote?.body['mapping_hash'];
    draft = StageImportMappingDraft.create(
      version: record.version,
      requirementsHash: reader.hash,
      mapping: reuse
          ? previous.mapping
          : dataToolsObject(record.createBody['mapping']),
    );
    if (reuse) {
      draft = StageImportMappingDraft.parse({
        ...draft.body,
        'choices': previous.choices,
        if (previous.body['images'] != null) 'images': previous.body['images'],
      });
    }
    return draft;
  }

  Future<void> _requestPreview(StageImportLease lease) async {
    final record = _selected!;
    final key = '${record.stageId}:${record.version}';
    if (!_previewRequested.add(key)) return;
    try {
      _selected = await commands.requestPreview(
        lease,
        record.stageId,
        _reader!,
      );
    } catch (error) {
      _previewRequested.remove(key);
      if (error is ApiFailure && error.code == 'import_category_conflict') {
        await _reviewConflict(lease);
      }
      rethrow;
    }
    await _refreshJobs(lease);
    if (previewRejected) {
      await _loadProblems(lease);
    } else if (_selected?.remote?.status == 'ready') {
      await _loadPreview(lease);
    }
  }

  Future<void> _loadPreview(StageImportLease lease) async {
    final record = _selected!;
    _previewRows.clear();
    _previewBySource.clear();
    _totals = StagePreviewTotals();
    _previewCursor = null;
    _previewVersion = null;
    _previewHasMore = record.remote!.rowCount > 0;
    if (lease.supports('import-stage-summary-v1')) {
      final batch = await commands.summary(lease, record);
      lease.check();
      _totals.useSummary(batch);
      if (batch.categories.isNotEmpty) {
        _createdNames[record.stageId] = batch.categories;
      }
    }
    _previewVersion = record.version;
    if (!_previewHasMore) return;
    try {
      await _nextPreviewPage(lease);
    } catch (_) {
      _previewVersion = null;
      rethrow;
    }
    if (_totals.batch == null &&
        record.remote!.rowCount <= previewTotalsLimit) {
      while (_previewHasMore && _selected?.version == record.version) {
        await _nextPreviewPage(lease);
      }
    }
  }

  Future<void> _nextPreviewPage(StageImportLease lease) async {
    final record = _selected!;
    if (!_previewHasMore || _previewVersion != record.version) return;
    final page = await commands.rows(
      lease,
      record.stageId,
      version: record.version,
      cursor: _previewCursor,
      after: _previewRows.lastOrNull?.position ?? 0,
    );
    lease.check();
    for (final row in page.rows) {
      _previewRows.add(row);
      _totals.add(row);
      final source = row.value['source_id'];
      if (source is String) _previewBySource[source] = row;
    }
    _previewCursor = page.nextCursor;
    _previewHasMore = page.hasMore;
    _notify();
  }

  Future<void> loadMoreProblems() {
    if (previewRejected && (moreProblems || problemDetailsFailed)) {
      return _run((lease) => _loadProblems(lease, continueReading: true));
    }
    return Future.value();
  }

  Future<void> _loadProblems(
    StageImportLease lease, {
    bool continueReading = false,
  }) async {
    final record = _selected!;
    if (!continueReading && _problemsVersion == record.version) return;
    final remote = record.remote!;
    final rejected = previewRejected;
    final found = <StageProblem>[if (continueReading) ...problems];
    String? cursor = continueReading ? _problemsCursor : null;
    var after = continueReading ? _problemsAfter : 0;
    var failed = false;
    if (rejected) _notify();
    if (remote.rowCount > 0 && (rejected || remote.errorCount > 0)) {
      try {
        var pages = 0;
        StageImportRowsPage page;
        do {
          page = await commands.rows(
            lease,
            record.stageId,
            version: record.version,
            cursor: cursor,
            after: after,
          );
          for (final row in page.rows) {
            for (final error in row.errors) {
              found.add(_problem(error, row.sourceLine));
            }
            if (rejected &&
                const {
                  'source_conflict',
                  'source_modified',
                  'previously_undone',
                }.contains(row.status)) {
              found.add(
                StageProblem(
                  line: row.sourceLine,
                  code: row.status,
                  reason: importErrorReason(row.status),
                ),
              );
            }
          }
          after = page.rows.lastOrNull?.position ?? after;
          cursor = page.nextCursor;
          pages++;
        } while (page.hasMore && found.length < 200 && pages < 40);
      } catch (_) {
        lease.check();
        failed = rejected;
      }
    }
    if (found.isEmpty && remote.status == 'failed') {
      final code = _jobs?.forAction('parse')?.errorCode ?? 'request_failed';
      found.add(StageProblem(code: code, reason: _plainReason(code)));
    }
    if (_problemsVersion != record.version && found.isNotEmpty) {
      final first = found.first;
      store.onProblem?.call(
        step: 'parse',
        code: first.code,
        row: first.line,
        field: first.field,
      );
    }
    _problems = found;
    _problemsVersion = record.version;
    _problemsCursor = rejected ? cursor : null;
    _problemsAfter = rejected ? after : 0;
    _problemDetailsFailed = failed;
  }

  static StageProblem _problem(DataImportError error, int line) {
    final field = error.field;
    final safe =
        field != null && RegExp(r'^[A-Za-z0-9_./一-鿿 -]{1,100}$').hasMatch(field)
        ? field
        : null;
    return StageProblem(
      line: error.row ?? line,
      field: safe,
      code: error.code,
      reason: _plainReason(error.code),
    );
  }

  static String _plainReason(String code) {
    final reason = importErrorReason(code);
    return reason.contains('错误码') || reason.contains('完整导入')
        ? '这里的内容读不出来，请在钱迹里检查后重新导出'
        : reason;
  }

  // ---------------------------------------------------------------- polling

  bool get _needsPolling {
    final record = _selected;
    if (record == null ||
        record.batchId == null ||
        !_visible ||
        _reconnect ||
        !_supported ||
        _disposed) {
      return false;
    }
    if (_transientFailures != 0) return _transientFailures < 4;
    final status = record.remote?.status;
    return {
          'uploaded',
          'parsing',
          'previewing',
          'applying',
          'undoing',
        }.contains(status) ||
        // Automatic next steps (D3) that have not run yet. The tick that first
        // observes a new status may have been spent elsewhere (e.g. the upload
        // step returning after seal); keep ticking until the step has run.
        (status == 'parsed' &&
            !previewRejected &&
            (!_requirementsReady(record) ||
                _reader?.complete != true ||
                _reader!.record.version != record.version ||
                // The job read may see completion after the stage read.
                _jobs?.forAction('preview')?.status == 'succeeded')) ||
        (status == 'ready' && _previewVersion != record.version) ||
        // The job can finish between reading the stage and reading its jobs.
        (status == 'ready' &&
            _jobs?.forAction('apply')?.status == 'succeeded') ||
        (status == 'applied' &&
            _jobs?.forAction('undo')?.status == 'succeeded') ||
        _jobs?.active == true;
  }

  void _cancelPoll() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  void _schedulePoll() {
    _cancelPoll();
    if (!_needsPolling) {
      _pollSince = null;
      _pollStatus = null;
      return;
    }
    final status = _selected?.remote?.status;
    if (status != _pollStatus) {
      _pollStatus = status;
      _pollSince = DateTime.now();
    }
    final elapsed = DateTime.now().difference(_pollSince ?? DateTime.now());
    final delay = _transientFailures > 0
        ? Duration(seconds: 1 << (_transientFailures - 1))
        : elapsed < fastWindow
        ? fastPoll
        : slowPoll;
    _pollTimer = Timer(delay, () {
      _pollTimer = null;
      if (_busy) {
        _schedulePoll();
      } else {
        _run(_tick, quiet: true);
      }
    });
  }
}
