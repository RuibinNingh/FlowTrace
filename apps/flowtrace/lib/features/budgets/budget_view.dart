import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/reporting/reporting.dart';
import '../../ui/ui.dart';
import '../shared/money_format.dart';
import '../statistics/report_widgets.dart';
import 'budget_editor.dart';

/// 「预算」：本期已用百分比、总预算和各分类的预算条，以及设置入口。
class BudgetView extends StatefulWidget {
  const BudgetView({
    required this.app,
    required this.space,
    required this.book,
    required this.view,
    required this.query,
    required this.report,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final LedgerEntity book;
  final LedgerView view;
  final ReportQuery query;
  final ReportResult report;
  @override
  State<BudgetView> createState() => _BudgetViewState();
}

class _BudgetViewState extends State<BudgetView> {
  bool _busy = false;
  bool get _current =>
      mounted &&
      widget.app.space?.id == widget.space.id &&
      !widget.app.switchingSpace;
  List<LedgerEntity> get _matching => widget.view.budgets
      .where(
        (b) =>
            b.scopeId == widget.book.id &&
            b.payload['period_start'] == widget.query.startDate &&
            b.payload['period_end_exclusive'] == widget.query.endDateExclusive,
      )
      .toList();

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

  String _amount(Object? value) => MoneyFormat.plain(
    widget.app.preferences.value,
    Money(
      widget.query.reportCurrency,
      widget.query.reportScale,
      parseMinor(value),
    ),
  );

  Widget _limit(
    String name,
    Object? limit,
    Object? spent,
    Object? remaining, {
    Key? key,
  }) {
    final t = context.ft;
    final ceiling = parseMinor(limit),
        used = parseMinor(spent),
        left = parseMinor(remaining);
    return Padding(
      key: key,
      padding: ftPagePadding(context, top: FlowSpace.x3, bottom: FlowSpace.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FlowText.body.copyWith(color: t.ink),
                ),
              ),
              const SizedBox(width: FlowSpace.x2),
              Flexible(
                child: Text(
                  '限额 ${_amount(limit)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FlowText.caption.copyWith(
                    color: t.ink2,
                    fontFeatures: FlowText.tabular,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: FlowSpace.x2),
          FtMeter(
            value: reportRatio(used, ceiling),
            over: left.isNegative,
            left: '已用 ${_amount(spent)}',
            right: left.isNegative
                ? '超出 ${_amount(left.abs().toString())}'
                : '剩余 ${_amount(left.toString())}',
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) => widget.app.preferences.value.hideAmounts
        ? const FtEmpty(title: '预算金额已隐藏', message: '关闭“隐藏金额”后查看预算。')
        : _content(context),
  );

  Widget _content(BuildContext context) {
    final t = context.ft;
    final matching = _matching;
    final (previousStart, previousEnd) = periodBounds(
      isoBusinessDate(
        businessDate(widget.query.startDate).subtract(const Duration(days: 1)),
      ),
      widget.book.payload['month_start_day'] as int? ?? 1,
    );
    final previous = widget.view.budgets
        .where(
          (b) =>
              b.scopeId == widget.book.id &&
              b.payload['period_start'] == previousStart &&
              b.payload['period_end_exclusive'] == previousEnd,
        )
        .toList();
    final data = widget.report.budget;
    final canCreate = widget.view.canCreate('budget', widget.book.id);
    final List<Widget> children;
    if (matching.length > 1) {
      children = [
        ReportNote(
          '这期有 ${matching.length} 份预算，删掉多余的、只留一份后才能统计。',
          danger: true,
          padding: ftPagePadding(
            context,
            top: FlowSpace.x5,
            bottom: FlowSpace.x3,
          ),
        ),
        FtGroup(
          children: [
            for (var i = 0; i < matching.length; i++)
              FtListItem(
                title: '预算 ${i + 1}',
                subtitle: matching[i].pending ? '还没同步' : null,
                trailing: matching[i].canEdit
                    ? IconButton(
                        tooltip: '删除重复预算',
                        onPressed: _busy ? null : () => _delete(matching[i]),
                        icon: Icon(Icons.delete_outline_rounded, color: t.ink2),
                      )
                    : null,
              ),
          ],
        ),
      ];
    } else if (matching.isEmpty) {
      children = [
        Padding(
          padding: ftPagePadding(
            context,
            top: FlowSpace.x8,
            bottom: FlowSpace.x4,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('这期还没有预算', style: FlowText.leadSmall.copyWith(color: t.ink)),
              const SizedBox(height: FlowSpace.x3),
              Text(
                '可以设一个总预算，也可以按分类分别设。',
                style: FlowText.caption.copyWith(color: t.ink2),
              ),
              const SizedBox(height: FlowSpace.x5),
              Wrap(
                spacing: FlowSpace.x2,
                runSpacing: FlowSpace.x2,
                children: [
                  FtButton(
                    '设置本期预算',
                    key: const Key('create-budget'),
                    onPressed: canCreate ? () => _edit() : null,
                  ),
                  if (previous.length == 1)
                    FtButton.text(
                      '沿用上期预算',
                      key: const Key('copy-previous-budget'),
                      onPressed: canCreate
                          ? () => _edit(copy: previous.single.payload)
                          : null,
                    ),
                ],
              ),
            ],
          ),
        ),
      ];
    } else {
      final budget = matching.single;
      children = [
        if (data == null || !widget.report.available)
          ReportNote(
            '预算用了多少暂时算不出来，同步完成后会自动更新。',
            padding: ftPagePadding(
              context,
              top: FlowSpace.x6,
              bottom: FlowSpace.x4,
            ),
          )
        else ...[
          FtHeroBlock(
            key: const Key('budget-summary'),
            children: [
              FtHeroNumber(
                label: '本期已用',
                value: reportWholePercent(
                  parseMinor(data['spent_minor']),
                  parseMinor(data['limit_minor']),
                ),
                suffix: '%',
                tone: parseMinor(data['remaining_minor']) < BigInt.zero
                    ? FtTone.danger
                    : FtTone.neutral,
              ),
            ],
          ),
          _limit(
            '总预算',
            data['limit_minor'],
            data['spent_minor'],
            data['remaining_minor'],
            key: const Key('budget-total-meter'),
          ),
          if ((data['categories'] as Map).isNotEmpty ||
              data['other_limit_minor'] != null)
            const ReportHeader('分类预算'),
          for (final entry in (data['categories'] as Map).entries)
            _limit(
              widget.view.find('category', entry.key as String)?.name ??
                  '已删除的分类',
              (entry.value as Map)['limit_minor'],
              (entry.value as Map)['spent_minor'],
              (entry.value as Map)['remaining_minor'],
            ),
          if (data['other_limit_minor'] != null)
            _limit(
              '其他分类',
              data['other_limit_minor'],
              data['other_spent_minor'],
              (parseMinor(data['other_limit_minor']) -
                      parseMinor(data['other_spent_minor']))
                  .toString(),
            ),
          ReportNote(
            data['includes_other_categories'] == true
                ? '总预算包含所有分类的支出。'
                : '只统计设了预算的分类（含子分类）。',
          ),
        ],
        if (budget.canEdit)
          Padding(
            padding: ftPagePadding(context, top: FlowSpace.x5),
            child: Wrap(
              spacing: FlowSpace.x2,
              runSpacing: FlowSpace.x2,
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
            ),
          ),
      ];
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...children,
        ReportNote(
          '“不计入预算”和“不计入收支”各管各的。退款、报销会减少原账单那个月的预算占用。',
          padding: ftPagePadding(context, top: FlowSpace.x6),
        ),
      ],
    );
  }
}
