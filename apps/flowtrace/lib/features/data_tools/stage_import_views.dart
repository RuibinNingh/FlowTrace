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
import '../shared/day_slots.dart';
import '../shared/money_format.dart';
import '../shared/month_list.dart';
import 'stage_import_flow.dart';

/// One step of the import page: what the blue top says and shows, the body, and
/// the button at the bottom.
final class StageView {
  const StageView({
    required this.figure,
    this.picture,
    this.children = const [],
    this.slivers = const [],
    this.bottom,
  });
  final Widget figure;
  final Widget? picture, bottom;
  final List<Widget> children;

  /// 跟在 [children] 后面的长列表。
  final List<Widget> slivers;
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

/// 正文里的一句说明。
class StageSay extends StatelessWidget {
  const StageSay(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => FtPad(
    top: FlowSpace.x1,
    child: Text(
      text,
      style: FlowText.bodySmall.copyWith(color: context.ft.ink2),
    ),
  );
}

const _howTo = [
  '在钱迹里找到导出账单，存成 Excel 或 CSV',
  '把文件传到这台设备，微信文件传输助手、网盘或数据线都行',
  '回到这里选它',
];

/// “导入过的”：每次导入一行，能接着做的点进去，导入了的可以撤销。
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
  Widget build(BuildContext context) => FtBlock(
    '导入过的',
    action: onMore == null
        ? null
        : FtTextAction('加载更多', onPressed: busy ? null : onMore),
    children: [
      if (entries.isEmpty) const StageSay('还没有导入过'),
      for (final entry in entries)
        FtListItem(
          key: ValueKey('import-record-${entry.id}'),
          title: entry.title,
          subtitle: [
            stageTime(entry.time),
            if (entry.keptCategories > 0) '保留 ${entry.keptCategories} 个分类',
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
  );
}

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
    this.history,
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

  /// 还没选文件时顶上画的：账本里已有的账。
  final Widget? history;
  final void Function(StageMappingRow row) onPickTarget;
  final void Function(StageImportRequirement item) onPickImageBook;

  FlowTokens get t => context.ft;

  StageView build() => switch (flow.step) {
    StageImportStep.loading => const StageView(
      figure: FtTopFigure(lead: '从钱迹搬过来', text: '正在看看上次做到哪儿了'),
      children: [LinearProgressIndicator(minHeight: 2)],
    ),
    StageImportStep.unsupported => const StageView(
      figure: FtTopFigure(lead: '从钱迹搬过来', text: '先更新服务器'),
      children: [
        FtEmpty(title: '这台服务器还不支持从钱迹导入', message: '请更新服务器后再试，选好的文件不会丢。'),
      ],
    ),
    StageImportStep.choose => _choose(),
    StageImportStep.reading => _reading(),
    StageImportStep.problems => _problems(),
    StageImportStep.mapping => _mapping(),
    StageImportStep.checking => _checking(),
    StageImportStep.preview || StageImportStep.applying => _preview(),
    StageImportStep.done => _done(),
    StageImportStep.undoing => _progress('正在撤销', '不用离开这个页面', [
      ('删除这次导入的账单', FtProgressState.running),
      ('更新账本', FtProgressState.waiting),
    ]),
    StageImportStep.undone => _undone(),
    StageImportStep.reconnect => _reconnect(),
  };

  Widget get _records =>
      StageRecords(entries: records, onMore: onMoreRecords, busy: flow.busy);

  StageView _choose() {
    final books = flow.destinations;
    const figure = FtTopFigure(lead: '从钱迹搬过来', text: '先给你看一遍，点了导入才会改账本');
    if (books.isEmpty) {
      return StageView(
        figure: figure,
        picture: history,
        children: [
          const FtEmpty(title: '还没有可以导入的账本', message: '先在“我的”里新建一个账本，再回来导入。'),
          _records,
        ],
      );
    }
    return StageView(
      figure: figure,
      picture: history,
      bottom: FtActionBar(
        button: FtButton(
          '选择文件',
          key: const Key('import-choose-file'),
          expand: true,
          busy: flow.busy,
          onPressed: onChoose,
        ),
      ),
      children: [
        FtSplit(
          columns: [
            [
              FtBlock(
                '文件从哪来',
                note: 'Excel 或 CSV，最大 50 MB',
                children: [
                  for (final (i, step) in _howTo.indexed)
                    FtPad(
                      top: FlowSpace.x1,
                      bottom: FlowSpace.x1,
                      child: Text(
                        '${i + 1}. $step',
                        style: FlowText.body.copyWith(color: t.ink),
                      ),
                    ),
                  if (flow.manualFormat != null)
                    StageSay('文件格式：${flow.manualFormat!.label}'),
                ],
              ),
              FtBlock(
                '导入到',
                children: [
                  FtListItem(
                    key: const Key('import-book'),
                    title: flow.destination?.name ?? '请选择',
                    value: books.length < 2 ? null : '换一本',
                    onTap: flow.busy || books.length < 2 ? null : onPickBook,
                  ),
                ],
              ),
            ],
            [_records],
          ],
        ),
      ],
    );
  }

  Widget _file({String? detail, String? action, VoidCallback? onAction}) {
    final stored = flow.selected!.stored;
    return FtBlock(
      '这个文件',
      action: action == null ? null : FtTextAction(action, onPressed: onAction),
      children: [
        FtListItem(
          title: stored.fileName,
          subtitle: detail ?? stageSize(stored.expectedBytes),
        ),
      ],
    );
  }

  StageView _progress(
    String title,
    String text,
    List<(String, FtProgressState)> items, {
    double? progress,
    int count = 0,
    Widget? bottom,
  }) => StageView(
    figure: FtTopFigure(
      lead: title,
      value: count > 0 ? '$count' : '',
      unit: count > 0 ? '笔' : null,
      text: text,
    ),
    bottom: bottom,
    children: [
      FtSplit(
        columns: [
          [
            FtPad(
              top: FlowSpace.x7,
              child: FtProgressList(items: items, progress: progress),
            ),
          ],
          [if (flow.selected != null) _file()],
        ],
      ),
    ],
  );

  StageView _reading() {
    final remote = flow.remote;
    final status = remote?.status;
    final uploading = remote == null || status == 'uploading';
    final parsing = status == 'uploaded' || status == 'parsing';
    final fraction = remote == null
        ? .05
        : uploading
        ? .05 + .35 * remote.receivedBytes / remote.expectedBytes
        : status == 'uploaded'
        ? .45
        : parsing
        ? .6
        : .85;
    return _progress('正在读', '几秒钟就好，不用离开', count: remote?.rowCount ?? 0, [
      ('上传文件', uploading ? FtProgressState.running : FtProgressState.done),
      (
        '读取账单',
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
      failed ? '没有核对完' : '正在核对',
      failed ? '你选好的分类都还在，再试一次就好' : '看看有没有重复的，退款是哪一笔的',
      count: failed ? 0 : flow.remote?.rowCount ?? 0,
      [
        ('保存分类对应', FtProgressState.done),
        ('检查重复和退款', failed ? FtProgressState.waiting : FtProgressState.running),
        ('准备预览', FtProgressState.waiting),
      ],
      bottom: !failed
          ? null
          : FtActionBar(
              button: FtButton(
                '再试一次',
                expand: true,
                busy: flow.busy,
                onPressed: flow.retryPreview,
              ),
            ),
    );
  }

  StageView _problems() {
    final record = flow.selected!;
    final problems = flow.problems;
    final lines = problems.map((p) => p.line).whereType<int>().toSet();
    final rejected = flow.previewRejected;
    final String title, description;
    var count = 0;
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
      title = '读不出来';
      count = lines.length;
      description = '为了不让账单缺一块，这个文件先不导入。在钱迹里改好这几行，再导出一次就可以。';
    } else {
      title = '这个文件没有读出来';
      description = '请确认选的是钱迹直接导出的文件，没有被其他软件改过，然后重新选择。';
    }
    return StageView(
      figure: FtTopFigure(
        lead: title,
        value: count > 0 ? '$count' : '',
        unit: count > 0 ? '行' : null,
        text: '账本没有变化',
      ),
      bottom: FtActionBar(
        button: FtButton(
          '换个文件',
          key: const Key('import-restart'),
          expand: true,
          busy: flow.busy,
          onPressed: onChoose,
        ),
      ),
      children: [
        FtSplit(
          columns: [
            [
              FtBlock(
                rejected
                    ? '需要核对的账单'
                    : problems.isEmpty
                    ? '接下来'
                    : '需要修改的地方',
                note: problems.length > 100 ? '先列 100 项' : null,
                children: [
                  StageSay(description),
                  for (final problem in problems.take(100))
                    FtListItem(
                      title: [
                        problem.line == null ? '整个文件' : '第 ${problem.line} 行',
                        ?problem.field,
                      ].join(' · '),
                      subtitle: problem.reason,
                    ),
                  if (rejected &&
                          (flow.problemDetailsFailed || flow.moreProblems) ||
                      !rejected ||
                      problems.isNotEmpty)
                    FtDoing(
                      children: [
                        if (rejected &&
                            (flow.problemDetailsFailed || flow.moreProblems))
                          FtButton.quiet(
                            flow.problemDetailsFailed ? '重试读取原因' : '继续查找',
                            onPressed: flow.busy ? null : flow.loadMoreProblems,
                          ),
                        if (!rejected || problems.isNotEmpty)
                          FtButton.quiet('复制这份清单', onPressed: onCopyProblems),
                      ],
                    ),
                ],
              ),
            ],
            [
              _file(
                detail: (record.remote?.rowCount ?? 0) > 0
                    ? '共 ${record.remote!.rowCount} 行'
                    : null,
              ),
            ],
          ],
        ),
      ],
    );
  }

  StageView _mapping() {
    final record = flow.selected!;
    final rows = flow.mappingRows;
    bool asks(StageMappingRow row) => row.match == StageMatch.missing;
    final missing = rows.where(asks).length;
    final noun = rows.every((r) => r.item.kind == 'category') ? '个' : '项';
    int count(StageMatch match) => rows.where((r) => r.match == match).length;
    final created = count(StageMatch.create);
    // The ones waiting for an answer come first, then the busiest.
    List<StageMappingRow> of(bool Function(StageMappingRow row) test) => [
      ...rows.where((row) => test(row) && asks(row)),
      ...rows.where((row) => test(row) && !asks(row)),
    ];
    List<StageMappingRow> categories(String? kind) =>
        of((r) => r.item.kind == 'category' && r.categoryKind == kind);
    final expense = categories('expense');
    final others = <(String, List<StageMappingRow>)>[
      ('收入分类', categories('income')),
      ('分类', categories(null)),
      ('账户', of((r) => r.item.kind == 'account')),
      ('标签', of((r) => r.item.kind == 'tag')),
      ('账本', of((r) => {'scope', 'resource'}.contains(r.item.kind))),
    ];
    final images = of((r) => r.item.kind == 'image');
    final ask = rows
        .where((row) => asks(row) && row.item.kind != 'image')
        .firstOrNull;
    final remote = record.remote!;
    Widget block(String title, List<StageMappingRow> items) => FtBlock(
      title,
      note: '流迹里的',
      children: [for (final row in items) _mappingRow(row)],
    );
    return StageView(
      figure: FtTopFigure(
        lead: missing > 0
            ? '要你选'
            : noun == '个'
            ? '分类对好了'
            : '都对好了',
        value: '${missing > 0 ? missing : rows.length}',
        unit: noun,
        text: missing > 0
            ? rows.length == missing
                  ? '点一下就能选'
                  : '其他 ${rows.length - missing} $noun都对好了'
            : created > 0
            ? '其中 $created $noun会新建，不合适的点一下就能改'
            : '不合适的点一下就能改',
      ),
      picture: _categoryBand(rows, ask),
      bottom: FtActionBar(
        button: ask != null
            ? FtButton(
                '选“${ask.name}”放哪里',
                key: const Key('import-ask'),
                expand: true,
                busy: flow.busy,
                onPressed: () => onPickTarget(ask),
              )
            : FtButton(
                flow.busyLabel ?? '看看要导入的账',
                key: const Key('import-confirm-mapping'),
                expand: true,
                busy: flow.busy,
                onPressed: flow.mappingComplete ? flow.confirmMapping : null,
              ),
        caption: '到这一步都不会改动你的账本',
      ),
      children: [
        FtSplit(
          columns: [
            [if (expense.isNotEmpty) block('支出分类', expense)],
            [
              for (final (title, items) in others)
                if (items.isNotEmpty) block(title, items),
              if (images.isNotEmpty)
                FtBlock(
                  '账单图片',
                  note: '${images.length} 张',
                  children: [for (final row in images) _imageRow(row)],
                ),
              _file(
                detail: remote.rowCount > 0 ? '${remote.rowCount} 笔' : null,
                action: '换文件',
                onAction: flow.busy ? null : flow.startOver,
              ),
            ],
          ],
        ),
      ],
    );
  }

  /// 钱迹里的分类按笔数排成一条带子；要你选的那个亮着，点哪段就改哪段。
  Widget? _categoryBand(List<StageMappingRow> rows, StageMappingRow? ask) {
    final list = [
      for (final row in rows)
        if (row.item.kind == 'category' && (row.item.rowCount ?? 0) > 0) row,
    ]..sort((a, b) => b.item.rowCount!.compareTo(a.item.rowCount!));
    if (list.length < 2) return null;
    const most = 24;
    final rest = list.skip(most).toList();
    String key(StageMappingRow row) => stageRequirementKey(row.item);
    return FtBand(
      parts: [
        for (final row in list.take(most))
          FtBandPart(
            key(row),
            row.name,
            row.item.rowCount!.toDouble(),
            says:
                '${row.name} ${row.item.rowCount} 笔，${row.targetName ?? '还没选'}',
          ),
        if (rest.isNotEmpty)
          FtBandPart(
            '',
            '其他',
            rest.fold(0.0, (sum, row) => sum + row.item.rowCount!),
            says: '另外 ${rest.length} 个分类',
          ),
      ],
      selected: ask == null || !list.take(most).contains(ask) ? null : key(ask),
      onSelected: flow.busy
          ? null
          : (value) {
              final row = value == null
                  ? ask
                  : list.where((row) => key(row) == value).firstOrNull;
              if (row != null) onPickTarget(row);
            },
    );
  }

  String _sum(StageCurrencySum sum, String kind, {bool code = false}) {
    if (hideAmounts) return '••••';
    if (sum.amounts[kind] == BigInt.zero) return '—';
    final prefix = code || sum.currency != 'CNY' ? '${sum.currency} ' : '';
    return '$prefix${_groupAmount(sum.display(kind))}';
  }

  double _sumYuan(StageCurrencySum sum, String kind) => hideAmounts
      ? 0
      : sum.amounts[kind]!.toDouble() /
            BigInt.from(10).pow(sum.scale).toDouble();

  Widget _mappingRow(StageMappingRow row) {
    final item = row.item, stats = item.totals;
    return FtLine(
      key: ValueKey('map-${stageRequirementKey(item)}'),
      title: item.sourceKind == 'name'
          ? row.name
          : '${row.name} · 第 ${item.firstLine} 行',
      note: [
        if (item.rowCount != null) '${item.rowCount} 笔',
        ?switch (row.match) {
          StageMatch.same => '同名',
          StageMatch.similar => '相近',
          StageMatch.create => '会新建',
          StageMatch.user => '你选的',
          StageMatch.missing => null,
        },
        if (hideAmounts && stats.isNotEmpty)
          '••••'
        else
          for (final sum in stats) _sum(sum, 'amount', code: stats.length > 1),
      ].join('，'),
      amount: row.targetName ?? '选一个',
      tone: row.match == StageMatch.missing ? FtTone.danger : FtTone.neutral,
      onTap: flow.busy ? null : () => onPickTarget(row),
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

  String _amount(Money amount) => hideAmounts ? '••••' : stageAmount(amount);

  static const _undated = '9999-12-31';
  static final _dayPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static String _dayOf(StageImportPreviewRow row) {
    final day = row.row?.payload['business_date'];
    return day is String && _dayPattern.hasMatch(day) ? day : _undated;
  }

  static Money? _moneyOf(StageImportPreviewRow row) {
    if (row.row?.entityType != 'bill') return null;
    try {
      return Money.fromJson(row.row!.payload['money'], positive: true);
    } on Object {
      return null;
    }
  }

  /// 这个文件里的账落在哪些日子；会跳过的那几笔是淡的。
  Widget? _fileStems() {
    String? first, last;
    for (final row in flow.previewRows) {
      final day = _dayOf(row);
      if (day == _undated) continue;
      if (first == null || day.compareTo(first) < 0) first = day;
      if (last == null || day.compareTo(last) > 0) last = day;
    }
    if (first == null) return null;
    final days = DaySlots(first, last!);
    return FtStems(
      slots: days.slots,
      ticks: days.ticks,
      label: '要导入的账落在哪些日子',
      stems: [
        for (final row in flow.previewRows)
          if (_dayOf(row) case final day when day != _undated)
            (
              slot: days.of(day),
              size: DaySlots.sizeOf(switch (_moneyOf(row)) {
                final money? => yuanOf(money),
                null => 0,
              }, flat: hideAmounts),
              strong: row.status == 'new',
            ),
      ],
    );
  }

  /// 支出、收入、退款、报销各多少。
  List<Widget> _totalLines() {
    final totals = flow.totals, batch = totals.batch;
    if (batch != null) {
      final several = batch.totals.length > 1;
      return [
        for (final sum in batch.totals)
          for (final (kind, label, count) in [
            ('expense', '支出', totals.expenseCount),
            ('income', '收入', totals.incomeCount),
            ('refund', '退款', null),
            ('reimbursement', '报销', null),
          ])
            if (sum.amounts[kind] != BigInt.zero)
              FtLine(
                title: label,
                note: several || count == null ? '' : '$count 笔',
                amount: _sum(sum, kind, code: several),
                yuan: _sumYuan(sum, kind),
                tone: kind == 'income' ? FtTone.income : FtTone.neutral,
              ),
        if (batch.linkedRefunds > 0)
          StageSay('${batch.linkedRefunds} 笔退款找到了原来的支出'),
      ];
    }
    if (!flow.previewComplete) {
      return [
        StageSay(
          flow.remote!.rowCount > StageImportFlow.previewTotalsLimit
              ? '账单较多，合计金额会在导入后显示。'
              : '正在读取全部账单…',
        ),
      ];
    }
    return [
      if (!totals.mixedCurrency)
        for (final (label, money, count, tone) in [
          ('支出', totals.expense, totals.expenseCount, FtTone.neutral),
          ('收入', totals.income, totals.incomeCount, FtTone.income),
        ])
          if (money != null)
            FtLine(
              title: label,
              note: '$count 笔',
              amount: _amount(money),
              yuan: hideAmounts ? 0 : yuanOf(money),
              tone: tone,
            ),
      if (totals.refunds > 0) StageSay('${totals.refunds} 笔退款找到了原来的支出'),
    ];
  }

  StageView _preview() {
    final remote = flow.remote!;
    final totals = flow.totals;
    final complete = flow.previewComplete;
    final applying = flow.step == StageImportStep.applying;
    final count = complete ? totals.newCount : remote.rowCount;
    final created = flow.createdCategoryNames;
    final allDuplicate = flow.allDuplicate;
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

    // Newest day first; within a day the order of the file stays.
    final byDay = <String, List<StageImportPreviewRow>>{};
    for (final row in rows.where(matches)) {
      (byDay[_dayOf(row)] ??= []).add(row);
    }
    final order = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    final shown = [for (final day in order) ...byDay[day]!];
    final now = DateTime.now().toIso8601String().substring(0, 10);
    return StageView(
      figure: FtTopFigure(
        lead: applying ? '正在导入' : '要导入',
        value: allDuplicate ? '0' : '$count',
        unit: '笔',
        text: applying
            ? '马上就好'
            : allDuplicate
            ? '${totals.duplicates} 笔都已经有了，不用再导入'
            : [
                if (complete) stageDateRange(totals.firstDate, totals.lastDate),
                if (complete && totals.duplicates > 0)
                  '${totals.duplicates} 笔已经有了，会跳过',
              ].where((part) => part.isNotEmpty).join('，'),
      ),
      picture: _fileStems(),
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
        caption: allDuplicate ? null : '导入后随时可以撤销',
      ),
      children: [
        if (flow.applyFailed)
          const FtBanner(
            danger: true,
            message: '这次导入没有完成，账本没有变化。可以在右上角“⋯”里放弃这次导入，再重新选择文件。',
          ),
        FtSplit(
          columns: [
            [FtBlock('合计', children: _totalLines())],
            [
              FtBlock(
                '会怎么改账本',
                children: [
                  if (created.isNotEmpty)
                    StageSay('${_newCategorySummary(created)}。'),
                  const StageSay('只添新的账，已有的账单不会改动。'),
                ],
              ),
            ],
          ],
        ),
        if (rows.isNotEmpty)
          FtPad(
            top: FlowSpace.x4,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              child: Transform.translate(
                offset: const Offset(-11, 0),
                child: FtOptions<String>(
                  options: [
                    for (final (key, label, value) in [
                      ('all', '全部', totals.rows),
                      ('expense', '支出', totals.expenseCount),
                      ('income', '收入', totals.incomeCount),
                      if (totals.refunds > 0) ('refund', '退款', totals.refunds),
                      if (totals.duplicates > 0)
                        ('duplicate', '重复', totals.duplicates),
                      if (totals.problems > 0)
                        ('problem', '有问题', totals.problems),
                    ])
                      FtOption(
                        key,
                        label,
                        detail: '$value',
                        key: ValueKey('import-filter-$key'),
                      ),
                  ],
                  selected: filter,
                  onSelected: onFilter,
                ),
              ),
            ),
          ),
      ],
      slivers: [
        ...monthSlivers(
          context,
          dates: [for (final row in shown) _dayOf(row)],
          today: now,
          undated: '没有日期',
          note: (from, to) => _monthNote(shown.sublist(from, to)),
          line: (i, dense) => _previewRow(shown[i], dense),
        ),
        if (flow.previewHasMore)
          SliverToBoxAdapter(
            child: FtPad(
              top: FlowSpace.x4,
              child: Center(
                child: FtButton.text(
                  '继续加载',
                  busy: flow.busy,
                  onPressed: flow.loadMorePreview,
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _monthNote(List<StageImportPreviewRow> rows) {
    if (flow.previewHasMore) return '已加载 ${rows.length} 笔';
    Money? expense, income;
    for (final row in rows) {
      final type = row.row?.payload['bill_type'];
      if (row.status != 'new' || type != 'expense' && type != 'income') {
        continue;
      }
      final money = _moneyOf(row);
      if (money == null) return '${rows.length} 笔';
      try {
        if (type == 'expense') {
          expense = expense == null ? money : expense.plus(money);
        } else {
          income = income == null ? money : income.plus(money);
        }
      } on Object {
        return '${rows.length} 笔';
      }
    }
    return [
      '${rows.length} 笔',
      if (expense != null) '支出 ${_amount(expense)}',
      if (income != null) '收入 ${_amount(income)}',
    ].join('，');
  }

  Widget _previewRow(StageImportPreviewRow item, bool dense) {
    final row = item.row;
    final key = ValueKey('import-row-${item.position}');
    final tag = switch (item.status) {
      'invalid' || 'source_conflict' || 'source_modified' => '有问题',
      _ => null,
    };
    final duplicate = item.status == 'duplicate';
    if (row == null || row.entityType != 'bill') {
      final name = row?.payload['name'];
      return FtBillLine(
        key: key,
        title: row == null
            ? '第 ${item.sourceLine} 行'
            : '${_entityLabel(row.entityType)}${name is String && name.isNotEmpty ? '：$name' : ''}',
        tag: tag,
        detail: item.errors.isNotEmpty
            ? '这一行需要在钱迹里检查'
            : duplicate
            ? '已经有了，跳过'
            : null,
        amount: '',
        dense: dense,
      );
    }
    final payload = row.payload;
    final type = payload['bill_type'];
    final refund = type == 'refund' || type == 'reimbursement';
    final category =
        flow.resourceName(payload['category_id'] as String?) ??
        _billLabel(type);
    final account = flow.resourceName(payload['account_id'] as String?);
    final raw = payload['note'];
    final note = raw is String ? noteLine(raw) : '';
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
    final money = _moneyOf(item);
    final plus = type == 'income' || refund;
    return FtBillLine(
      key: key,
      title: note.isEmpty ? category : note,
      detail: [
        if (duplicate) '已经有了，跳过',
        if (note.isNotEmpty) category,
        ?original,
        ?account,
      ].join(' · '),
      tag: tag ?? (refund ? (type == 'refund' ? '退款' : '报销') : null),
      amount: money == null
          ? ''
          : hideAmounts
          ? '••••'
          : '${plus ? '+' : ''}${money.currency == 'CNY' ? '' : '${money.currency} '}${stageAmount(money)}',
      yuan:
          hideAmounts || money == null || !{'expense', 'income'}.contains(type)
          ? 0
          : yuanOf(money),
      tone: duplicate ? FtTone.muted : MoneyFormat.tone(type),
      dense: dense,
    );
  }

  StageView _done() {
    final summary = flow.summary;
    final sums = <Widget>[
      if (summary?.batch != null)
        for (final sum in summary!.batch!.totals)
          for (final (kind, label) in const [
            ('expense', '支出'),
            ('income', '收入'),
            ('refund', '退款'),
            ('reimbursement', '报销'),
          ])
            if (sum.amounts[kind] != BigInt.zero)
              FtLine(
                title: label,
                amount: _sum(sum, kind, code: summary.batch!.totals.length > 1),
                yuan: _sumYuan(sum, kind),
                tone: kind == 'income' ? FtTone.income : FtTone.neutral,
              ),
      for (final (label, money, tone) in [
        ('支出', summary?.expense, FtTone.neutral),
        ('收入', summary?.income, FtTone.income),
      ])
        if (money != null)
          FtLine(
            title: label,
            amount: _amount(money),
            yuan: hideAmounts ? 0 : yuanOf(money),
            tone: tone,
          ),
    ];
    final batch = summary?.batch;
    return StageView(
      figure: FtTopFigure(
        lead: '搬过来了',
        value: summary == null ? '' : '${summary.count}',
        unit: summary == null ? null : '笔',
        text: batch?.firstDate != null
            ? stageDateRange(batch!.firstDate, batch.lastDate)
            : '都在账本里了',
        valueKey: const Key('import-count'),
      ),
      picture: _fileStems() ?? history,
      bottom: FtActionBar(
        button: FtButton(
          '看这些账',
          key: const Key('import-view-bills'),
          expand: true,
          onPressed: flow.busy ? null : onDone,
        ),
      ),
      children: [
        FtSplit(
          columns: [
            [
              if (sums.isNotEmpty) FtBlock('合计', children: sums),
              FtBlock(
                '这次导入',
                children: [
                  FtListItem(title: flow.selected!.stored.fileName),
                  if (summary != null && summary.created.isNotEmpty)
                    StageSay('${_newCategorySummary(summary.created)}。'),
                  FtDoing(
                    children: [
                      FtButton.quiet(
                        '撤销这次导入',
                        key: const Key('import-undo'),
                        onPressed: flow.canUndo ? onUndo : null,
                      ),
                    ],
                  ),
                ],
              ),
            ],
            [_records],
          ],
        ),
      ],
    );
  }

  StageView _undone() {
    final kept =
        records
            .where((entry) => entry.batchId == flow.selected?.batchId)
            .firstOrNull
            ?.keptCategories ??
        0;
    return StageView(
      figure: const FtTopFigure(lead: '已撤销', text: '已移除这批新增账单'),
      picture: history,
      bottom: FtActionBar(
        button: FtButton(
          '换个文件',
          key: const Key('import-restart'),
          expand: true,
          onPressed: flow.startOver,
        ),
      ),
      children: [
        FtSplit(
          columns: [
            [
              FtBlock(
                '账本现在',
                children: [
                  StageSay(
                    kept > 0 ? '已保留 $kept 个后来使用或修改过的分类。' : '重复跳过的账单和其他记录保持不变。',
                  ),
                  FtDoing(children: [FtButton.quiet('返回', onPressed: onDone)]),
                ],
              ),
            ],
            [_records],
          ],
        ),
      ],
    );
  }

  StageView _reconnect() {
    final blocked = flow.reconnectBlocked;
    return StageView(
      figure: FtTopFigure(
        lead: blocked ? '不能接着做了' : '接着上次的',
        text: blocked ? '这次导入已经过期，账本没有变化' : '你重新登录过，要确认一下',
      ),
      bottom: FtActionBar(
        button: blocked
            ? FtButton(
                '放弃这次导入',
                key: const Key('import-reconnect'),
                expand: true,
                busy: flow.busy,
                onPressed: onDiscard,
              )
            : FtButton(
                '继续这次导入',
                key: const Key('import-reconnect'),
                expand: true,
                busy: flow.busy,
                onPressed: flow.reconnect,
              ),
      ),
      children: [
        FtSplit(
          columns: [
            [
              FtBlock(
                '接下来',
                children: [
                  StageSay(
                    blocked
                        ? '放弃它不会改动账本，之后重新选择文件就可以。'
                        : '会用现在的登录接着处理这次导入，已经导入的账单不会重复导入。',
                  ),
                ],
              ),
            ],
            [_file(detail: stageRecordStatus(flow.selected!))],
          ],
        ),
      ],
    );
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
          FtPad(
            top: FlowSpace.x1,
            bottom: FlowSpace.x2,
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
                FtPad(
                  top: FlowSpace.x2,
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
