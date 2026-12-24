import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/reporting/reporting.dart';
import '../../ui/ui.dart';
import '../shared/money_format.dart';
import '../statistics/report_widgets.dart' show reportRatio;

const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String weekdayOf(String day) => _weekdays[businessDate(day).weekday - 1];

String monthDayOf(String day) {
  final d = businessDate(day);
  return '${d.month}月${d.day}日';
}

/// 「流水」页：月份切换、本期大数字、按日分组的账单（或日历），宽屏右侧概览。
class HomeLedgerTab extends StatefulWidget {
  const HomeLedgerTab({
    required this.app,
    required this.space,
    required this.view,
    required this.book,
    required this.today,
    required this.month,
    required this.onMonthChanged,
    required this.onPickPeriod,
    required this.onEntry,
    required this.onDetail,
    required this.onSearch,
    required this.onOpenStats,
    required this.onBillMenu,
    required this.syncBadge,
    this.onImport,
    this.freshIds = const {},
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final LedgerView view;
  final LedgerEntity book;

  /// 账本时区里的今天（yyyy-MM-dd）。
  final String today;
  final DateTime month;
  final ValueChanged<DateTime> onMonthChanged;
  final VoidCallback onPickPeriod;
  final VoidCallback? onEntry;
  final ValueChanged<LedgerEntity> onDetail;
  final void Function({String? day}) onSearch;
  final ValueChanged<int> onOpenStats;
  final void Function(LedgerEntity bill, Offset position) onBillMenu;
  final VoidCallback? onImport;
  final Widget syncBadge;

  /// 刚出现的账单（新记的、刚导入的），会闪一下。
  final Set<String> freshIds;

  @override
  State<HomeLedgerTab> createState() => _HomeLedgerTabState();
}

class _HomeLedgerTabState extends State<HomeLedgerTab> {
  final _scroll = ScrollController();
  final _asideScroll = ScrollController();
  bool _calendar = false;
  String? _selectedDay;
  Stream<ReportResult>? _reportStream;
  String? _reportSignature;

  AppPreferences get _prefs => widget.app.preferences.value;
  Map<String, Object?> get _bookPayload => widget.book.payload;
  String get _mode => _bookPayload['display_mode'] as String? ?? 'month';
  String get _currency => _bookPayload['currency'] as String;

  @override
  void dispose() {
    _scroll.dispose();
    _asideScroll.dispose();
    super.dispose();
  }

  (String, String?) _period(List<String> allDays) {
    final monthStart = _bookPayload['month_start_day'] as int? ?? 1;
    final (start, end) = periodBounds(
      isoBusinessDate(widget.month),
      monthStart,
    );
    return switch (_mode) {
      'all' => (
        allDays.firstOrNull ?? start,
        allDays.isEmpty
            ? end
            : allDays.last == '9999-12-31'
            ? null
            : isoBusinessDate(
                businessDate(allDays.last).add(const Duration(days: 1)),
              ),
      ),
      'year' => (
        '${widget.month.year}-01-01',
        '${widget.month.year + 1}-01-01',
      ),
      _ => (start, end),
    };
  }

  Stream<ReportResult>? _reports(ReportQuery? query) {
    final signature = query == null
        ? null
        : '${query.bookId}:${query.reportCurrency}:${query.startDate}:${query.endDateExclusive}';
    if (signature != _reportSignature) {
      _reportSignature = signature;
      _reportStream = query == null
          ? null
          : LedgerReportingService(
              widget.app.repository,
            ).watch(widget.space, query);
    }
    return _reportStream;
  }

  void _shiftPeriod(int delta) {
    final m = widget.month;
    widget.onMonthChanged(
      _mode == 'year'
          ? DateTime(m.year + delta, m.month, 1)
          : DateTime(m.year, m.month + delta, 1),
    );
    setState(() => _selectedDay = null);
  }

  String get _periodTitle => switch (_mode) {
    'all' => '全部账单',
    'year' => '${widget.month.year}年',
    _ => '${widget.month.month}月',
  };

  String get _heroLabel => switch (_mode) {
    'all' => '累计支出',
    'year' => '${widget.month.year}年支出',
    _ => '${widget.month.month}月支出',
  };

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final allBills = widget.view.bills
        .where((b) => b.payload['book_id'] == book.id)
        .toList();
    final allDays =
        allBills.map((b) => b.payload['business_date'] as String).toList()
          ..sort();
    final (start, end) = _period(allDays);
    final bills =
        allBills.where((b) {
          final day = b.payload['business_date'] as String;
          return _mode == 'all' ||
              day.compareTo(start) >= 0 &&
                  (end == null || day.compareTo(end) < 0);
        }).toList()..sort((a, b) {
          final d = (b.payload['business_date'] as String).compareTo(
            a.payload['business_date'] as String,
          );
          return d != 0 ? d : b.id.compareTo(a.id);
        });
    final query = end == null
        ? null
        : ReportQuery(
            bookId: book.id,
            reportCurrency: _currency,
            reportScale: currencyScales[_currency]!,
            startDate: start,
            endDateExclusive: end,
          );
    final stream = _reports(query);
    return StreamBuilder<ReportResult>(
      stream: stream,
      builder: (context, snapshot) {
        final valid =
            !snapshot.hasError &&
            widget.app.space?.id == widget.space.id &&
            !widget.app.switchingSpace;
        final report = valid ? snapshot.data : null;
        return _layout(context, bills, query, report);
      },
    );
  }

  Widget _layout(
    BuildContext context,
    List<LedgerEntity> bills,
    ReportQuery? query,
    ReportResult? report,
  ) {
    final wide = FlowLayout.isWide(context);
    final top = _topBar(context, wide);
    final showAside =
        wide &&
        (_prefs.showHomeSummary ||
            _prefs.showHomeBudget ||
            _prefs.showHomeTrend);
    Widget list(BuildContext context) => RefreshIndicator(
      onRefresh: _refresh,
      child: ListView(
        key: const Key('home-transactions-list'),
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top,
          bottom: 120,
        ),
        children: [
          if (!wide && _prefs.showHomeSummary) _hero(context, query, report),
          if (!wide && !_prefs.showHomeSummary && _prefs.showHomeBudget)
            Padding(
              padding: ftPagePadding(context, top: 8, bottom: 12),
              child: _budget(query, report),
            ),
          if (_calendar && _mode == 'month')
            ..._calendarView(context, bills, report)
          else if (bills.isEmpty)
            _empty()
          else
            ..._ledger(context, bills),
        ],
      ),
    );
    final body = showAside
        ? Row(
            key: const Key('home-desktop-panes'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Builder(builder: list)),
              SizedBox(
                width: FlowLayout.aside + FlowSpace.x8,
                child: Scrollbar(
                  controller: _asideScroll,
                  child: SingleChildScrollView(
                    controller: _asideScroll,
                    padding: EdgeInsets.fromLTRB(
                      0,
                      FtBarLayout.floats(context) ? 20 : 4,
                      FlowSpace.x8,
                      80,
                    ),
                    child: _aside(context, query, report),
                  ),
                ),
              ),
            ],
          )
        : Builder(builder: list);
    return FtBarLayout(
      bar: top,
      // The bar stays above the bills, so that they pass under it.
      barRight: showAside ? FlowLayout.aside + FlowSpace.x8 : 0,
      child: body,
    );
  }

  Future<void> _refresh() async {
    final report = await widget.app.autoSync.syncNow();
    if (!mounted) return;
    if (report == null && !widget.app.canSync) {
      showFtToast(context, '现在离线，联网后会自动同步。');
    }
  }

  FtTopBar _topBar(BuildContext context, bool wide) {
    final t = context.ft;
    final canMove = _mode != 'all';
    final atEnd =
        _mode == 'month' &&
        isoBusinessDate(
              DateTime(widget.month.year, widget.month.month, 1),
            ).compareTo(widget.today.substring(0, 7)) >=
            0;
    return FtTopBar(
      leading: canMove
          ? IconButton(
              tooltip: _mode == 'year' ? '上一年' : '上个月',
              onPressed: () => _shiftPeriod(-1),
              icon: Icon(Icons.chevron_left_rounded, color: t.ink2),
            )
          : null,
      titleWidget: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: InkWell(
              key: const Key('home-period'),
              borderRadius: BorderRadius.circular(FlowRadius.segment),
              onTap: widget.onPickPeriod,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text.rich(
                  TextSpan(
                    text: _periodTitle,
                    children: [
                      if (_mode == 'month' && wide)
                        TextSpan(
                          text: '  ${widget.month.year}',
                          style: FlowText.label.copyWith(color: t.ink2),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (wide ? FlowText.titleWide : FlowText.title).copyWith(
                    color: t.ink,
                  ),
                ),
              ),
            ),
          ),
          if (canMove)
            IconButton(
              tooltip: _mode == 'year' ? '下一年' : '下个月',
              onPressed: atEnd ? null : () => _shiftPeriod(1),
              icon: const Icon(Icons.chevron_right_rounded),
            ),
        ],
      ),
      actions: [
        if (!wide) widget.syncBadge,
        if (_mode == 'month')
          IconButton(
            key: const Key('home-calendar-toggle'),
            tooltip: _calendar ? '列表' : '日历',
            onPressed: () => setState(() => _calendar = !_calendar),
            icon: Icon(
              _calendar
                  ? Icons.format_list_bulleted_rounded
                  : Icons.calendar_today_outlined,
              size: 20,
            ),
          ),
        IconButton(
          tooltip: '搜索账单（Ctrl+Alt+F）',
          key: const Key('open-bill-search'),
          onPressed: () => widget.onSearch(),
          icon: const Icon(Icons.search_rounded),
        ),
      ],
    );
  }

  Widget _empty() {
    final imported = widget.view.bills.any(
      (b) => b.payload['book_id'] == widget.book.id,
    );
    return FtEmpty(
      label: _periodTitle,
      title: _mode == 'month' ? '这个月还没有账单' : '这段时间还没有账单',
      message: imported || widget.onImport == null
          ? '点“记一笔”，记下第一笔收支。'
          : '以前在钱迹记过账？把导出的文件导入进来，历史账单就都在这里了。',
      action: imported || widget.onImport == null ? null : '从钱迹导入',
      onAction: widget.onImport,
      secondary: widget.onEntry == null ? null : '记一笔',
      onSecondary: widget.onEntry,
    );
  }

  // ---------------------------------------------------------------- 大数字

  String _money(Object? minor) => MoneyFormat.plain(
    _prefs,
    Money(_currency, currencyScales[_currency]!, parseMinor(minor)),
  );

  Widget _hero(
    BuildContext context,
    ReportQuery? query,
    ReportResult? report, {
    EdgeInsets? padding,
  }) {
    final totals = report?.available == true ? report!.totals : null;
    final waiting = totals == null;
    return FtHeroBlock(
      key: const Key('home-summary-card'),
      padding: padding,
      children: [
        FtLabel(_heroLabel),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: FtHeroNumber(
            key: const Key('home-expense'),
            prefix: waiting || _prefs.hideAmounts
                ? null
                : MoneyFormat.symbol(_currency),
            value: waiting ? '待核对' : MoneyFormat.plain(_prefs, totals.expense),
          ),
        ),
        const SizedBox(height: FlowSpace.x4),
        FtKeyValues([
          FtKeyValue(
            '收入',
            waiting ? '—' : MoneyFormat.plain(_prefs, totals.income),
            tone: FtTone.income,
          ),
          FtKeyValue(
            '结余',
            waiting ? '—' : MoneyFormat.plain(_prefs, totals.net),
          ),
        ]),
        if (report != null && !report.available || query == null) ...[
          const SizedBox(height: FlowSpace.x3),
          Text(
            '汇总还在核对，同步完成后会自动更新。',
            style: FlowText.captionSmall.copyWith(color: context.ft.ink2),
          ),
        ],
        if (_prefs.showHomeBudget && _mode == 'month') ...[
          const SizedBox(height: FlowSpace.x5),
          _budget(query, report),
        ],
      ],
    );
  }

  Widget _budget(ReportQuery? query, ReportResult? report) {
    final data = report?.available == true ? report!.budget : null;
    if (data == null || _prefs.hideAmounts) {
      return KeyedSubtree(
        key: const Key('home-budget-card'),
        child: data == null
            ? const SizedBox.shrink()
            : const FtMeter(value: 0, left: '预算金额已隐藏'),
      );
    }
    final spent = parseMinor(data['spent_minor']);
    final limit = parseMinor(data['limit_minor']);
    final remaining = parseMinor(data['remaining_minor']);
    final over = remaining < BigInt.zero;
    return FtMeter(
      key: const Key('home-budget-card'),
      value: reportRatio(spent, limit),
      over: over,
      left: '预算 ${_money(data['limit_minor'])}',
      right: over
          ? '超出 ${_money((-remaining).toString())}'
          : '还剩 ${_money(data['remaining_minor'])}',
    );
  }

  // ---------------------------------------------------------------- 账单列表

  List<Widget> _ledger(BuildContext context, List<LedgerEntity> bills) {
    final groups = <String, List<LedgerEntity>>{};
    for (final bill in bills) {
      groups
          .putIfAbsent(bill.payload['business_date'] as String, () => [])
          .add(bill);
    }
    return [
      for (final entry in groups.entries) ...[
        _dayHeader(entry.key, entry.value),
        for (var i = 0; i < entry.value.length; i++)
          _billRow(entry.value[i], last: i == entry.value.length - 1),
      ],
    ];
  }

  String _dayTitle(String day) {
    if (day == widget.today) return '今天';
    final yesterday = isoBusinessDate(
      businessDate(widget.today).subtract(const Duration(days: 1)),
    );
    if (day == yesterday) return '昨天';
    return monthDayOf(day);
  }

  Widget _dayHeader(String day, List<LedgerEntity> bills) {
    var expense = BigInt.zero, income = BigInt.zero;
    for (final bill in bills) {
      final money = Money.fromJson(bill.payload['money']);
      if (money.currency != _currency) continue;
      switch (bill.payload['bill_type']) {
        case 'expense':
          expense += money.minor;
        case 'income':
          income += money.minor;
      }
    }
    final title = _dayTitle(day);
    final caption = title == monthDayOf(day)
        ? weekdayOf(day)
        : '${monthDayOf(day)} ${weekdayOf(day)}';
    final sums = _prefs.hideAmounts
        ? null
        : [
            if (expense > BigInt.zero) '支出 ${_money(expense.toString())}',
            if (income > BigInt.zero) '收入 ${_money(income.toString())}',
          ].join('　');
    return FtDayHeader(
      title: day == '9999-12-31' ? '未定日期' : title,
      caption: day == '9999-12-31' ? null : caption,
      trailing: sums == null || sums.isEmpty ? null : sums,
    );
  }

  Widget _billRow(LedgerEntity bill, {bool last = false}) {
    final view = widget.view;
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
      preferences: _prefs,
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
    final glyphTone = type == 'income'
        ? FtGlyphTone.income
        : FtGlyphTone.neutral;
    return FtLedgerRow(
      key: ValueKey('bill-${bill.id}'),
      leading: !_prefs.showCategoryIcons
          ? null
          : type == 'transfer'
          ? const FtGlyph('', icon: Icons.swap_horiz_rounded)
          : FtGlyph.of(
              name,
              glyph: category?.payload['glyph'] as String?,
              tone: glyphTone,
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
        MoneyFormat.signed(_prefs, money, type, bookCurrency: _currency),
        tone: tone,
        color: MoneyFormat.colorOverride(context, _prefs, tone),
      ),
      highlight: widget.freshIds.contains(bill.id),
      divider: !last,
      onTap: () => widget.onDetail(bill),
      onSecondaryTapDown: (details) =>
          widget.onBillMenu(bill, details.globalPosition),
    );
  }

  // ---------------------------------------------------------------- 日历

  List<Widget> _calendarView(
    BuildContext context,
    List<LedgerEntity> bills,
    ReportResult? report,
  ) {
    final t = context.ft;
    final monthStart = _bookPayload['month_start_day'] as int? ?? 1;
    final (start, end) = periodBounds(
      isoBusinessDate(widget.month),
      monthStart,
    );
    final days = <String>[];
    for (
      var d = businessDate(start);
      isoBusinessDate(d).compareTo(end) < 0;
      d = d.add(const Duration(days: 1))
    ) {
      days.add(isoBusinessDate(d));
    }
    final monday = _prefs.weekStartsMonday;
    final first = businessDate(days.first).weekday; // 1 = Monday
    final lead = monday ? first - 1 : first % 7;
    final calendar = report?.available == true ? report!.calendar : null;
    final selected =
        _selectedDay ?? (days.contains(widget.today) ? widget.today : null);
    final heads = monday
        ? ['一', '二', '三', '四', '五', '六', '日']
        : ['日', '一', '二', '三', '四', '五', '六'];
    String short(BigInt minor) {
      final yuan =
          minor.toDouble() /
          BigInt.from(10).pow(currencyScales[_currency]!).toDouble();
      if (yuan >= 10000) {
        return '${(yuan / 10000).toStringAsFixed(1).replaceAll('.0', '')}万';
      }
      if (yuan >= 1000) {
        return '${(yuan / 1000).toStringAsFixed(1).replaceAll('.0', '')}k';
      }
      return yuan.round().toString();
    }

    final cells = <Widget>[
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (final day in days)
        Builder(
          builder: (context) {
            final expense = calendar?[day]?.expense.minor ?? BigInt.zero;
            final isSelected = day == selected;
            final future = day.compareTo(widget.today) > 0;
            return InkWell(
              key: ValueKey('home-calendar-$day'),
              borderRadius: BorderRadius.circular(FlowRadius.glyph),
              onTap: () => setState(() => _selectedDay = day),
              child: Container(
                margin: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: isSelected ? t.ink : null,
                  borderRadius: BorderRadius.circular(FlowRadius.glyph),
                  border: day == widget.today && !isSelected
                      ? Border.all(color: t.lineStrong, width: 1.5)
                      : null,
                ),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '${businessDate(day).day}',
                      style: FlowText.bodySmall.copyWith(
                        height: 1.2,
                        color: isSelected
                            ? t.ground
                            : future
                            ? t.ink3
                            : t.ink,
                        fontFeatures: FlowText.tabular,
                      ),
                    ),
                    SizedBox(
                      height: 14,
                      child: Text(
                        expense > BigInt.zero && !_prefs.hideAmounts
                            ? short(expense)
                            : '',
                        style: FlowText.micro.copyWith(
                          color: isSelected ? t.surface2 : t.ink2,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
    ];
    final dayBills = selected == null
        ? <LedgerEntity>[]
        : bills.where((b) => b.payload['business_date'] == selected).toList();
    final x = FlowSpace.page(context) - 6;
    return [
      Padding(
        padding: EdgeInsets.fromLTRB(x, 4, x, 8),
        child: Column(
          children: [
            Row(
              children: [
                for (final head in heads)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        head,
                        textAlign: TextAlign.center,
                        style: FlowText.tag.copyWith(color: t.ink2),
                      ),
                    ),
                  ),
              ],
            ),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.05,
              children: cells,
            ),
          ],
        ),
      ),
      if (selected != null) ...[
        FtDayHeader(
          title: _dayTitle(selected),
          caption: weekdayOf(selected),
          trailing: dayBills.isEmpty ? null : '${dayBills.length} 笔',
        ),
        if (dayBills.isEmpty)
          Padding(
            padding: ftPagePadding(context, top: 16),
            child: Text(
              '这天没有记账。',
              style: FlowText.caption.copyWith(color: t.ink2),
            ),
          ),
        for (var i = 0; i < dayBills.length; i++)
          _billRow(dayBills[i], last: i == dayBills.length - 1),
      ],
    ];
  }

  // ---------------------------------------------------------------- 宽屏概览

  Widget _aside(
    BuildContext context,
    ReportQuery? query,
    ReportResult? report,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_prefs.showHomeSummary)
          _hero(
            context,
            query,
            report,
            padding: const EdgeInsets.only(top: 8, bottom: 8),
          )
        else if (_prefs.showHomeBudget && _mode == 'month')
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: _budget(query, report),
          ),
        if (_prefs.showHomeTrend) ...[
          FtSectionHeader(
            '每日支出',
            padding: const EdgeInsets.only(top: 28, bottom: 10),
          ),
          KeyedSubtree(
            key: const Key('home-trend-card'),
            child: _chart(context, query, report),
          ),
          FtSectionHeader(
            '花在哪儿',
            action: '全部统计',
            onAction: () => widget.onOpenStats(0),
            padding: const EdgeInsets.only(top: 28, bottom: 4),
          ),
          _ranking(context, report, 4),
        ],
      ],
    );
  }

  Widget _chart(
    BuildContext context,
    ReportQuery? query,
    ReportResult? report,
  ) {
    final t = context.ft;
    if (_prefs.hideAmounts) {
      return Text(
        '金额已隐藏，数值趋势图暂不展示。',
        style: FlowText.caption.copyWith(color: t.ink2),
      );
    }
    final calendar = report?.available == true ? report!.calendar : null;
    if (query == null || calendar == null || _mode != 'month') {
      return Text(
        _mode == 'month' ? '趋势资料还在核对。' : '切换到按月查看时显示每日支出。',
        style: FlowText.caption.copyWith(color: t.ink2),
      );
    }
    final bars = <FtBar>[];
    var index = 0;
    final scale = currencyScales[_currency]!;
    for (
      var d = businessDate(query.startDate);
      isoBusinessDate(d).compareTo(query.endDateExclusive) < 0;
      d = d.add(const Duration(days: 1))
    ) {
      final day = isoBusinessDate(d);
      final minor = calendar[day]?.expense.minor ?? BigInt.zero;
      bars.add(
        FtBar(
          value: minor.toDouble(),
          label: '${monthDayOf(day)} ${weekdayOf(day)}',
          valueText:
              '${MoneyFormat.symbol(_currency)}${_money(minor.toString())}',
          axisLabel: index % 7 == 0 ? '${d.day}日' : null,
          highlight: day == widget.today,
          future: day.compareTo(widget.today) > 0,
        ),
      );
      index++;
    }
    final unit = BigInt.from(10).pow(scale).toDouble();
    return FtBarChart(
      bars: bars,
      height: 132,
      semanticLabel: '${widget.month.month}月每日支出',
      tickFormat: (v) {
        final yuan = v / unit;
        return yuan >= 10000
            ? '${(yuan / 10000).toStringAsFixed(yuan % 10000 == 0 ? 0 : 1)}万'
            : yuan.round().toString();
      },
    );
  }

  Widget _ranking(BuildContext context, ReportResult? report, int limit) {
    final t = context.ft;
    final values = report?.available == true
        ? report!.categoryExpenseMinor
        : null;
    if (values == null || values.isEmpty || _prefs.hideAmounts) {
      return Text(
        values == null
            ? '分类资料还在核对。'
            : _prefs.hideAmounts
            ? '金额已隐藏。'
            : '这段时间没有支出。',
        style: FlowText.caption.copyWith(color: t.ink2),
      );
    }
    final rows =
        values.entries
            .map((e) => MapEntry(e.key, parseMinor(e.value)))
            .where((e) => e.value > BigInt.zero)
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    final total = rows.fold(BigInt.zero, (s, e) => s + e.value);
    if (rows.isEmpty || total == BigInt.zero) {
      return Text('这段时间没有支出。', style: FlowText.caption.copyWith(color: t.ink2));
    }
    final shown = rows.take(limit).toList();
    final rest = rows.skip(limit).fold(BigInt.zero, (s, e) => s + e.value);
    final max = shown.first.value;
    String nameOf(String id) => id == uncategorizedReportCategory
        ? '未分类'
        : widget.view.find('category', id)?.name ?? '未分类';
    FtRankItem item(String glyph, String name, BigInt value, bool first) =>
        FtRankItem(
          glyph: glyph,
          name: name,
          amount: _money(value.toString()),
          share: '${(value * BigInt.from(100) ~/ total)}%',
          ratio: value.toDouble() / max.toDouble(),
          first: first,
          onTap: () => widget.onOpenStats(0),
        );
    return Column(
      children: [
        for (var i = 0; i < shown.length; i++)
          item(
            FtGlyph.glyphFor(
              nameOf(shown[i].key),
              widget.view.find('category', shown[i].key)?.payload['glyph']
                  as String?,
            ),
            nameOf(shown[i].key),
            shown[i].value,
            i == 0,
          ),
        if (rest > BigInt.zero)
          item('…', '其他 ${rows.length - limit} 类', rest, false),
      ],
    );
  }
}
