import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/data_tools/data_tools_models.dart';
import '../../data/data_tools/stage_import_commands.dart';
import '../../data/data_tools/stage_import_lease.dart';
import '../../data/data_tools/stage_import_requirements.dart';
import '../../data/data_tools/stage_import_store.dart';
import '../../ui/ui.dart';
import 'stage_import_flow.dart';
import 'stage_import_views.dart';

export 'stage_import_flow.dart'
    show
        StageImportDestination,
        StageImportResourceOption,
        StageImportNewResource,
        StageImportCreateResources,
        StageImportFlow,
        StageImportStep;
export 'stage_import_views.dart' show ImportRecordEntry;

/// 从钱迹导入（完整导入）的整页。Three steps 选文件 → 分类 → 确认, then done.
/// All decisions live in [StageImportFlow]; this widget only renders the
/// current step and forwards taps.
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
    this.createResources,
    this.hideAmounts = false,
    this.onViewBills,
    this.extraRecords = const [],
    this.onMoreRecords,
    this.onUnsupported,
    this.onDone,
    this.visible = true,
    this.actions = const [],
    this.banner,
    this.history,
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
  final StageImportCreateResources? createResources;
  final bool hideAmounts;
  final ValueChanged<Set<String>>? onViewBills;

  /// Older (non-staged) imports, merged into “导入记录”.
  final List<ImportRecordEntry> extraRecords;
  final VoidCallback? onMoreRecords;

  /// The server cannot run complete imports; the page shows the small flow.
  final VoidCallback? onUnsupported;

  /// “查看这些账单” / “返回”. Defaults to closing the page.
  final VoidCallback? onDone;
  final bool visible;

  /// 标题行里“更多”前面的操作，和正文最前面的提示。
  final List<Widget> actions;
  final Widget? banner;

  /// 还没选文件时顶上画的账。
  final Widget? history;
  @override
  State<StageImportPanel> createState() => StageImportPanelState();
}

class StageImportPanelState extends State<StageImportPanel>
    with WidgetsBindingObserver {
  late final StageImportFlow flow = StageImportFlow(
    store: widget.store,
    captureLease: widget.captureLease,
    refreshProjection: widget.refreshProjection,
    chooseFile: widget.chooseFile,
    chooseImage: widget.chooseImage,
    uploadImage: widget.uploadImage,
    createResources: widget.createResources,
    destinations: widget.destinations,
    resources: widget.resources,
  );
  final _scroll = ScrollController();
  String? _authorityKey;
  String _filter = 'all';
  StageImportStep? _lastStep;
  bool _reportedUnsupported = false;
  Future<void>? _initialLoad;

  Future<bool> prepareForUpdate() async =>
      !flow.busy && !widget.store.busy && !flow.hasPendingImageBook;

  Future<bool> stageSource({
    required Uint8List bytes,
    required String fileName,
    required ImportFileKind format,
    String? destinationId,
    bool uploadImmediately = false,
  }) async {
    await _initialLoad;
    if (!mounted) return false;
    return flow.stageSource(
      bytes: bytes,
      fileName: fileName,
      format: format,
      destinationId: destinationId,
      uploadImmediately: uploadImmediately,
    );
  }

  @override
  void initState() {
    super.initState();
    _authorityKey = widget.authorityKey();
    widget.authority.addListener(_authorityChanged);
    WidgetsBinding.instance.addObserver(this);
    flow.addListener(_flowChanged);
    flow.setVisible(widget.visible);
    _scroll.addListener(_maybeLoadMore);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _initialLoad = flow.start();
    });
  }

  @override
  void didUpdateWidget(covariant StageImportPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    flow.updateCatalog(
      destinations: widget.destinations,
      resources: widget.resources,
    );
    flow.setVisible(widget.visible);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    flow.setVisible(
      widget.visible &&
          state != AppLifecycleState.paused &&
          state != AppLifecycleState.hidden,
    );
  }

  @override
  void dispose() {
    widget.authority.removeListener(_authorityChanged);
    WidgetsBinding.instance.removeObserver(this);
    flow
      ..removeListener(_flowChanged)
      ..dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _authorityChanged() {
    final key = widget.authorityKey();
    if (key == _authorityKey || !mounted) return;
    _authorityKey = key;
    flow.resetForAuthority();
  }

  void _flowChanged() {
    if (!mounted) return;
    final step = flow.step;
    if (step == StageImportStep.unsupported &&
        flow.loaded &&
        !_reportedUnsupported) {
      _reportedUnsupported = true;
      widget.onUnsupported?.call();
    }
    if (step != _lastStep) {
      _lastStep = step;
      _filter = 'all';
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
    setState(() {});
  }

  void _maybeLoadMore() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 600 &&
        flow.step == StageImportStep.preview &&
        flow.previewHasMore &&
        !flow.busy) {
      flow.loadMorePreview();
    }
  }

  Future<void> _done() async {
    if (flow.step == StageImportStep.done && widget.onViewBills != null) {
      final owner = widget.authorityKey();
      final ids = await flow.importedBillIds();
      if (!mounted ||
          ids == null ||
          owner == null ||
          owner != widget.authorityKey()) {
        return;
      }
      if (ids.isEmpty) {
        showFtToast(context, '这次没有新增账单');
        return;
      }
      widget.onViewBills!(ids);
      return;
    }
    final done = widget.onDone;
    if (done != null) {
      done();
    } else {
      Navigator.maybePop(context);
    }
  }

  Future<void> _copy(String text, String toast) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showFtToast(context, toast);
  }

  Future<void> _chooseAgain() async {
    flow.startOver();
    await flow.choose();
  }

  Future<void> _pickBook() async {
    final picked = await showStageBookSheet(
      context,
      title: '导入到哪个账本',
      selected: flow.destination?.id,
      books: [for (final book in flow.destinations) (book.id, book.name)],
    );
    if (picked != null) flow.setDestination(picked);
  }

  Future<void> _pickTarget(StageMappingRow row) async {
    final picked = await showStageTargetSheet(context, flow: flow, row: row);
    if (picked == null) return;
    if (picked.target != null) {
      if (picked.target != row.target || row.match == StageMatch.create) {
        await flow.pick(row.item, picked.target!);
      }
    } else if (row.match != StageMatch.create || picked.newKind != null) {
      await flow.pickNew(row.item, kind: picked.newKind);
    }
  }

  Future<void> _pickImageBook(StageImportRequirement item) async {
    final books = <(String, String)>[
      for (final book in flow.destinations) (book.id, '流迹账本：${book.name}'),
      for (final book in flow.sourceBooksPage?.items ?? const [])
        (book.sourceId, '钱迹账本：${book.name}'),
    ];
    final picked = await showStageBookSheet(
      context,
      title: '这张图片属于哪个账本',
      selected: flow.imageBook(item),
      books: books,
      footer: flow.sourceBooksComplete
          ? null
          : FtPad(
              top: FlowSpace.x2,
              child: Builder(
                builder: (sheet) => FtTextAction(
                  flow.sourceBooksPage == null ? '读取文件里的账本' : '继续读取文件里的账本',
                  onPressed: () {
                    Navigator.pop(sheet);
                    flow.loadSourceBooks();
                  },
                ),
              ),
            ),
    );
    if (picked != null) flow.setImageBook(item, picked);
  }

  Future<void> _undo([StageImportRecord? record]) async {
    final count =
        flow.summary?.count ?? (record ?? flow.selected)?.remote?.rowCount;
    final categories = flow.includesCategoryPlan(record ?? flow.selected)
        ? '未被使用或修改的新分类也会删除。'
        : '新建的分类会保留。';
    final confirmed = await showFtConfirm(
      context,
      title: '撤销这次导入？',
      message:
          '会删除这次导入的${count == null ? '' : ' $count 笔'}账单。$categories'
          '如果其中有账单在导入后被你改过，撤销会停下，账本保持不变。',
      confirm: '撤销导入',
    );
    if (confirmed) await flow.undo(record);
  }

  Future<void> _discard() async {
    final confirmed = await showFtConfirm(
      context,
      title: '放弃这次导入？',
      message: '会删掉这次还没导入的文件和你做的选择。账本不会有任何变化。',
      confirm: '放弃导入',
    );
    if (confirmed) await flow.discard();
  }

  Future<void> _menu(String action) async {
    switch (action) {
      case 'change':
        flow.startOver();
      case 'format':
        final kind = await showStageFormatSheet(
          context,
          selected: flow.manualFormat,
        );
        flow.setManualFormat(kind);
      case 'copy':
        await _copy(flow.diagnostics, '已复制诊断信息');
      case 'discard':
        await _discard();
    }
  }

  List<ImportRecordEntry> get _records {
    final extra = {
      for (final entry in widget.extraRecords)
        if (entry.batchId != null) entry.batchId!: entry,
    };
    final stageBatches = <String>{};
    final entries = <ImportRecordEntry>[];
    for (final record in flow.records) {
      if (record.batchId != null) stageBatches.add(record.batchId!);
      final other = extra[record.batchId];
      final status = other?.remoteStatus == 'undone'
          ? 'undone'
          : record.remote?.status;
      final current = record.stageId == flow.selected?.stageId;
      final resumable =
          !current &&
          !record.localReleased &&
          !{'cancelled', 'expired'}.contains(status);
      entries.add(
        ImportRecordEntry(
          id: record.stageId,
          title: record.stored.fileName,
          time: record.stored.createdAt,
          status: importStatusLabel(status),
          keptCategories: other?.keptCategories ?? 0,
          count: other?.count != null && {'applied', 'undone'}.contains(status)
              ? other?.count
              : (record.remote?.rowCount ?? 0) > 0
              ? record.remote!.rowCount
              : null,
          batchId: record.batchId,
          onTap: resumable || (status == 'applied' && !current)
              ? () => flow.resume(record)
              : null,
          onUndo: status == 'applied' && !current ? () => _undo(record) : null,
        ),
      );
    }
    for (final entry in widget.extraRecords) {
      if (entry.batchId != null && stageBatches.contains(entry.batchId)) {
        continue;
      }
      entries.add(entry);
    }
    entries.sort((a, b) => b.time.compareTo(a.time));
    return entries;
  }

  Widget _more() {
    final step = flow.step;
    return FtMenuButton<String>(
      key: const Key('import-menu'),
      tooltip: '更多',
      icon: const Icon(Icons.more_horiz_rounded),
      enabled: !flow.busy,
      onSelected: _menu,
      itemBuilder: (context) => [
        if (flow.selected != null)
          const PopupMenuItem(value: 'change', child: Text('换一个文件')),
        if (step == StageImportStep.choose)
          const PopupMenuItem(value: 'format', child: Text('指定文件格式')),
        const PopupMenuItem(value: 'copy', child: Text('复制诊断信息')),
        if (flow.canDiscard)
          const PopupMenuItem(value: 'discard', child: Text('放弃这次导入')),
      ],
    );
  }

  static const _steps = [
    FtOption(0, '选文件'),
    FtOption(1, '分类'),
    FtOption(2, '确认'),
  ];

  /// 三步里现在是第几步；点“选文件”可以换一个，其他步要按顺序来。
  void _toStep(int step) {
    final now = flow.stepIndex;
    if (step == now || flow.busy) return;
    if (step == 0) {
      flow.startOver();
    } else if (step == 2 && flow.mappingComplete) {
      flow.confirmMapping();
    } else {
      showFtToast(
        context,
        step < now
            ? '分类已经定了，要重新对就换个文件再来'
            : now == 0
            ? '先选一个文件'
            : '还有没选好的分类',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final view = StageViews(
      context: context,
      flow: flow,
      records: _records,
      filter: _filter,
      onFilter: (value) {
        setState(() => _filter = value);
        if (flow.previewHasMore) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _maybeLoadMore();
          });
        }
      },
      onChoose: flow.step == StageImportStep.choose
          ? flow.choose
          : _chooseAgain,
      onPickBook: _pickBook,
      onPickTarget: _pickTarget,
      onPickImageBook: _pickImageBook,
      onCopyProblems: () => _copy(flow.problemsText, '已复制问题清单'),
      onUndo: _undo,
      onDiscard: _discard,
      onDone: _done,
      hideAmounts: widget.hideAmounts,
      onMoreRecords: widget.onMoreRecords,
      history: widget.history,
    ).build();
    final step = flow.step;
    final waiting = {
      StageImportStep.loading,
      StageImportStep.unsupported,
    }.contains(step);
    return FtTopPage(
      title: '导入',
      listKey: const Key('import-scroll'),
      controller: _scroll,
      id: step == StageImportStep.applying ? StageImportStep.preview : step,
      actions: [...widget.actions, if (!waiting) _more()],
      figure: view.figure,
      picture: view.picture,
      options: waiting || flow.stepIndex > 2
          ? null
          : FtOptions<int>(
              key: const Key('import-steps'),
              options: _steps,
              selected: flow.stepIndex,
              onSelected: _toStep,
            ),
      bottom: view.bottom,
      slivers: [
        SliverList.list(
          children: [
            ?widget.banner,
            if (flow.message != null)
              FtBanner(
                key: const Key('import-message'),
                message: flow.message!,
                danger: true,
                action: flow.canRetryStatus ? '重试' : null,
                onAction: flow.canRetryStatus && !flow.busy
                    ? flow.retryStatus
                    : null,
                onClose: flow.canRetryStatus ? null : flow.dismissMessage,
              )
            else if (flow.notice != null)
              FtBanner(
                key: const Key('import-notice'),
                message: flow.notice!,
                onClose: flow.dismissMessage,
              ),
            ...view.children,
          ],
        ),
        ...view.slivers,
      ],
    );
  }
}
