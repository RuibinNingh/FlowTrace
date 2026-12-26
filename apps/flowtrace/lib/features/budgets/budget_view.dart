import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/reporting/reporting.dart';
import '../../ui/ui.dart';
import '../home/pulse_view.dart';
import '../shared/category_sums.dart';
import '../statistics/report_widgets.dart';
import 'budget_editor.dart';

/// 统计页给出的外框，见 `StatisticsPage`。
typedef StatisticsFrame =
    Widget Function({
      Widget? figure,
      Widget? picture,
      required List<Widget> children,
    });

/// 「预算」：带子的尽头就是预算，按住尽头可以拖；下面是各分类的上限。
class BudgetView extends StatefulWidget {
  const BudgetView({
    required this.app,
    required this.space,
    required this.book,
    required this.view,
    required this.query,
    required this.report,
    required this.today,
    this.page,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final LedgerEntity book;
  final LedgerView view;
  final ReportQuery query;
  final ReportResult report;
  final String today;

  /// 为 null 时自成一页。
  final StatisticsFrame? page;
  @override
  State<BudgetView> createState() => _BudgetViewState();
}

class _BudgetViewState extends State<BudgetView> {
  bool _busy = false;

  /// 正在拖的预算，松手才保存。
  BigInt? _drag;

  /// 点开在调的那一类。
  String? _open;

  bool get _current =>
      mounted &&
      widget.app.space?.id == widget.space.id &&
      !widget.app.switchingSpace;
  PulseWords get _words => PulseWords(
    widget.app.preferences.value,
    widget.query.reportCurrency,
    widget.query.reportScale,
  );
  String _money(BigInt minor) => _words.money(minor);
  BigInt get _unit => BigInt.from(10).pow(widget.query.reportScale);

  List<LedgerEntity> _of(LedgerView view, String start, String end) => [
    for (final budget in view.budgets)
      if (budget.scopeId == widget.book.id &&
          budget.payload['period_start'] == start &&
          budget.payload['period_end_exclusive'] == end)
        budget,
  ];
  List<LedgerEntity> get _matching =>
      _of(widget.view, widget.query.startDate, widget.query.endDateExclusive);

  @override
  void didUpdateWidget(BudgetView old) {
    super.didUpdateWidget(old);
    if (old.query.startDate != widget.query.startDate) {
      _drag = null;
      _open = null;
    }
  }

  // ---------------------------------------------------------------- 改动

  Future<void> _edit({
    LedgerEntity? existing,
    Map<String, Object?>? copy,
  }) async {
    if (!_current) return;
    await Navigator.push(
      context,
      MaterialPageRoute<bool>(
        builder: (_) => BudgetEditor(
          app: widget.app,
          space: widget.space,
          book: widget.book,
          periodStart: widget.query.startDate,
          periodEndExclusive: widget.query.endDateExclusive,
          existing: existing,
          copyFrom: copy,
        ),
      ),
    );
  }

  Future<void> _delete(LedgerEntity entity) async {
    final yes = await showFtConfirm(
      context,
      title: '删除这期预算？',
      message: '账单和其他月份的预算都会保留。',
      confirm: '删除预算',
    );
    if (!yes || !_current || _busy) return;
    setState(() => _busy = true);
    try {
      await widget.app.ledger.delete(widget.space, entity);
    } catch (_) {
      if (mounted && _current) {
        showFtToast(context, '预算没有删掉，可能你没有修改这个账本的权限。');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// 直接改总数或某一类的上限。保存的是这份预算的最新内容，只换 [change] 说的
  /// 那一处；[undo] 为 null 时不再给撤销。
  Future<void> _change(
    String id,
    Map<String, Object?> Function(Map<String, Object?> now) change,
    String message, {
    bool undo = true,
  }) async {
    if (_busy || !_current) return;
    setState(() => _busy = true);
    try {
      final latest = (await widget.app.ledger.read(
        widget.space,
        query: const LedgerQuery(includeArchived: true),
      )).find('budget', id);
      final now = latest?.editablePayload;
      if (!_current || latest == null || now == null || !latest.canEdit) return;
      final next = change({...now});
      await widget.app.ledger.save(
        widget.space,
        entityType: 'budget',
        scopeId: widget.book.id,
        entityId: id,
        baseRevision: latest.revision,
        payload: next,
      );
      if (!mounted || !_current) return;
      showFtToast(
        context,
        message,
        action: undo ? '撤销' : null,
        onAction: !undo
            ? null
            : () => _change(
                id,
                (later) => {
                  ...later,
                  'total': now['total'],
                  'categories': now['categories'],
                },
                '已撤销',
                undo: false,
              ),
      );
    } on DomainError catch (error) {
      if (!mounted || !_current) return;
      showFtToast(context, switch (error.code) {
        'budget.total_below_categories' => '总预算不能低于各类上限加起来。',
        'budget.overlapping_categories' => '它下面的小类已经设了上限，不能同时设。',
        _ => '预算没有保存，请再试一次。',
      });
    } catch (_) {
      if (mounted && _current) showFtToast(context, '预算没有保存，请再试一次。');
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _drag = null;
        });
      }
    }
  }

  Map<String, Object?> _json(BigInt minor) => Money(
    widget.query.reportCurrency,
    widget.query.reportScale,
    minor,
  ).toJson();

  /// [limit] 为 null 时去掉这一类的上限。
  Future<void> _cap(String budget, String category, BigInt? limit) {
    final name = widget.view.categoryName(category);
    return _change(
      budget,
      (now) => {
        ...now,
        'categories': [
          for (final row in now['categories'] as List? ?? const [])
            if ((row as Map)['category_id'] != category) row,
          if (limit != null) {'category_id': category, 'limit': _json(limit)},
        ],
      },
      limit == null ? '$name不设上限了' : '$name每月最多 ${_words.short(limit)}',
    );
  }

  /// 1、2、5 开头的整数，调一格用它。
  BigInt _step(BigInt around) {
    var size = _unit;
    while (true) {
      for (final times in const [1, 2, 5]) {
        final step = size * BigInt.from(times);
        if (step * BigInt.from(8) >= around) return step;
      }
      size *= BigInt.from(10);
    }
  }

  // ---------------------------------------------------------------- 构建

  Widget _page({
    Widget? figure,
    Widget? picture,
    required List<Widget> children,
  }) =>
      (widget.page ??
      ({figure, picture, required children}) => FtTopPage(
        title: '预算',
        figure: figure,
        picture: picture,
        children: children,
      ))(figure: figure, picture: picture, children: children);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) {
      if (widget.app.preferences.value.hideAmounts) {
        return _page(
          children: const [
            FtEmpty(title: '预算金额已隐藏', message: '关闭“隐藏金额”后可以查看和修改预算。'),
          ],
        );
      }
      final matching = _matching;
      if (matching.length > 1) return _double(matching);
      if (matching.isEmpty) return _none();
      return _one(matching.single);
    },
  );

  static const _rule = FtFoot('标了“不计入预算”的账单不占预算；退款、报销会减少原账单那个月的占用。');

  Widget _double(List<LedgerEntity> matching) => _page(
    figure: FtTopFigure(
      lead: '这个月有',
      value: '${matching.length}',
      unit: '份预算',
      text: '删掉多余的、只留一份后才能统计',
    ),
    children: [
      FtBlock(
        '重复的预算',
        children: [
          for (final (i, budget) in matching.indexed)
            FtListItem(
              title: '预算 ${i + 1}',
              subtitle: budget.pending ? '还没同步' : null,
              value: budget.payload['total'] == null
                  ? '按分类设的'
                  : _money(Money.fromJson(budget.payload['total']).minor),
              trailing: budget.canEdit
                  ? IconButton(
                      tooltip: '删除重复预算',
                      onPressed: _busy ? null : () => _delete(budget),
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        color: context.ft.ink2,
                      ),
                    )
                  : null,
            ),
        ],
      ),
    ],
  );

  Widget _none() {
    final (start, end) = periodBounds(
      isoBusinessDate(
        businessDate(widget.query.startDate).subtract(const Duration(days: 1)),
      ),
      widget.book.payload['month_start_day'] as int? ?? 1,
    );
    final previous = _of(widget.view, start, end);
    final canCreate = widget.view.canCreate('budget', widget.book.id);
    final spent = widget.report.available
        ? widget.report.totals!.expense.minor
        : null;
    return _page(
      figure: FtTopFigure(
        lead: '花了',
        value: spent == null ? '待核对' : _money(spent),
        text: '这个月还没有预算',
      ),
      children: [
        FtEmpty(
          title: '给这个月定个数',
          message: '定一个总数，或者给餐饮、购物这些分别设上限。',
          action: '设置预算',
          actionKey: const Key('create-budget'),
          onAction: canCreate ? () => _edit() : null,
          secondary: previous.length == 1 ? '和上个月一样' : null,
          secondaryKey: const Key('copy-previous-budget'),
          onSecondary: canCreate && previous.length == 1
              ? () => _edit(copy: previous.single.payload)
              : null,
        ),
      ],
    );
  }

  Widget _one(LedgerEntity budget) {
    final data = widget.report.available ? widget.report.budget : null;
    final edit = budget.canEdit
        ? FtDoing(
            children: [
              FtButton.quiet(
                '编辑预算',
                key: const Key('edit-budget'),
                onPressed: _busy ? null : () => _edit(existing: budget),
              ),
              FtButton.danger(
                '删除预算',
                key: const Key('delete-budget'),
                onPressed: _busy ? null : () => _delete(budget),
              ),
            ],
          )
        : null;
    if (data == null) {
      return _page(
        figure: const FtTopFigure(lead: '还剩', value: '待核对', text: '同步完成后会自动更新'),
        children: [
          const FtEmpty(title: '用了多少暂时算不出来', message: '同步完成后会自动更新，预算本身还在。'),
          ?edit,
        ],
      );
    }
    final q = widget.query;
    final saved = parseMinor(data['limit_minor']);
    final used = parseMinor(data['spent_minor']);
    final limit = _drag ?? saved;
    final left = limit - used;
    final start = businessDate(q.startDate);
    final whole = businessDate(q.endDateExclusive).difference(start).inDays;
    final today = widget.today;
    final passed = today.compareTo(q.startDate) < 0
        ? 0
        : today.compareTo(q.endDateExclusive) >= 0
        ? whole
        : businessDate(today).difference(start).inDays + 1;
    final rest = whole - passed;
    final String text;
    if (rest == 0) {
      text = '这个月已经过完';
    } else if (passed == 0) {
      text = '这个月还没开始';
    } else if (left <= BigInt.zero) {
      text = '还有 $rest 天';
    } else {
      text = '还有 $rest 天，每天 ${_words.short(left ~/ BigInt.from(rest))} 左右';
    }
    final categories = {
      for (final MapEntry(:key, :value) in (data['categories'] as Map).entries)
        key as String: value as Map,
    };
    final capped = categories.values.fold(
      BigInt.zero,
      (sum, row) => sum + parseMinor(row['limit_minor']),
    );
    final draggable =
        budget.canEdit && !_busy && budget.payload['total'] != null;
    // The scale stays as it is while the end is being dragged.
    final step = _step(saved ~/ BigInt.from(8));
    BigInt up(BigInt value) => step * ((value + step - BigInt.one) ~/ step);
    final scale = [
      up(saved * BigInt.from(4) ~/ BigInt.from(3)),
      up(used * BigInt.from(6) ~/ BigInt.from(5)),
      step,
    ].reduce((a, b) => a > b ? a : b);
    final due = saved * BigInt.from(passed) ~/ BigInt.from(math.max(1, whole));
    final ratio = scale.toDouble();
    return _page(
      figure: FtTopFigure(
        valueKey: const Key('budget-left'),
        lead: left.isNegative ? '超出' : '还剩',
        value: _money(left.abs()),
        text: text,
        turn: q.startDate,
      ),
      picture: FtPlanBand(
        key: const Key('budget-band'),
        used: used.toDouble(),
        limit: limit.toDouble(),
        scale: ratio,
        due: rest > 0 && passed > 0 ? due.toDouble() : null,
        step: step.toDouble(),
        least: capped.toDouble(),
        label: draggable ? '每月预算，左右键调整' : '每月预算',
        value: '预算 ${_money(limit)}，用了 ${_money(used)}',
        usedText: rest > 0 && passed > 0
            ? '今天该到 ${_words.short(due)}'
            : '花了 ${_words.short(used)}',
        limitText: '预算 ${_words.short(limit)}',
        onChanged: !draggable
            ? null
            : (value) {
                // Where it already is: a double cannot hold every amount.
                if (value == limit.toDouble()) return;
                setState(() => _drag = BigInt.from(value.round()));
              },
        onDone: () {
          final next = _drag;
          if (next == null) return;
          if (next == saved) return setState(() => _drag = null);
          _change(
            budget.id,
            (now) => {...now, 'total': _json(next)},
            '每月预算 ${_words.short(next)}',
          );
        },
      ),
      children: [
        FtSplit(
          columns: [
            [
              if (categories.isNotEmpty) _capped(budget, data, categories),
              if (categories.isEmpty) _free(budget, categories),
              ?edit,
            ],
            [if (categories.isNotEmpty) _free(budget, categories), _rule],
          ],
        ),
      ],
    );
  }

  Widget _capped(
    LedgerEntity budget,
    Map<String, Object?> data,
    Map<String, Map> categories,
  ) {
    final ids = categories.keys.toList()
      ..sort(
        (a, b) => parseMinor(
          categories[b]!['limit_minor'],
        ).compareTo(parseMinor(categories[a]!['limit_minor'])),
      );
    return FtBlock(
      '设了上限的',
      note: budget.canEdit ? '点开可以调' : null,
      children: [
        for (final id in ids)
          _cell(
            budget,
            id,
            widget.view.find('category', id)?.name ?? '已删除的分类',
            parseMinor(categories[id]!['limit_minor']),
            parseMinor(categories[id]!['spent_minor']),
          ),
        if (data['other_limit_minor'] != null)
          _cell(
            budget,
            null,
            '其他分类',
            parseMinor(data['other_limit_minor']),
            parseMinor(data['other_spent_minor']),
          ),
      ],
    );
  }

  Widget _cell(
    LedgerEntity budget,
    String? id,
    String name,
    BigInt limit,
    BigInt used,
  ) {
    final left = limit - used, over = left.isNegative;
    final adjustable = id != null && budget.canEdit;
    final open = adjustable && _open == id;
    final step = _step(limit ~/ BigInt.from(3));
    return Padding(
      padding: const EdgeInsets.only(bottom: FlowSpace.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FtLine(
            key: id == null ? null : ValueKey('budget-cap-$id'),
            title: name,
            note: over ? '超出 ${_money(-left)}' : '还剩 ${_money(left)}',
            bad: over,
            amount: _money(used),
            yuan: _words.yuan(used),
            expanded: adjustable ? open : null,
            onTap: !adjustable
                ? null
                : () => setState(() => _open = open ? null : id),
          ),
          FtMiniBand(
            height: 6,
            track: true,
            parts: [
              (
                part: reportRatio(used, limit),
                tone: over ? FtBandTone.over : FtBandTone.plain,
                faded: false,
              ),
            ],
          ),
          FtMore(
            open: open,
            child: !open
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Wrap(
                      spacing: FlowSpace.x2,
                      runSpacing: FlowSpace.x2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(right: FlowSpace.x2),
                          child: Text(
                            '每月最多 ${_words.short(limit)}',
                            style: FlowText.bodySmall.copyWith(
                              color: context.ft.ink2,
                            ),
                          ),
                        ),
                        FtButton.quiet(
                          '− ${_words.short(step)}',
                          onPressed: _busy || limit <= step
                              ? null
                              : () => _cap(budget.id, id, limit - step),
                        ),
                        FtButton.quiet(
                          '+ ${_words.short(step)}',
                          onPressed: _busy
                              ? null
                              : () => _cap(budget.id, id, limit + step),
                        ),
                        FtButton.quiet(
                          '不限',
                          // The last limit of a budget without a total is all
                          // there is to it.
                          onPressed:
                              _busy ||
                                  budget.payload['total'] == null &&
                                      (budget.payload['categories'] as List)
                                              .length <
                                          2
                              ? null
                              : () => _cap(budget.id, id, null),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  /// 花了钱但没有上限的分类；自己或小类已经设过的不在里面。
  Widget _free(LedgerEntity budget, Map<String, Map> categories) {
    final view = widget.view;
    final taken = {for (final id in categories.keys) view.rootCategory(id)};
    final sums = [
      for (final (id, sum) in view.rootExpenses(widget.report))
        if (!taken.contains(id) && id != uncategorizedReportCategory) (id, sum),
    ];
    if (sums.isEmpty) return const SizedBox.shrink();
    return FtBlock(
      '没设上限的',
      children: [
        for (final (id, sum) in sums)
          FtLine(
            key: ValueKey('budget-free-$id'),
            title: view.categoryName(id),
            note: budget.canEdit ? '设个上限' : '',
            amount: _money(sum),
            yuan: _words.yuan(sum),
            onTap: !budget.canEdit || _busy
                ? null
                : () {
                    final step = _step(sum ~/ BigInt.from(2));
                    setState(() => _open = id);
                    _cap(
                      budget.id,
                      id,
                      step * ((sum + step - BigInt.one) ~/ step),
                    );
                  },
          ),
      ],
    );
  }
}
