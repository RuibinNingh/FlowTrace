import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../data/data_tools/data_tools_models.dart';
import '../../data/data_tools/stage_import_draft.dart';
import '../../data/data_tools/stage_import_mutation_models.dart';
import '../../data/data_tools/stage_import_requirements.dart';
import '../../data/data_tools/stage_import_store.dart';
import '../../data/data_tools/stage_import_summary.dart';
import '../../domain/search/note_text.dart';
import '../../ui/ui.dart';
import '../shared/money_format.dart';
import 'stage_import_flow.dart';

/// One step of the import screen: scrollable content plus an optional fixed
/// bottom action bar.
final class StageView {
  const StageView(this.children, {this.bottom});
  final List<Widget> children;
  final Widget? bottom;
}

/// A row of the merged “导入记录” list (complete imports and older ones).
final class ImportRecordEntry {
  const ImportRecordEntry({
    required this.id,
    required this.title,
    required this.time,
    required this.status,
    this.count,
    this.keptCategories = 0,
    this.remoteStatus,
    this.batchId,
    this.onTap,
    this.onUndo,
  });
  final String id, title, status;
  final DateTime time;
  final int? count;
  final int keptCategories;
  final String? remoteStatus;
  final String? batchId;
  final VoidCallback? onTap, onUndo;
}

// ------------------------------------------------------------------ helpers

String stageSize(int bytes) {
  if (bytes < 1024) return '$bytes 字节';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

String stageTime(DateTime value) {
  final local = value.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${local.month}月${local.day}日 ${two(local.hour)}:${two(local.minute)}';
}

String stageDay(String date) {
  final parts = date.split('-');
  if (parts.length != 3) return date;
  return '${int.tryParse(parts[1]) ?? parts[1]}月${int.tryParse(parts[2]) ?? parts[2]}日';
}

String stageDateRange(String? first, String? last) {
  if (first == null || last == null) return '';
  String full(String date) {
    final parts = date.split('-');
    return parts.length == 3
        ? '${parts[0]}年${int.tryParse(parts[1])}月${int.tryParse(parts[2])}日'
        : date;
  }

  return first == last ? full(first) : '${full(first)} – ${full(last)}';
}

/// Amount with thousands separators, e.g. `12,345.60`.
String stageAmount(Money money) => _groupAmount(money.display());

String _groupAmount(String text) {
  final negative = text.startsWith('-');
  final body = negative ? text.substring(1) : text;
  final dot = body.indexOf('.');
  final integer = dot < 0 ? body : body.substring(0, dot);
  final decimals = dot < 0 ? '' : body.substring(dot);
  final grouped = StringBuffer();
  for (var i = 0; i < integer.length; i++) {
    if (i > 0 && (integer.length - i) % 3 == 0) grouped.write(',');
    grouped.write(integer[i]);
  }
  return '${negative ? '−' : ''}$grouped$decimals';
}

String stageMoney(Money money) =>
    '${MoneyFormat.symbol(money.currency)}${stageAmount(money)}';

String stageRecordStatus(StageImportRecord record) =>
    importStatusLabel(record.remote?.status);

String importStatusLabel(String? status) => switch (status) {
  null || 'uploading' || 'uploaded' || 'parsing' => '正在读取',
  'parsed' => '待核对分类',
  'previewing' || 'ready' => '待确认导入',
  'applying' => '正在导入',
  'applied' => '已导入',
  'undoing' => '正在撤销',
  'undone' => '已撤销',
  'failed' => '没有读出来',
  'cancelled' => '已放弃',
  _ => '已过期',
};

String _billLabel(Object? type) => switch (type) {
  'expense' => '支出',
  'income' => '收入',
  'transfer' => '转账',
  'credit_repayment' => '信用卡还款',
  'refund' => '退款',
  'reimbursement' => '报销回款',
  'loan_borrow' => '借入',
  'loan_lend' => '借出',
  'loan_collect' => '收债',
  'loan_repay' => '还债',
  'balance_adjustment' => '余额调整',
  _ => '账单',
};

String _entityLabel(String type) => switch (type) {
  'book' => '账本',
  'account' => '账户',
  'category' => '分类',
  'tag' => '标签',
  'budget' => '预算',
  _ => '记录',
};

// ------------------------------------------------------------- building blocks

class StageLead extends StatelessWidget {
  const StageLead(this.title, {this.text, this.label, super.key});
  final String title;
  final String? text, label;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Padding(
      padding: ftPagePadding(context, top: FlowSpace.x6, bottom: FlowSpace.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null) ...[
            FtLabel(label!),
            const SizedBox(height: FlowSpace.x2),
          ],
          Semantics(
            container: true,
            header: true,
            child: Text(
              title,
              style: FlowText.leadSmall.copyWith(color: t.ink),
            ),
          ),
          if (text != null) ...[
            const SizedBox(height: FlowSpace.x2),
            Text(text!, style: FlowText.body.copyWith(color: t.ink2)),
          ],
        ],
      ),
    );
  }
}

class StageFileStrip extends StatelessWidget {
  const StageFileStrip({
    required this.name,
    required this.detail,
    this.action,
    this.onAction,
    super.key,
  });
  final String name, detail;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Padding(
      padding: ftPagePadding(context, bottom: FlowSpace.x2),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: FlowSpace.x3),
        decoration: BoxDecoration(
          border: Border.symmetric(horizontal: BorderSide(color: t.line)),
        ),
        child: Row(
          children: [
            Icon(Icons.description_outlined, size: 22, color: t.ink2),
            const SizedBox(width: FlowSpace.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FlowText.bodyStrong.copyWith(color: t.ink),
                  ),
                  Text(
                    detail,
                    style: FlowText.captionSmall.copyWith(
                      color: t.ink2,
                      fontFeatures: FlowText.tabular,
                    ),
                  ),
                ],
              ),
            ),
            if (action != null) FtTextAction(action!, onPressed: onAction),
          ],
        ),
      ),
    );
  }
}

class _DropZone extends StatelessWidget {
  const _DropZone({required this.busy, required this.onChoose});
  final bool busy;
  final VoidCallback? onChoose;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Padding(
      padding: ftPagePadding(context),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(FlowRadius.dialog),
          onTap: busy ? null : onChoose,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: FlowSpace.x6,
              vertical: FlowSpace.x8,
            ),
            decoration: BoxDecoration(
              border: Border.all(color: t.lineStrong, width: 1.5),
              borderRadius: BorderRadius.circular(FlowRadius.dialog),
            ),
            child: Column(
              children: [
                Icon(Icons.upload_file_outlined, size: 30, color: t.ink2),
                const SizedBox(height: FlowSpace.x3),
                Text(
                  '选择钱迹导出的文件',
                  style: FlowText.bodyStrong.copyWith(color: t.ink),
                ),
                const SizedBox(height: FlowSpace.x1),
                Text(
                  'Excel 或 CSV，最大 50 MB',
                  style: FlowText.caption.copyWith(color: t.ink2),
                ),
                const SizedBox(height: FlowSpace.x4),
                FtButton(
                  '选择文件',
                  key: const Key('import-choose-file'),
                  busy: busy,
                  onPressed: onChoose,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HowTo extends StatefulWidget {
  const _HowTo();
  @override
  State<_HowTo> createState() => _HowToState();
}

class _HowToState extends State<_HowTo> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final steps = [
      '在钱迹里找到导出账单的功能，导出为 Excel 或 CSV 文件。',
      '把文件传到这台设备，比如用微信文件传输助手、网盘或数据线。',
      '回到这里，点“选择文件”。',
    ];
    return Padding(
      padding: ftPagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FtListItem(
            key: const Key('import-howto'),
            title: '怎样从钱迹导出文件？',
            chevron: false,
            trailing: AnimatedRotation(
              turns: _open ? .5 : 0,
              duration: FlowMotion.of(context, FlowMotion.fast),
              child: Icon(Icons.expand_more_rounded, size: 20, color: t.ink3),
            ),
            onTap: () => setState(() => _open = !_open),
          ),
          AnimatedSize(
            duration: FlowMotion.of(context, FlowMotion.base),
            curve: FlowMotion.ease,
            alignment: Alignment.topCenter,
            child: !_open
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(
                      top: FlowSpace.x3,
                      bottom: FlowSpace.x2,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < steps.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: FlowSpace.x2,
                            ),
                            child: Text(
                              '${i + 1}. ${steps[i]}',
                              style: FlowText.body.copyWith(color: t.ink),
                            ),
                          ),
                        Text(
                          '功能和菜单的名称以你用的钱迹版本为准。',
                          style: FlowText.caption.copyWith(color: t.ink2),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class StageRecords extends StatelessWidget {
  const StageRecords({
    required this.entries,
    this.onMore,
    this.busy = false,
    super.key,
  });
  final List<ImportRecordEntry> entries;
  final VoidCallback? onMore;
  final bool busy;
  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FtSectionHeader(
          '导入记录',
          action: onMore == null ? null : '加载更多',
          onAction: busy ? null : onMore,
        ),
        FtGroup(
          children: [
            for (final entry in entries)
              FtListItem(
                key: ValueKey('import-record-${entry.id}'),
                title: entry.title,
                subtitle: [
                  stageTime(entry.time),
                  if (entry.keptCategories > 0)
                    '保留 ${entry.keptCategories} 个分类',
                  if (entry.count != null) '${entry.count} 笔',
                ].join(' · '),
                value: entry.status,
                chevron: entry.onTap != null && entry.onUndo == null,
                onTap: busy ? null : entry.onTap,
                trailing: entry.onUndo == null
                    ? null
                    : FtTextAction(
                        '撤销',
                        key: ValueKey('import-record-undo-${entry.id}'),
                        onPressed: busy ? null : entry.onUndo,
                      ),
              ),
          ],
        ),
      ],
    );
  }
}

class _CheckMark extends StatelessWidget {
  const _CheckMark();
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: FlowMotion.of(context, const Duration(milliseconds: 780)),
      builder: (context, value, _) {
        final grow = Curves.easeOutBack.transform(math.min(1, value / .46));
        final draw = FlowMotion.ease.transform(
          ((value - .46) / .54).clamp(0, 1).toDouble(),
        );
        return Transform.scale(
          scale: grow,
          child: SizedBox(
            width: 64,
            height: 64,
            child: CustomPaint(
              painter: _CheckPainter(
                progress: draw,
                fill: t.accent,
                stroke: t.onAccent,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CheckPainter extends CustomPainter {
  _CheckPainter({
    required this.progress,
    required this.fill,
    required this.stroke,
  });
  final double progress;
  final Color fill, stroke;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    canvas.drawCircle(center, size.width / 2, Paint()..color = fill);
    if (progress <= 0) return;
    final path = Path()
      ..moveTo(size.width * .31, size.height * .52)
      ..lineTo(size.width * .44, size.height * .65)
      ..lineTo(size.width * .69, size.height * .38);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.progress != progress || old.fill != fill || old.stroke != stroke;
}

Widget _buttons(BuildContext context, List<Widget> children) => Padding(
  padding: ftPagePadding(context, top: FlowSpace.x6),
  child: Wrap(
    spacing: FlowSpace.x3,
    runSpacing: FlowSpace.x2,
    alignment: WrapAlignment.center,
    children: children,
  ),
);

Widget _actionStack(Widget primary, Widget? secondary) => Column(
  mainAxisSize: MainAxisSize.min,
  crossAxisAlignment: CrossAxisAlignment.stretch,
  children: [
    primary,
    if (secondary != null) ...[const SizedBox(height: FlowSpace.x1), secondary],
  ],
);

// -------------------------------------------------------------------- views

String _newCategorySummary(List<String> names) => names.length > 3
    ? '新建 ${names.length} 个分类'
    : '新建分类${names.map((name) => '「$name」').join()}';

/// Builds every step. Stateless: all state lives in [StageImportFlow] (and the
/// panel keeps the preview filter).
final class StageViews {
  const StageViews({
    required this.context,
    required this.flow,
    required this.records,
    required this.filter,
    required this.onFilter,
    required this.onChoose,
    required this.onPickBook,
    required this.onPickTarget,
    required this.onPickImageBook,
    required this.onCopyProblems,
    required this.onUndo,
    required this.onDiscard,
    required this.onDone,
    this.hideAmounts = false,
    this.onMoreRecords,
  });
  final BuildContext context;
  final StageImportFlow flow;
  final List<ImportRecordEntry> records;
  final String filter;
  final ValueChanged<String> onFilter;
  final VoidCallback onChoose, onPickBook, onCopyProblems, onUndo, onDiscard;
  final VoidCallback onDone;
  final bool hideAmounts;
  final VoidCallback? onMoreRecords;
  final void Function(StageMappingRow row) onPickTarget;
  final void Function(StageImportRequirement item) onPickImageBook;

  FlowTokens get t => context.ft;

  StageView build() => switch (flow.step) {
    StageImportStep.loading => StageView([
      Padding(
        padding: ftPagePadding(context, top: FlowSpace.x12),
        child: const Center(child: CircularProgressIndicator()),
      ),
    ]),
    StageImportStep.unsupported => const StageView([
      FtEmpty(title: '这台服务器还不支持从钱迹导入', message: '请更新服务器后再试，选好的文件不会丢。'),
    ]),
    StageImportStep.choose => _choose(),
    StageImportStep.reading => _reading(),
    StageImportStep.problems => _problems(),
    StageImportStep.mapping => _mapping(),
    StageImportStep.checking => _checking(),
    StageImportStep.preview || StageImportStep.applying => _preview(),
    StageImportStep.done => _done(),
    StageImportStep.undoing => _progress('正在撤销…', '不用离开这个页面。', [
      ('删除这次导入的账单', FtProgressState.running),
      ('更新账本', FtProgressState.waiting),
    ]),
    StageImportStep.undone => _undone(),
    StageImportStep.reconnect => _reconnect(),
  };

  Widget get _records =>
      StageRecords(entries: records, onMore: onMoreRecords, busy: flow.busy);

  StageView _choose() {
    if (flow.destinations.isEmpty) {
      return StageView([
        const FtEmpty(
          title: '还没有可以导入的账本',
          message: '先在“我的 → 账本”里新建一个账本，再回来导入。',
        ),
        _records,
      ]);
    }
    return StageView([
      const StageLead('把钱迹的账单搬进流迹', text: '选好文件后，流迹会自动读取、对好分类。你只需要看一眼，再点一次导入。'),
      _DropZone(busy: flow.busy, onChoose: onChoose),
      const SizedBox(height: FlowSpace.x6),
      FtGroup(
        children: [
          FtListItem(
            key: const Key('import-book'),
            title: '导入到',
            value: flow.destination?.name ?? '请选择',
            onTap: flow.busy || flow.destinations.length < 2
                ? null
                : onPickBook,
          ),
        ],
      ),
      const _HowTo(),
      if (flow.manualFormat != null)
        Padding(
          padding: ftPagePadding(context, top: FlowSpace.x2),
          child: Text(
            '文件格式：${flow.manualFormat!.label}',
            style: FlowText.caption.copyWith(color: t.ink2),
          ),
        ),
      _records,
    ]);
  }

  StageView _progress(
    String title,
    String text,
    List<(String, FtProgressState)> items, {
    double? progress,
    List<Widget> extra = const [],
  }) {
    final record = flow.selected;
    return StageView([
      if (record != null) ...[
        const SizedBox(height: FlowSpace.x5),
        StageFileStrip(
          name: record.stored.fileName,
          detail: stageSize(record.stored.expectedBytes),
        ),
      ],
      StageLead(title, text: text),
      Padding(
        padding: ftPagePadding(context),
        child: FtProgressList(items: items, progress: progress),
      ),
      ...extra,
    ]);
  }

  StageView _reading() {
    final remote = flow.remote;
    final status = remote?.status;
    final uploading = remote == null || status == 'uploading';
    final parsing = status == 'uploaded' || status == 'parsing';
    final rows = remote?.rowCount ?? 0;
    final fraction = remote == null
        ? .05
        : uploading
        ? .05 + .35 * remote.receivedBytes / remote.expectedBytes
        : status == 'uploaded'
        ? .45
        : parsing
        ? .6
        : .85;
    return _progress('正在读取…', '一般几秒钟，不用离开这个页面。', [
      ('上传文件', uploading ? FtProgressState.running : FtProgressState.done),
      (
        rows > 0 ? '读取账单　$rows 笔' : '读取账单',
        uploading
            ? FtProgressState.waiting
            : parsing
            ? FtProgressState.running
            : FtProgressState.done,
      ),
      (
        '对照你的分类',
        uploading || parsing
            ? FtProgressState.waiting
            : FtProgressState.running,
      ),
    ], progress: fraction);
  }

  StageView _checking() {
    final failed = flow.previewFailed;
    return _progress(
      failed ? '核对账单没有完成' : '正在核对账单…',
      failed ? '你选好的分类都还在。再试一次？' : '检查重复的账单和退款关联，不用离开这个页面。',
      [
        ('保存分类对应', FtProgressState.done),
        ('检查重复和退款', failed ? FtProgressState.waiting : FtProgressState.running),
        ('准备预览', FtProgressState.waiting),
      ],
      extra: [
        if (failed)
          _buttons(context, [
            FtButton('再试一次', busy: flow.busy, onPressed: flow.retryPreview),
          ]),
      ],
    );
  }

  StageView _problems() {
    final record = flow.selected!;
    final problems = flow.problems;
    final lines = problems.map((p) => p.line).whereType<int>().toSet();
    final rejected = flow.previewRejected;
    final String title, description;
    if (rejected) {
      title = '这批账单暂时无法导入';
      if (problems.isNotEmpty) {
        description = '请按下面的行号和原因核对原文件及相关账单。';
      } else if (flow.busy) {
        description = '核对已完成，正在读取原因。';
      } else if (flow.problemDetailsFailed) {
        description = '暂时读不到原因，可以重试。';
      } else if (flow.moreProblems) {
        description = '点「继续查找」查看需要核对的账单。';
      } else {
        description = '请核对原文件和流迹里之前导入的账单。';
      }
    } else if (lines.isNotEmpty) {
      title = '有 ${lines.length} 行读不出来';
      description = '为了不让账单缺一块，这个文件先不导入。在钱迹里改好这些地方后重新导出，再选新文件就可以。';
    } else {
      title = '这个文件没有读出来';
      description = '请确认选的是钱迹直接导出的文件，没有被其他软件改过，然后重新选择。';
    }
    return StageView(
      [
        StageLead(title, text: description),
        StageFileStrip(
          name: record.stored.fileName,
          detail: (record.remote?.rowCount ?? 0) > 0
              ? '共 ${record.remote!.rowCount} 行'
              : stageSize(record.stored.expectedBytes),
        ),
        if (problems.isNotEmpty) ...[
          FtSectionHeader(
            !rejected
                ? '需要修改的地方'
                : problems.length > 100
                ? '需要核对的账单（前 100 项）'
                : '需要核对的账单',
          ),
          FtGroup(
            children: [
              for (final problem in problems.take(100))
                FtListItem(
                  title: [
                    problem.line == null ? '整个文件' : '第 ${problem.line} 行',
                    ?problem.field,
                  ].join(' · '),
                  subtitle: problem.reason,
                ),
            ],
          ),
        ],
        if (rejected && (flow.problemDetailsFailed || flow.moreProblems))
          _buttons(context, [
            FtButton.text(
              flow.problemDetailsFailed ? '重试读取原因' : '继续查找',
              onPressed: flow.busy ? null : flow.loadMoreProblems,
            ),
          ]),
      ],
      bottom: FtActionBar(
        button: _actionStack(
          FtButton(
            '重新选择文件',
            key: const Key('import-restart'),
            expand: true,
            busy: flow.busy,
            onPressed: onChoose,
          ),
          !rejected || problems.isNotEmpty
              ? FtButton.text(
                  '复制问题清单',
                  icon: Icons.copy_rounded,
                  onPressed: onCopyProblems,
                )
              : null,
        ),
      ),
    );
  }

  StageView _mapping() {
    final record = flow.selected!;
    final rows = flow.mappingRows;
    int count(StageMatch match) => rows.where((r) => r.match == match).length;
    final missing = count(StageMatch.missing);
    final onlyCategories = rows.every((r) => r.item.kind == 'category');
    final noun = onlyCategories ? ' 个分类' : ' 项';
    final parts = [
      if (count(StageMatch.same) > 0) '${count(StageMatch.same)} 个同名直接对应',
      if (count(StageMatch.similar) > 0) '${count(StageMatch.similar)} 个按相近的对应',
      if (count(StageMatch.create) > 0) '${count(StageMatch.create)} 个会新建',
      if (count(StageMatch.user) > 0) '${count(StageMatch.user)} 个是你选的',
    ];
    final groups = <(String, List<StageMappingRow>)>[
      (
        '支出分类',
        rows
            .where(
              (r) => r.item.kind == 'category' && r.categoryKind == 'expense',
            )
            .toList(),
      ),
      (
        '收入分类',
        rows
            .where(
              (r) => r.item.kind == 'category' && r.categoryKind == 'income',
            )
            .toList(),
      ),
      (
        '分类',
        rows
            .where((r) => r.item.kind == 'category' && r.categoryKind == null)
            .toList(),
      ),
      ('账户', rows.where((r) => r.item.kind == 'account').toList()),
      ('标签', rows.where((r) => r.item.kind == 'tag').toList()),
      (
        '账本',
        rows.where((r) => {'scope', 'resource'}.contains(r.item.kind)).toList(),
      ),
    ];
    final images = rows.where((r) => r.item.kind == 'image').toList();
    final remote = record.remote!;
    return StageView(
      [
        StageLead(
          missing > 0 ? '还有 $missing 个需要你选' : '${rows.length}$noun已经对好了',
          text: [
            if (parts.isNotEmpty) parts.join('，'),
            missing > 0 ? '点一下就能选。' : '不合适的，点一下就能改。',
          ].join('。'),
        ),
        StageFileStrip(
          name: record.stored.fileName,
          detail: remote.rowCount > 0
              ? '${remote.rowCount} 笔'
              : stageSize(record.stored.expectedBytes),
          action: '换文件',
          onAction: flow.busy ? null : flow.startOver,
        ),
        for (final (title, items) in groups)
          if (items.isNotEmpty) ...[
            FtSectionHeader(title, caption: '${items.length} 个'),
            FtGroup(children: [for (final row in items) _mappingRow(row)]),
          ],
        if (images.isNotEmpty) ...[
          FtSectionHeader('账单图片', caption: '${images.length} 张'),
          FtGroup(children: [for (final row in images) _imageRow(row)]),
        ],
      ],
      bottom: FtActionBar(
        button: FtButton(
          flow.busyLabel ?? '确认分类，预览账单',
          key: const Key('import-confirm-mapping'),
          expand: true,
          busy: flow.busy,
          onPressed: flow.mappingComplete ? flow.confirmMapping : null,
        ),
        caption: '到这一步都不会改动你的账本',
      ),
    );
  }

  String _sum(StageCurrencySum sum, String kind, {bool code = false}) {
    if (hideAmounts) return '••••';
    if (sum.amounts[kind] == BigInt.zero) return '—';
    final prefix = code ? '${sum.currency} ' : MoneyFormat.symbol(sum.currency);
    return '$prefix${_groupAmount(sum.display(kind))}';
  }

  Widget _mappingRow(StageMappingRow row) {
    final item = row.item;
    final (tag, tone) = switch (row.match) {
      StageMatch.same => ('同名', FtTagTone.neutral),
      StageMatch.similar => ('相近', FtTagTone.neutral),
      StageMatch.create => ('将新建', FtTagTone.accent),
      StageMatch.user => ('你选的', FtTagTone.neutral),
      StageMatch.missing => ('需要选择', FtTagTone.danger),
    };
    final source = item.sourceKind == 'name'
        ? row.name
        : '${row.name} · 第 ${item.firstLine} 行';
    final target = row.targetName;
    final stats = item.totals;
    final secondary = [
      if (item.rowCount != null) '${item.rowCount} 笔',
      if (!hideAmounts)
        for (final sum in stats) _sum(sum, 'amount', code: stats.length > 1),
      if (hideAmounts && stats.isNotEmpty) '••••',
    ].join(' · ');
    return InkWell(
      key: ValueKey('map-${stageRequirementKey(item)}'),
      onTap: flow.busy ? null : () => onPickTarget(row),
      child: Container(
        constraints: const BoxConstraints(minHeight: 54),
        padding: const EdgeInsets.symmetric(vertical: FlowSpace.x2),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: t.line)),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 4,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    source,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: FlowText.body.copyWith(color: t.ink),
                  ),
                  if (secondary.isNotEmpty)
                    Text(
                      secondary,
                      style: FlowText.caption.copyWith(color: t.ink2),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: FlowSpace.x2),
              child: Icon(Icons.arrow_forward_rounded, size: 16, color: t.ink3),
            ),
            if (target != null) ...[
              FtGlyph.of(
                target,
                size: FtGlyphSize.small,
                tone: row.match == StageMatch.create
                    ? FtGlyphTone.pending
                    : row.categoryKind == 'income'
                    ? FtGlyphTone.income
                    : FtGlyphTone.neutral,
              ),
              const SizedBox(width: FlowSpace.x2),
            ],
            Expanded(
              flex: 5,
              child: Row(
                children: [
                  Flexible(
                    child: Text(
                      target ?? '请选择',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FlowText.body.copyWith(
                        color: target == null ? t.ink2 : t.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  FtTag(tag, tone: tone),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 20, color: t.ink3),
          ],
        ),
      ),
    );
  }

  Widget _imageRow(StageMappingRow row) {
    final item = row.item;
    final key = stageRequirementKey(item);
    final chosen = row.target != null;
    final book = flow.imageBook(item);
    final bookName =
        flow.destinations.where((d) => d.id == book).firstOrNull?.name ??
        flow.sourceBooksPage?.items
            .where((b) => b.sourceId == book)
            .firstOrNull
            ?.name ??
        (book == null ? null : '上次选的账本');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: FlowSpace.x3),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  item.sourceKind == 'name'
                      ? '图片：${item.sourceKey}'
                      : '账单图片 · 第 ${item.firstLine} 行',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FlowText.body.copyWith(color: t.ink),
                ),
              ),
              FtTag(
                chosen ? '已选好' : '需要选择',
                tone: chosen ? FtTagTone.neutral : FtTagTone.danger,
              ),
            ],
          ),
          Text(
            item.attachment == null
                ? '请选择这笔账单原来的图片；流迹不会自动打开文件里的链接。'
                : '会核对你选的图片和导出文件里记录的是否一致。',
            style: FlowText.captionSmall.copyWith(color: t.ink2),
          ),
          if (item.sourceKind == 'identifier')
            FtListItem(
              key: ValueKey('image-book:$key'),
              title: '属于哪个账本',
              value: bookName ?? '请选择',
              onTap: flow.busy ? null : () => onPickImageBook(item),
            ),
          Padding(
            padding: const EdgeInsets.only(top: FlowSpace.x2),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FtButton.quiet(
                chosen ? '重新选择图片' : '选择图片',
                key: ValueKey('image-pick:$key'),
                icon: Icons.image_outlined,
                onPressed: flow.busy ? null : () => flow.chooseOriginal(item),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _money(Money amount) => hideAmounts ? '••••' : stageMoney(amount);
  String _amount(Money amount) => hideAmounts ? '••••' : stageAmount(amount);

  StageView _preview() {
    final remote = flow.remote!;
    final totals = flow.totals;
    final complete = flow.previewComplete;
    final batch = totals.batch;
    final applying = flow.step == StageImportStep.applying;
    final count = complete ? totals.newCount : remote.rowCount;
    final created = flow.createdCategoryNames;
    final line = [
      if (complete) stageDateRange(totals.firstDate, totals.lastDate),
      if (created.isNotEmpty) _newCategorySummary(created),
      if (complete && totals.duplicates > 0 && !flow.allDuplicate)
        '${totals.duplicates} 笔重复，会跳过',
      '不会改动已有账单',
    ].where((part) => part.isNotEmpty).join(' · ');
    final rows = flow.previewRows;
    bool matches(StageImportPreviewRow row) {
      final type = row.row?.payload['bill_type'];
      return switch (filter) {
        'expense' => row.status == 'new' && type == 'expense',
        'income' => row.status == 'new' && type == 'income',
        'refund' =>
          row.status == 'new' && (type == 'refund' || type == 'reimbursement'),
        'duplicate' => row.status == 'duplicate',
        'problem' => {
          'invalid',
          'source_conflict',
          'source_modified',
        }.contains(row.status),
        _ => true,
      };
    }

    final shown = rows.where(matches).toList();
    final months = <String, List<StageImportPreviewRow>>{};
    for (final row in shown) {
      final date = row.row?.payload['business_date'];
      final month = date is String && date.length >= 7
          ? date.substring(0, 7)
          : '';
      (months[month] ??= []).add(row);
    }
    final ordered = months.keys.toList()..sort((a, b) => b.compareTo(a));
    final now = DateTime.now().year;
    final allDuplicate = flow.allDuplicate;
    return StageView(
      [
        if (flow.applyFailed)
          const Padding(
            padding: EdgeInsets.only(top: FlowSpace.x4),
            child: FtBanner(
              danger: true,
              message: '这次导入没有完成，账本没有变化。可以在右上角“⋯”里放弃这次导入，再重新选择文件。',
            ),
          ),
        FtHeroBlock(
          padding: ftPagePadding(
            context,
            top: FlowSpace.x6,
            bottom: FlowSpace.x5,
          ),
          children: [
            FtHeroNumber(
              label: '将导入',
              value: allDuplicate ? '0' : '$count',
              suffix: ' 笔',
            ),
            const SizedBox(height: FlowSpace.x4),
            if (allDuplicate)
              Text(
                '${totals.duplicates} 笔重复，将全部跳过',
                style: FlowText.body.copyWith(color: t.ink),
              )
            else if (batch != null) ...[
              for (final sum in batch.totals) ...[
                if (batch.totals.length > 1) FtLabel(sum.currency),
                FtKeyValues([
                  FtKeyValue('支出', _sum(sum, 'expense')),
                  FtKeyValue('收入', _sum(sum, 'income'), tone: FtTone.income),
                  if (sum.amounts['refund'] != BigInt.zero)
                    FtKeyValue('退款', _sum(sum, 'refund')),
                  if (sum.amounts['reimbursement'] != BigInt.zero)
                    FtKeyValue('报销', _sum(sum, 'reimbursement')),
                ]),
              ],
              if (batch.linkedRefunds > 0)
                Text(
                  '${batch.linkedRefunds} 笔退款已关联原支出',
                  style: FlowText.caption.copyWith(color: t.ink2),
                ),
            ] else if (complete && !totals.mixedCurrency)
              FtKeyValues([
                FtKeyValue(
                  '支出',
                  totals.expense == null ? '—' : _money(totals.expense!),
                ),
                FtKeyValue(
                  '收入',
                  totals.income == null ? '—' : _money(totals.income!),
                  tone: FtTone.income,
                ),
                FtKeyValue(
                  '退款',
                  totals.refunds == 0 ? '没有' : '${totals.refunds} 笔已关联',
                ),
              ])
            else if (!complete)
              Text(
                remote.rowCount > StageImportFlow.previewTotalsLimit
                    ? '账单较多，合计金额会在导入后显示。'
                    : '正在读取全部账单…',
                style: FlowText.caption.copyWith(color: t.ink2),
              ),
            const SizedBox(height: FlowSpace.x3),
            Text(line, style: FlowText.caption.copyWith(color: t.ink2)),
          ],
        ),
        if (rows.isNotEmpty)
          FtChipRow(
            children: [
              for (final (key, label, value) in [
                ('all', '全部', totals.rows),
                ('expense', '支出', totals.expenseCount),
                ('income', '收入', totals.incomeCount),
                ('refund', '退款', totals.refunds),
                if (totals.duplicates > 0)
                  ('duplicate', '重复', totals.duplicates),
                if (totals.problems > 0) ('problem', '有问题', totals.problems),
              ])
                FtFilterChip(
                  label,
                  key: ValueKey('import-filter-$key'),
                  count: value,
                  selected: filter == key,
                  onTap: () => onFilter(key),
                ),
            ],
          ),
        const SizedBox(height: FlowSpace.x2),
        for (final month in ordered) ...[
          _monthHeader(month, months[month]!, now),
          for (final row in months[month]!) _previewRow(row),
        ],
        if (flow.previewHasMore)
          Padding(
            padding: ftPagePadding(context, top: FlowSpace.x4),
            child: Center(
              child: FtButton.text(
                '继续加载',
                busy: flow.busy,
                onPressed: flow.loadMorePreview,
              ),
            ),
          ),
      ],
      bottom: FtActionBar(
        button: allDuplicate
            ? _actionStack(
                const FtButton(
                  '导入 0 笔',
                  key: Key('import-apply'),
                  expand: true,
                  onPressed: null,
                ),
                FtButton.text('返回', onPressed: flow.startOver),
              )
            : FtButton(
                applying ? '正在导入…' : '导入 $count 笔',
                key: const Key('import-apply'),
                expand: true,
                busy: applying || flow.busyLabel != null,
                onPressed: flow.canApply ? flow.apply : null,
              ),
        caption: allDuplicate ? null : '导入后可以在导入记录里撤销',
      ),
    );
  }

  Widget _monthHeader(
    String month,
    List<StageImportPreviewRow> rows,
    int year,
  ) {
    final parts = month.split('-');
    final title = parts.length == 2
        ? int.tryParse(parts[0]) == year
              ? '${int.tryParse(parts[1])}月'
              : '${parts[0]}年${int.tryParse(parts[1])}月'
        : '其他';
    if (flow.previewHasMore) {
      return FtDayHeader(title: title, caption: '已加载 ${rows.length} 笔');
    }
    Money? expense, income;
    for (final row in rows) {
      if (row.status != 'new') continue;
      final payload = row.row?.payload;
      if (payload == null || row.row!.entityType != 'bill') continue;
      try {
        final money = Money.fromJson(payload['money'], positive: true);
        if (payload['bill_type'] == 'expense') {
          expense = expense == null ? money : expense.plus(money);
        } else if (payload['bill_type'] == 'income') {
          income = income == null ? money : income.plus(money);
        }
      } catch (_) {
        return FtDayHeader(title: title, caption: '${rows.length} 笔');
      }
    }
    final trailing = [
      if (expense != null) '支出 ${_amount(expense)}',
      if (income != null) '收入 ${_amount(income)}',
    ].join('　');
    return FtDayHeader(
      title: title,
      caption: '${rows.length} 笔',
      trailing: trailing.isEmpty ? null : trailing,
    );
  }

  Widget _previewRow(StageImportPreviewRow item) {
    final row = item.row;
    final tag = switch (item.status) {
      'duplicate' => '重复',
      'invalid' || 'source_conflict' || 'source_modified' => '有问题',
      _ => null,
    };
    if (row == null || row.entityType != 'bill') {
      final name = row?.payload['name'];
      return FtLedgerRow(
        key: ValueKey('import-row-${item.position}'),
        leading: FtGlyph.of(
          _entityLabel(row?.entityType ?? ''),
          size: FtGlyphSize.medium,
        ),
        title: row == null
            ? '第 ${item.sourceLine} 行'
            : '${_entityLabel(row.entityType)}${name is String && name.isNotEmpty ? '：$name' : ''}',
        tag: tag,
        subtitle: item.errors.isEmpty ? null : '这一行需要在钱迹里检查',
      );
    }
    final payload = row.payload;
    final type = payload['bill_type'];
    final refund = type == 'refund' || type == 'reimbursement';
    final category =
        flow.resourceName(payload['category_id'] as String?) ??
        _billLabel(type);
    final account = flow.resourceName(payload['account_id'] as String?);
    final note = payload['note'];
    final date = payload['business_date'];
    String? original;
    if (refund) {
      final allocations = payload['allocations'];
      final first = allocations is List && allocations.isNotEmpty
          ? allocations.first
          : null;
      final source = first is Map ? first['source_bill_id'] : null;
      final sourceRow = source is String ? flow.previewSource(source) : null;
      final sourcePayload = sourceRow?.row?.payload;
      if (sourcePayload != null) {
        original = [
          '原支出',
          if (sourcePayload['business_date'] is String)
            stageDay(sourcePayload['business_date'] as String),
          flow.resourceName(sourcePayload['category_id'] as String?) ??
              (sourcePayload['note'] is String
                  ? noteLine(sourcePayload['note'] as String)
                  : ''),
        ].where((part) => part.isNotEmpty).join(' ');
      }
    }
    final subtitle = [
      if (date is String) stageDay(date),
      ?original,
      if (note is String && note.trim().isNotEmpty) noteLine(note),
      ?account,
    ].join(' · ');
    Money? money;
    try {
      money = Money.fromJson(payload['money'], positive: true);
    } catch (_) {
      money = null;
    }
    final tone = MoneyFormat.tone(type);
    final sign = switch (type) {
      'expense' => '−',
      'income' || 'refund' || 'reimbursement' => '+',
      _ => '',
    };
    return FtLedgerRow(
      key: ValueKey('import-row-${item.position}'),
      leading: FtGlyph.of(
        category,
        glyph: flow.resourceGlyph(payload['category_id'] as String?),
        tone: type == 'income' ? FtGlyphTone.income : FtGlyphTone.neutral,
      ),
      title: category,
      tag: tag ?? (refund ? (type == 'refund' ? '退款' : '报销') : null),
      subtitle: subtitle.isEmpty ? null : subtitle,
      trailing: money == null
          ? null
          : FtAmount(
              hideAmounts ? '••••' : '$sign${_amount(money)}',
              tone: item.status == 'duplicate' ? FtTone.muted : tone,
            ),
    );
  }

  StageView _done() {
    final record = flow.selected!;
    final summary = flow.summary;
    final parts = [
      if (summary?.batch != null)
        for (final sum in summary!.batch!.totals)
          for (final (kind, label) in const [
            ('expense', '支出'),
            ('income', '收入'),
            ('refund', '退款'),
            ('reimbursement', '报销'),
          ])
            if (sum.amounts[kind] != BigInt.zero)
              '$label ${_sum(sum, kind, code: summary.batch!.totals.length > 1)}',
      if (summary?.expense != null) '支出 ${_money(summary!.expense!)}',
      if (summary?.income != null) '收入 ${_money(summary!.income!)}',
      if (summary != null && summary.created.isNotEmpty)
        _newCategorySummary(summary.created),
    ];
    return StageView([
      Padding(
        padding: ftPagePadding(context, top: FlowSpace.x12),
        child: Column(
          children: [
            const _CheckMark(),
            const SizedBox(height: FlowSpace.x5),
            FtLabel(record.stored.fileName),
            const SizedBox(height: 6),
            Text(
              summary == null ? '导入完成' : '已导入 ${summary.count} 笔',
              textAlign: TextAlign.center,
              style: FlowText.leadSmall.copyWith(color: t.ink),
            ),
            if (parts.isNotEmpty) ...[
              const SizedBox(height: FlowSpace.x2),
              Text(
                parts.join(' · '),
                textAlign: TextAlign.center,
                style: FlowText.caption.copyWith(
                  color: t.ink2,
                  fontFeatures: FlowText.tabular,
                ),
              ),
            ],
          ],
        ),
      ),
      _buttons(context, [
        FtButton(
          '查看这些账单',
          key: const Key('import-view-bills'),
          onPressed: flow.busy ? null : onDone,
        ),
        FtButton.quiet(
          '撤销这次导入',
          key: const Key('import-undo'),
          onPressed: flow.canUndo ? onUndo : null,
        ),
      ]),
      const SizedBox(height: FlowSpace.x6),
      _records,
    ]);
  }

  StageView _undone() {
    final kept =
        records
            .where((entry) => entry.batchId == flow.selected?.batchId)
            .firstOrNull
            ?.keptCategories ??
        0;
    return StageView([
      Padding(
        padding: ftPagePadding(context, top: FlowSpace.x12),
        child: Column(
          children: [
            const FtLabel('已撤销'),
            const SizedBox(height: 6),
            Text(
              '已移除这批新增账单',
              textAlign: TextAlign.center,
              style: FlowText.leadSmall.copyWith(color: t.ink),
            ),
            const SizedBox(height: FlowSpace.x2),
            Text(
              kept > 0 ? '已保留 $kept 个后来使用或修改过的分类。' : '重复跳过的账单和其他记录保持不变。',
              textAlign: TextAlign.center,
              style: FlowText.body.copyWith(color: t.ink2),
            ),
          ],
        ),
      ),
      _buttons(context, [
        FtButton(
          '选择其他文件',
          key: const Key('import-restart'),
          onPressed: flow.startOver,
        ),
        FtButton.quiet('返回', onPressed: onDone),
      ]),
      const SizedBox(height: FlowSpace.x6),
      _records,
    ]);
  }

  StageView _reconnect() {
    final blocked = flow.reconnectBlocked;
    final record = flow.selected!;
    return StageView([
      const SizedBox(height: FlowSpace.x5),
      StageFileStrip(
        name: record.stored.fileName,
        detail: stageRecordStatus(record),
      ),
      StageLead(
        blocked ? '这次导入不能接着做了' : '需要确认一下再继续',
        text: blocked
            ? '它已经过期。放弃它不会改动账本，之后重新选择文件就可以。'
            : '你重新登录过。确认后会用现在的登录接着处理这次导入，已经导入的账单不会重复导入。',
      ),
      _buttons(context, [
        blocked
            ? FtButton(
                '放弃这次导入',
                key: const Key('import-reconnect'),
                busy: flow.busy,
                onPressed: onDiscard,
              )
            : FtButton(
                '继续这次导入',
                key: const Key('import-reconnect'),
                busy: flow.busy,
                onPressed: flow.reconnect,
              ),
      ]),
    ]);
  }
}

// ----------------------------------------------------------------- pickers

/// What the user picked in the category / account / tag sheet.
final class StagePick {
  const StagePick.existing(String this.target) : newKind = null;
  const StagePick.create([this.newKind]) : target = null;
  final String? target;
  final String? newKind;
}

Future<StagePick?> showStageTargetSheet(
  BuildContext context, {
  required StageImportFlow flow,
  required StageMappingRow row,
}) => showFtSheet<StagePick>(
  context,
  title: '「${row.name}」对应到',
  scrollable: false,
  builder: (sheet) => _TargetSheet(flow: flow, row: row),
);

class _TargetSheet extends StatefulWidget {
  const _TargetSheet({required this.flow, required this.row});
  final StageImportFlow flow;
  final StageMappingRow row;
  @override
  State<_TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends State<_TargetSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final row = widget.row, item = row.item, flow = widget.flow;
    final options = flow.optionsFor(item);
    final similar = flow
        .similarFor(item)
        .where((id) => options.containsKey(id))
        .toList();
    final query = _query.trim();
    final all = options.entries
        .where((entry) => query.isEmpty || entry.value.contains(query))
        .toList();
    final noun = switch (item.kind) {
      'account' => '账户',
      'tag' => '标签',
      'scope' || 'resource' => '账本',
      _ => '分类',
    };
    final kindLabel = switch (row.categoryKind) {
      'income' => '收入',
      'expense' => '支出',
      _ => '',
    };
    final income = row.categoryKind == 'income';
    Widget option(String id, String name) => FtPickItem(
      key: ValueKey('pick-$id'),
      leading: FtGlyph.of(
        name,
        size: FtGlyphSize.small,
        tone: income ? FtGlyphTone.income : FtGlyphTone.neutral,
      ),
      title: name,
      selected: row.target == id && row.match != StageMatch.create,
      onTap: () => Navigator.pop(context, StagePick.existing(id)),
    );
    final creatable = flow.canCreate(item);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (options.length > 8)
          Padding(
            padding: ftPagePadding(
              context,
              top: FlowSpace.x1,
              bottom: FlowSpace.x2,
            ),
            child: TextField(
              key: const Key('import-pick-search'),
              decoration: InputDecoration(
                hintText: '搜索$noun',
                prefixIcon: const Icon(Icons.search_rounded),
              ),
              onChanged: (value) => setState(() => _query = value),
            ),
          ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: FlowSpace.x7),
            children: [
              if (creatable && query.isEmpty) ...[
                if (item.kind == 'category' && row.categoryKind == null) ...[
                  for (final (kind, label) in [
                    ('expense', '支出'),
                    ('income', '收入'),
                  ])
                    FtPickItem(
                      key: ValueKey('pick-new-$kind'),
                      leading: FtGlyph.of(
                        row.name,
                        size: FtGlyphSize.small,
                        tone: FtGlyphTone.pending,
                      ),
                      title: '新建$label分类「${row.name}」',
                      selected: false,
                      onTap: () =>
                          Navigator.pop(context, StagePick.create(kind)),
                    ),
                ] else
                  FtPickItem(
                    key: const ValueKey('pick-new'),
                    leading: FtGlyph.of(
                      row.name,
                      size: FtGlyphSize.small,
                      tone: FtGlyphTone.pending,
                    ),
                    title: '新建$kindLabel$noun「${row.name}」',
                    subtitle: '确认分类时创建，名称和钱迹里一样',
                    selected: row.match == StageMatch.create,
                    onTap: () =>
                        Navigator.pop(context, const StagePick.create()),
                  ),
              ],
              if (similar.isNotEmpty && query.isEmpty) ...[
                const FtPickGroup('相近'),
                for (final id in similar) option(id, options[id]!),
              ],
              FtPickGroup(kindLabel.isEmpty ? '全部$noun' : '全部$kindLabel$noun'),
              if (all.isEmpty)
                Padding(
                  padding: ftPagePadding(context, top: FlowSpace.x2),
                  child: Text(
                    query.isEmpty ? '这个账本里还没有$noun。' : '没有找到“$query”。',
                    style: FlowText.caption.copyWith(color: context.ft.ink2),
                  ),
                ),
              for (final entry in all) option(entry.key, entry.value),
            ],
          ),
        ),
      ],
    );
  }
}

Future<String?> showStageBookSheet(
  BuildContext context, {
  required String title,
  required List<(String, String)> books,
  String? selected,
  Widget? footer,
}) => showFtSheet<String>(
  context,
  title: title,
  builder: (sheet) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (id, name) in books)
        FtPickItem(
          key: ValueKey('pick-book-$id'),
          leading: FtGlyph.of(name, size: FtGlyphSize.small),
          title: name,
          selected: id == selected,
          onTap: () => Navigator.pop(sheet, id),
        ),
      ?footer,
    ],
  ),
);

Future<ImportFileKind?> showStageFormatSheet(
  BuildContext context, {
  ImportFileKind? selected,
}) async {
  final picked = await showFtSheet<(ImportFileKind?,)>(
    context,
    title: '文件格式',
    builder: (sheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FtPickItem(
          title: '自动识别',
          subtitle: '按文件名判断，通常不需要改',
          selected: selected == null,
          onTap: () => Navigator.pop(sheet, (null,)),
        ),
        for (final kind in ImportFileKind.values)
          FtPickItem(
            title: kind.label,
            selected: kind == selected,
            onTap: () => Navigator.pop(sheet, (kind,)),
          ),
      ],
    ),
  );
  return picked == null ? selected : picked.$1;
}
