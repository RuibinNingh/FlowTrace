import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/reporting/reporting.dart';
import '../../data/preferences/app_preferences.dart';
import '../../data/preferences/preferences_scope.dart';
import '../../ui/ui.dart';
import '../shared/money_format.dart';
import '../statistics/report_widgets.dart';

const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

/// 月历：每格是日期和当天金额简写；下方列出选中日的账单。
class LedgerCalendar extends StatefulWidget {
  const LedgerCalendar({
    required this.query,
    required this.report,
    required this.onOpenDay,
    required this.onAddDay,
    required this.canAdd,
    this.weekStartsMonday = true,
    this.onWeekStartChanged,
    this.preferences,
    this.view,
    this.bookId,
    this.today,
    this.onOpenBill,
    super.key,
  });
  final ReportQuery query;
  final ReportResult report;
  final ValueChanged<String> onOpenDay, onAddDay;
  final bool canAdd;
  final bool weekStartsMonday;
  final ValueChanged<bool>? onWeekStartChanged;
  final AppPreferences? preferences;

  /// 用来列出选中日的账单；为 null 时只显示当天合计。
  final LedgerView? view;
  final String? bookId;

  /// 账本时区里的今天（yyyy-MM-dd），加一圈细边框。
  final String? today;
  final ValueChanged<LedgerEntity>? onOpenBill;
  @override
  State<LedgerCalendar> createState() => _LedgerCalendarState();
}

class _LedgerCalendarState extends State<LedgerCalendar> {
  late DateTime _month;
  String? _selected;
  late bool _monday = widget.weekStartsMonday;
  String _mode = 'expense';
  @override
  void initState() {
    super.initState();
    final first = businessDate(widget.query.startDate);
    _month = DateTime.utc(first.year, first.month);
  }

  @override
  void didUpdateWidget(LedgerCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.weekStartsMonday != widget.weekStartsMonday) {
      _monday = widget.weekStartsMonday;
    }
    if (oldWidget.query.startDate != widget.query.startDate ||
        oldWidget.query.endDateExclusive != widget.query.endDateExclusive) {
      final first = businessDate(widget.query.startDate);
      _month = DateTime.utc(first.year, first.month);
      _selected = null;
    }
  }

  AppPreferences get _preferences =>
      widget.preferences ?? AppPreferencesScope.of(context);

  String _money(Money? value) => MoneyFormat.plain(
    _preferences,
    value ??
        Money(
          widget.query.reportCurrency,
          widget.query.reportScale,
          BigInt.zero,
        ),
  );

  /// 格子里的简写：2.8k、1.2万。只用于展示。
  String _short(BigInt minor) {
    if (minor == BigInt.zero || _preferences.hideAmounts) return '';
    final sign = minor.isNegative ? '−' : '';
    final yuan =
        minor.abs().toDouble() /
        BigInt.from(10).pow(widget.query.reportScale).toDouble();
    String trim(double v) => v.toStringAsFixed(1).replaceAll('.0', '');
    if (yuan >= 10000) return '$sign${trim(yuan / 10000)}万';
    if (yuan >= 1000) return '$sign${trim(yuan / 1000)}k';
    return '$sign${yuan.round()}';
  }

  void _move(DateTime month) => setState(() {
    _month = month;
    _selected = null;
  });

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final start = businessDate(widget.query.startDate),
        end = businessDate(widget.query.endDateExclusive);
    final days = DateTime.utc(_month.year, _month.month + 1, 0).day;
    final offset = (_month.weekday - (_monday ? 1 : 0)) % 7;
    final previous = DateTime.utc(_month.year, _month.month - 1);
    final next = DateTime.utc(_month.year, _month.month + 1);
    final labels = _monday
        ? ['一', '二', '三', '四', '五', '六', '日']
        : ['日', '一', '二', '三', '四', '五', '六'];
    final calendar = widget.report.calendar ?? {};
    final x = FlowSpace.page(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(x - 8, FlowSpace.x2, x, 0),
          child: Row(
            children: [
              IconButton(
                tooltip: '上一个日历月',
                onPressed: _month.isAfter(DateTime.utc(start.year, start.month))
                    ? () => _move(previous)
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Text(
                '${_month.year}年${_month.month}月',
                style: FlowText.section.copyWith(color: t.ink),
              ),
              IconButton(
                tooltip: '下一个日历月',
                onPressed: next.isBefore(end) ? () => _move(next) : null,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(x, 0, x, FlowSpace.x2),
          child: Wrap(
            spacing: FlowSpace.x2,
            runSpacing: FlowSpace.x2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FtSegmented<String>(
                segments: const [
                  ('expense', '支出'),
                  ('income', '收入'),
                  ('net', '结余'),
                ],
                selected: _mode,
                onChanged: (v) => setState(() => _mode = v),
              ),
              FtFilterChip(
                '周一开始',
                selected: _monday,
                onTap: () {
                  if (widget.onWeekStartChanged == null) {
                    setState(() => _monday = !_monday);
                  } else {
                    widget.onWeekStartChanged!(!_monday);
                  }
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: x - 4),
          child: Column(
            children: [
              Row(
                key: const Key('calendar-weekday-labels'),
                children: [
                  for (final label in labels)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: FlowText.tag.copyWith(color: t.ink2),
                        ),
                      ),
                    ),
                ],
              ),
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: ((offset + days + 6) ~/ 7) * 7,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisExtent: 56,
                ),
                itemBuilder: (context, index) {
                  final number = index - offset + 1;
                  if (number < 1 || number > days) {
                    return const SizedBox.shrink();
                  }
                  final date = DateTime.utc(_month.year, _month.month, number);
                  final iso = isoBusinessDate(date);
                  return _cell(
                    iso,
                    number,
                    calendar[iso],
                    enabled: !date.isBefore(start) && date.isBefore(end),
                  );
                },
              ),
            ],
          ),
        ),
        if (_selected != null) ..._day(_selected!, calendar[_selected]),
        const ReportNote(
          '按账单日期归到当天。退款、报销算回原账单那天；转账和借还款不算收支。',
          padding: EdgeInsets.fromLTRB(20, 20, 20, 0),
        ),
      ],
    );
  }

  Widget _cell(
    String iso,
    int number,
    ReportTotals? totals, {
    required bool enabled,
  }) {
    final t = context.ft;
    final selected = _selected == iso;
    final today = iso == widget.today;
    final future = widget.today != null && iso.compareTo(widget.today!) > 0;
    final Money? value = totals == null
        ? null
        : switch (_mode) {
            'income' => totals.income,
            'net' => totals.net,
            _ => totals.expense,
          };
    final short = enabled && value != null ? _short(value.minor) : '';
    final ink = selected
        ? t.ground
        : !enabled || future
        ? t.ink3
        : t.ink;
    return InkWell(
      key: ValueKey('calendar-$iso'),
      borderRadius: BorderRadius.circular(FlowRadius.glyph),
      onTap: enabled ? () => setState(() => _selected = iso) : null,
      child: Container(
        margin: const EdgeInsets.all(2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? t.ink : null,
          borderRadius: BorderRadius.circular(FlowRadius.glyph),
          border: today && !selected
              ? Border.all(color: t.accent, width: 1.5)
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$number',
              style: FlowText.bodySmall.copyWith(
                height: 1.2,
                color: ink,
                fontWeight: today ? FontWeight.w600 : null,
                fontFeatures: FlowText.tabular,
              ),
            ),
            SizedBox(
              height: 14,
              child: Text(
                short,
                maxLines: 1,
                style: FlowText.micro.copyWith(
                  color: selected
                      ? t.surface2
                      : _mode == 'income'
                      ? t.income
                      : t.ink2,
                  fontFeatures: FlowText.tabular,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _day(String day, ReportTotals? totals) {
    final d = businessDate(day);
    final hidden = _preferences.hideAmounts;
    final income = totals?.income;
    final expense = totals?.expense;
    final sums = hidden
        ? null
        : [
            if (expense != null && expense.minor != BigInt.zero)
              '支出 ${_money(expense)}',
            if (income != null && income.minor != BigInt.zero)
              '收入 ${_money(income)}',
          ].join('　');
    final view = widget.view;
    final bills = view == null
        ? <LedgerEntity>[]
        : (view.bills
              .where(
                (b) =>
                    (widget.bookId == null || b.scopeId == widget.bookId) &&
                    b.payload['business_date'] == day,
              )
              .toList()
            ..sort((a, b) => b.id.compareTo(a.id)));
    return [
      FtDayHeader(
        key: const Key('calendar-day-header'),
        title: '${d.month}月${d.day}日',
        caption: _weekdays[d.weekday - 1],
        trailing: sums == null || sums.isEmpty ? null : sums,
      ),
      if (view != null && bills.isEmpty) const ReportNote('这天没有记账。'),
      for (var i = 0; i < bills.length; i++)
        _billRow(view!, bills[i], last: i == bills.length - 1),
      Padding(
        padding: ftPagePadding(context, top: FlowSpace.x3),
        child: Wrap(
          spacing: FlowSpace.x2,
          runSpacing: FlowSpace.x2,
          children: [
            FtButton.quiet(
              '补记一笔',
              key: const Key('calendar-add-entry'),
              icon: Icons.add_rounded,
              onPressed: widget.canAdd ? () => widget.onAddDay(day) : null,
            ),
            FtButton.text('在搜索里看这天', onPressed: () => widget.onOpenDay(day)),
          ],
        ),
      ),
    ];
  }

  Widget _billRow(LedgerView view, LedgerEntity bill, {bool last = false}) {
    final prefs = _preferences;
    final p = bill.payload;
    final money = Money.fromJson(p['money']);
    final type = p['bill_type'];
    final category = p['category_id'] == null
        ? null
        : view.find('category', p['category_id'] as String);
    final name =
        category?.name ??
        switch (type) {
          'income' => '收入',
          'expense' => '未分类支出',
          'transfer' => '转账',
          'refund' => '退款',
          'reimbursement' => '报销',
          _ => '账务记录',
        };
    final parentId = category?.payload['parent_id'];
    final presentation = BillPresentation.create(
      preferences: prefs,
      category: name,
      note: p['note'] as String? ?? '',
      parentCategory: parentId is String
          ? view.find('category', parentId)?.name
          : null,
    );
    final accountId = p['account_id'] ?? p['from_account_id'];
    final account = accountId is String
        ? view.find('account', accountId)?.name
        : null;
    final subtitle = [
      ?presentation.subtitle,
      ?account,
    ].where((part) => part.isNotEmpty).join(' · ');
    final tone = MoneyFormat.tone(type);
    return FtLedgerRow(
      key: ValueKey('calendar-bill-${bill.id}'),
      leading: !prefs.showCategoryIcons
          ? null
          : type == 'transfer'
          ? const FtGlyph('', icon: Icons.swap_horiz_rounded)
          : FtGlyph.of(
              name,
              glyph: category?.payload['glyph'] as String?,
              tone: type == 'income' ? FtGlyphTone.income : FtGlyphTone.neutral,
            ),
      title: presentation.title,
      subtitle: subtitle.isEmpty ? null : subtitle,
      tag: bill.conflicted
          ? '有冲突'
          : type == 'refund'
          ? '退款'
          : type == 'reimbursement'
          ? '报销'
          : null,
      trailing: FtAmount(
        MoneyFormat.signed(
          prefs,
          money,
          type,
          bookCurrency: widget.query.reportCurrency,
        ),
        tone: tone,
        color: MoneyFormat.colorOverride(context, prefs, tone),
      ),
      divider: !last,
      onTap: widget.onOpenBill == null ? null : () => widget.onOpenBill!(bill),
    );
  }
}
