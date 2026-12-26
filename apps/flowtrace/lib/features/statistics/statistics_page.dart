import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_query.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../data/preferences/app_preferences.dart';
import '../../data/preferences/preferences_controller.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/ledger/timezone_rules.dart';
import '../../domain/reporting/reporting.dart' show uncategorizedReportCategory;
import '../../ui/ui.dart';
import '../budgets/budget_view.dart';
import '../calendar/calendar_view.dart';
import '../entry/entry_route.dart';
import '../home/pulse_view.dart';
import '../search/search_page.dart';
import '../shared/bill_line.dart';
import '../shared/category_sums.dart';
import '../shared/period_bar.dart';
import '../transactions/bill_detail_page.dart';
import 'report_chart_page.dart';
import 'report_widgets.dart';

export 'report_daily_chart.dart' show ReportDailyChart;

const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String _monthDay(DateTime d) => '${d.month}月${d.day}日';

/// 一个月和它的报表。
typedef _Month = ({String start, String end, ReportResult report});

/// 「统计」：去向、日历、预算。三页同一套结构，顶部那张图就是控制器，
/// 选中哪一段、哪一天，下面就讲哪一段、哪一天。
class StatisticsPage extends StatefulWidget {
  const StatisticsPage({
    required this.app,
    required this.space,
    required this.bookId,
    this.initialDate,
    this.initialTab = 0,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final String bookId;
  final String? initialDate;
  final int initialTab;
  @override
  State<StatisticsPage> createState() => _StatisticsPageState();
}

class _StatisticsPageState extends State<StatisticsPage> {
  late final _ledgerStream = widget.app.ledger.watch(
    widget.space,
    query: const LedgerQuery(includeArchived: true),
  );
  StreamSubscription<LedgerReading>? _subscription;
  LedgerReading? _reading;
  bool _failed = false;

  late int _tab = widget.initialTab;
  String _mode = 'month';
  String? _anchor, _customStart, _customEnd;
  String _today = isoBusinessDate(DateTime.now());
  int _monthStart = 1;

  /// 去向里选中的顶层分类，日历里选中的那天。
  String? _category, _day;

  // Worked out once for a reading and a period, not on every frame.
  Object? _key;
  late ReportQuery _query;
  ReportResult? _report, _previous;
  List<_Month> _months = const [];

  bool get _current =>
      mounted &&
      widget.app.space?.id == widget.space.id &&
      !widget.app.switchingSpace;
  AppPreferences get _prefs => widget.app.preferences.value;

  /// 预算只按月。
  String get _span => _tab == 2 ? 'month' : _mode;

  @override
  void initState() {
    super.initState();
    _subscription = LedgerReportingService(widget.app.repository)
        .watchReading(widget.space)
        .listen(
          (reading) => setState(() {
            _reading = reading;
            _failed = false;
          }),
          onError: (Object _) => setState(() => _failed = true),
        );
    _loadCalendarPreference();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  Future<void> _loadCalendarPreference() async {
    try {
      if (!widget.app.preferences.ready) {
        await widget.app.preferences.initialize();
      }
      final legacy = await widget.app.repository.readSetting(
        'calendar.week-start.${widget.space.id}',
      );
      final saved = await widget.app.repository.readSetting(
        PreferencesController.settingKey,
      );
      if (_current && saved == null && legacy != null) {
        try {
          await widget.app.preferences.update(
            widget.app.preferences.value.copyWith(
              weekStartsMonday: legacy != 'sunday',
            ),
          );
        } catch (_) {
          // A concurrent preferences writer is authoritative; no stale migration.
        }
      }
    } catch (_) {
      if (mounted && _current) {
        showFtToast(context, '暂时读不到“每周从哪天开始”，先按现在的显示。');
      }
    }
  }

  // ---------------------------------------------------------------- 取数

  void _work(LedgerEntity book) {
    _today = instantBusinessDate(
      DateTime.now().toUtc().toIso8601String(),
      book.payload['timezone'] as String,
    );
    final anchor = _anchor ??= widget.initialDate ?? _today;
    final currency = book.payload['currency'] as String;
    _monthStart = book.payload['month_start_day'] as int? ?? 1;
    final key = (
      _reading,
      book.id,
      currency,
      _monthStart,
      anchor,
      _span,
      _customStart,
      _customEnd,
      _today,
    );
    if (key == _key) return;
    _key = key;
    ReportQuery make((String, String) bounds) => ReportQuery(
      bookId: book.id,
      reportCurrency: currency,
      reportScale: currencyScales[currency]!,
      startDate: bounds.$1,
      endDateExclusive: bounds.$2,
    );
    final year = businessDate(anchor).year;
    (String, String) yearOf(int year) => (
      isoBusinessDate(DateTime.utc(year)),
      isoBusinessDate(DateTime.utc(year + 1)),
    );
    (String, String) before(String start) => periodBounds(
      isoBusinessDate(businessDate(start).subtract(const Duration(days: 1))),
      _monthStart,
    );
    final bounds = switch (_span) {
      'year' => yearOf(year),
      'custom' => (_customStart!, _customEnd!),
      _ => periodBounds(anchor, _monthStart),
    };
    _query = make(bounds);
    final reading = _reading;
    if (reading == null) {
      _report = _previous = null;
      _months = const [];
      return;
    }
    // The months that can be compared: this year's, or the last six.
    final months = <(String, String)>[];
    if (_span == 'year') {
      var at = periodBounds(bounds.$1, _monthStart);
      for (var i = 0; i < 13 && at.$1.compareTo(bounds.$2) < 0; i++) {
        if (at.$1.compareTo(_today) <= 0) months.add(at);
        at = periodBounds(at.$2, _monthStart);
      }
    } else if (_span == 'month') {
      List<(String, String)> upTo((String, String) last) {
        final result = [last];
        while (result.length < 6 && result.last.$1.compareTo('1900') > 0) {
          result.add(before(result.last.$1));
        }
        return result;
      }

      // Up to now, or up to the one on show when it is older than that.
      final recent = upTo(periodBounds(_today, _monthStart));
      months.addAll(recent.contains(bounds) ? recent : upTo(bounds));
    }
    final compare = _span == 'month' && bounds.$1.compareTo('1900') > 0;
    final reports = reading.reports([
      (query: _query, category: null),
      if (compare) (query: make(before(bounds.$1)), category: null),
      for (final month in months) (query: make(month), category: null),
    ]);
    _report = reports.first;
    _previous = compare ? reports[1] : null;
    final rest = reports.skip(compare ? 2 : 1).toList();
    final all = <_Month>[
      for (final (i, month) in months.indexed)
        (start: month.$1, end: month.$2, report: rest[i]),
    ]..sort((a, b) => b.start.compareTo(a.start));
    // Months from before the first bill say nothing.
    while (all.length > 1 &&
        all.last.start != bounds.$1 &&
        all.last.report.available &&
        all.last.report.totals!.expense.minor == BigInt.zero &&
        all.last.report.totals!.income.minor == BigInt.zero) {
      all.removeLast();
    }
    _months = all;
  }

  // ---------------------------------------------------------------- 换时间

  void _go(VoidCallback change) => setState(() {
    change();
    _day = null;
  });

  Future<void> _selectMode(String mode) async {
    if (mode != 'custom') return _go(() => _mode = mode);
    final result = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
      initialDateRange: DateTimeRange(start: _start, end: _lastDay),
    );
    if (result == null || !_current) return;
    _go(() {
      _mode = mode;
      _customStart = isoBusinessDate(result.start);
      _customEnd = isoBusinessDate(result.end.add(const Duration(days: 1)));
    });
  }

  Future<void> _pickPeriod() async {
    if (_span == 'custom') return _selectMode('custom');
    final year = _span == 'year';
    final picked = await showDatePicker(
      context: context,
      initialDate: businessDate(_anchor!),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
      initialDatePickerMode: year ? DatePickerMode.year : DatePickerMode.day,
      helpText: year ? '选择年份' : '选择月份中的任意一天',
    );
    if (picked == null || !_current) return;
    _go(() => _anchor = isoBusinessDate(picked));
  }

  void _shift(bool forward) => _go(() {
    final q = _query;
    if (_span == 'month') {
      _anchor = forward
          ? q.endDateExclusive
          : isoBusinessDate(_start.subtract(const Duration(days: 1)));
    } else if (_span == 'year') {
      final year = businessDate(_anchor!).year + (forward ? 1 : -1);
      _anchor = isoBusinessDate(DateTime.utc(year));
    } else {
      final length = businessDate(q.endDateExclusive).difference(_start);
      final delta = length * (forward ? 1 : -1);
      _customStart = isoBusinessDate(_start.add(delta));
      _customEnd = isoBusinessDate(businessDate(q.endDateExclusive).add(delta));
    }
  });

  void _openMonth(String start) => _go(() {
    _anchor = start;
    _mode = 'month';
  });

  // ---------------------------------------------------------------- 去别处

  Future<void> _openBills({String? day, String? category}) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SearchPage(
          app: widget.app,
          space: widget.space,
          initialBookId: widget.bookId,
          initialFilter: BillFilter(
            bookIds: {widget.bookId},
            fromDate: day ?? _query.startDate,
            endDateExclusive: day == null
                ? _query.endDateExclusive
                : isoBusinessDate(
                    businessDate(day).add(const Duration(days: 1)),
                  ),
            categoryIds: category == null ? null : {category},
            includeDescendants: true,
          ),
        ),
      ),
    );
  }

  Future<void> _addDay(String day) => openEntry(
    context,
    app: widget.app,
    space: widget.space,
    bookId: widget.bookId,
    initialBusinessDate: day,
  );

  Future<void> _openBill(LedgerEntity bill) => Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => BillDetailPage(
        app: widget.app,
        space: widget.space,
        entityId: bill.id,
      ),
    ),
  );

  // ---------------------------------------------------------------- 文案

  DateTime get _start => businessDate(_query.startDate);
  DateTime get _lastDay =>
      businessDate(_query.endDateExclusive).subtract(const Duration(days: 1));
  PulseWords get _words =>
      PulseWords(_prefs, _query.reportCurrency, _query.reportScale);
  String _money(BigInt minor) => _words.money(minor);
  double _yuan(BigInt minor) => _prefs.hideAmounts ? 0 : _words.yuan(minor);

  /// 顶栏的期间名，例如“12月  2026”“10月31日 – 11月29日  2026”“2026年”。
  (String, String?) get _periodLabel {
    final a = _start, b = _lastDay;
    if (_span == 'year') return ('${a.year}年', null);
    if (_span == 'month' && _monthStart == 1) {
      return (
        '${a.month}月',
        _today.startsWith('${a.year}'.padLeft(4, '0')) ? null : '${a.year}',
      );
    }
    if (a.year == b.year) {
      return ('${_monthDay(a)} – ${_monthDay(b)}', '${a.year}');
    }
    return ('${a.year}年${_monthDay(a)} – ${b.year}年${_monthDay(b)}', null);
  }

  /// 句子里怎么称呼这段时间。
  String get _spanName => switch (_span) {
    'year' => '${_start.year}年',
    'month' when _monthStart == 1 => '${_start.month}月',
    'month' => '这个月',
    _ => '这段时间',
  };

  String _monthName(String start) {
    final d = businessDate(start);
    return _monthStart == 1 ? '${d.month}月' : '${d.month}/${d.day}起';
  }

  String _share(BigInt value, BigInt total) {
    if (total <= BigInt.zero) return '0%';
    final whole = reportWholePercent(value, total);
    return whole == '0' && value > BigInt.zero ? '不到 1%' : '$whole%';
  }

  String _dayName(String day) {
    if (day == _today) return '今天';
    final d = businessDate(day);
    return _monthDay(d);
  }

  List<LedgerEntity> _billsOf(LedgerView view) => [
    for (final bill in view.bills)
      if (bill.scopeId == widget.bookId &&
          bill.brief.day!.compareTo(_query.startDate) >= 0 &&
          bill.brief.day!.compareTo(_query.endDateExclusive) < 0)
        bill,
  ];

  Widget _line(LedgerView view, LedgerEntity bill) => BillLine(
    key: ValueKey('stats-bill-${bill.id}'),
    view: view,
    bill: bill,
    preferences: _prefs,
    currency: _query.reportCurrency,
    onTap: () => _openBill(bill),
  );

  static int _bigger(LedgerEntity a, LedgerEntity b) {
    BigInt of(LedgerEntity bill) => Money.fromJson(bill.payload['money']).minor;
    return of(b).compareTo(of(a));
  }

  // ---------------------------------------------------------------- 去向

  Widget _where(LedgerView view, ReportResult report) {
    final hidden = _prefs.hideAmounts;
    final sums = view.rootExpenses(report);
    final totals = report.totals!;
    final total = totals.expense.minor;
    final mine = sums.where((e) => e.$1 == _category).firstOrNull;
    final chosen = mine?.$1;
    final bills = _billsOf(view);
    final old = _previous?.available == true
        ? {for (final (id, sum) in view.rootExpenses(_previous)) id: sum}
        : null;
    final hadPrevious =
        old != null &&
        (old.isNotEmpty ||
            _previous!.totals!.expense.minor != BigInt.zero ||
            _previous!.totals!.income.minor != BigInt.zero);
    final previousName = _monthStart == 1
        ? '${_start.subtract(const Duration(days: 1)).month}月'
        : '上个月';
    String than(String id, BigInt now) {
      if (hidden || !hadPrevious) return '';
      final was = old[id];
      if (was == null) return '$previousName没有';
      final gap = now - was;
      return gap == BigInt.zero
          ? '和$previousName一样'
          : '比$previousName${gap > BigInt.zero ? '多' : '少'} ${_money(gap.abs())}';
    }

    final String text;
    if (hidden) {
      text = '金额已隐藏';
    } else if (mine != null) {
      final compared = than(mine.$1, mine.$2);
      text =
          '占$_spanName的 ${_share(mine.$2, total)}${compared.isEmpty ? '' : '，$compared'}';
    } else if (sums.isEmpty) {
      text = bills.isEmpty ? '还没有账单' : '没有花钱';
    } else {
      final names = [for (final (id, _) in sums) view.categoryName(id)];
      text =
          '${names.first}占了 ${_share(sums.first.$2, total)}${names.length > 2 ? '，其次是${names[1]}和${names[2]}' : ''}';
    }

    // Shares and their order say as much as the amounts do.
    final listed = hidden
        ? ([...sums]..sort(
            (a, b) =>
                view.categoryName(a.$1).compareTo(view.categoryName(b.$1)),
          ))
        : sums;
    void choose(String? id) => setState(() => _category = id);
    final running =
        _today.compareTo(_query.startDate) >= 0 &&
        _today.compareTo(_query.endDateExclusive) < 0;
    final days = running
        ? businessDate(_today).difference(_start).inDays + 1
        : businessDate(_query.endDateExclusive).difference(_start).inDays;
    final average = roundHalfUp(total, BigInt.from(math.max(1, days)));

    final left = [
      FtBlock(
        '每一类',
        note: hidden || sums.isEmpty ? null : '平均每天 ${_money(average)}',
        children: [
          if (listed.isEmpty) const _None('这段时间没有支出'),
          for (final (id, sum) in listed) ...[
            FtLine(
              key: ValueKey('stats-rank-$id'),
              title: view.categoryName(id),
              note: hidden
                  ? ''
                  : than(id, sum).isEmpty
                  ? _share(sum, total)
                  : than(id, sum),
              amount: _money(sum),
              yuan: _yuan(sum),
              expanded: id == chosen,
              onTap: () => choose(id == chosen ? null : id),
            ),
            FtMore(
              open: id == chosen,
              child: id == chosen
                  ? _inside(view, report, bills, id)
                  : const SizedBox.shrink(),
            ),
          ],
          if (bills.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: FtTextAction(
                key: const Key('stats-count'),
                '看全部 ${bills.length} 笔',
                onPressed: () => _openBills(),
              ),
            ),
        ],
      ),
    ];
    final right = [
      if (_months.isNotEmpty) _everyMonth(view, chosen),
      _income(view, report),
    ];
    return _page(
      figure: FtTopFigure(
        valueKey: const Key('stats-expense'),
        lead: mine == null ? '花了' : view.categoryName(mine.$1),
        value: _money(mine?.$2 ?? total),
        text: text,
        turn: (_query.startDate, _query.endDateExclusive, chosen),
      ),
      picture: hidden
          ? null
          : FtBand(
              key: const Key('stats-band'),
              selected: chosen,
              onSelected: (id) => choose(id as String?),
              parts: [
                for (final (id, sum) in sums)
                  FtBandPart(
                    id,
                    view.categoryName(id),
                    _words.yuan(sum),
                    says:
                        '${view.categoryName(id)} ${_money(sum)}，${_share(sum, total)}',
                  ),
              ],
            ),
      children: [
        FtSplit(columns: [left, right]),
      ],
    );
  }

  /// 点开一类：下面分成哪些小类，最大的几笔是什么。
  Widget _inside(
    LedgerView view,
    ReportResult report,
    List<LedgerEntity> bills,
    String root,
  ) {
    final t = context.ft;
    final mine = [
      for (final bill in bills)
        if (bill.brief.billType == 'expense' &&
            view.rootCategory(bill.brief.category) == root)
          bill,
    ];
    final top = ([...mine]..sort(_bigger)).take(4);
    final subs = <(String, BigInt)>[
      for (final MapEntry(:key, :value)
          in (report.categoryExpenseMinor ?? const {}).entries)
        if (key != uncategorizedReportCategory &&
            view.rootCategory(key) == root &&
            parseMinor(value) > BigInt.zero)
          (key == root ? '其他' : view.categoryName(key), parseMinor(value)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    return Padding(
      padding: const EdgeInsets.only(bottom: FlowSpace.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (subs.length > 1 && !_prefs.hideAmounts)
            Padding(
              padding: const EdgeInsets.only(bottom: FlowSpace.x2),
              child: Wrap(
                spacing: FlowSpace.x3,
                runSpacing: 2,
                children: [
                  for (final (name, sum) in subs)
                    Text(
                      '$name ${_words.short(sum)}',
                      style: FlowText.caption.copyWith(
                        color: t.ink2,
                        fontFeatures: FlowText.tabular,
                      ),
                    ),
                ],
              ),
            ),
          if (!_prefs.hideAmounts)
            for (final bill in top)
              InkWell(
                onTap: () => _openBill(bill),
                borderRadius: BorderRadius.circular(FlowRadius.segment),
                child: SizedBox(
                  height: 30 * FtBillLine.scaleOf(context),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${_dayName(bill.brief.day!)}　${BillLine.present(view, bill, _prefs).title}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FlowText.bodySmall.copyWith(color: t.ink2),
                        ),
                      ),
                      Text(
                        _prefs.formatMoney(
                          Money.fromJson(bill.payload['money']),
                        ),
                        style: FlowText.amount.copyWith(
                          fontSize: FlowText.body.fontSize,
                          color: t.ink,
                          fontWeight: FlowHeft.amount(
                            BillLine.yuanOf(bill, _prefs),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          if (root != uncategorizedReportCategory && mine.isNotEmpty)
            Align(
              alignment: Alignment.centerRight,
              child: FtTextAction(
                '看这 ${mine.length} 笔',
                onPressed: () => _openBills(category: root),
              ),
            ),
        ],
      ),
    );
  }

  /// 每个月一条同样的带子，长短可以直接比。
  Widget _everyMonth(LedgerView view, String? chosen) {
    final hidden = _prefs.hideAmounts;
    BigInt limitOf(_Month month) =>
        month.report.available && month.report.budget != null
        ? parseMinor(month.report.budget!['limit_minor'])
        : BigInt.zero;
    final limit = _months
        .map(limitOf)
        .firstWhere((e) => e > BigInt.zero, orElse: () => BigInt.zero);
    var most = 1e-9;
    for (final month in _months) {
      if (!month.report.available) continue;
      most = math.max(
        most,
        math.max(
          _words.yuan(month.report.totals!.expense.minor),
          _words.yuan(limitOf(month)),
        ),
      );
    }
    final scale = most * 1.02;
    final t = context.ft;
    return FtBlock(
      chosen == null ? '每个月' : '${view.categoryName(chosen)}，每个月',
      note: hidden || limit == BigInt.zero
          ? null
          : '竖线是预算 ${_words.short(limit)}',
      action: FtTextAction('按天看', onPressed: _openChart),
      children: [
        for (final month in _months)
          () {
            final sums = view.rootExpenses(month.report);
            final whole = month.report.available
                ? month.report.totals!.expense.minor
                : null;
            final shown = chosen == null
                ? whole
                : sums.where((e) => e.$1 == chosen).firstOrNull?.$2 ??
                      BigInt.zero;
            final here = _span == 'month' && month.start == _query.startDate;
            final cap = limitOf(month);
            return Semantics(
              button: true,
              selected: here,
              child: InkWell(
                key: ValueKey('stats-month-${month.start}'),
                borderRadius: BorderRadius.circular(FlowRadius.segment),
                onTap: () => _openMonth(month.start),
                child: SizedBox(
                  height: 44 * FtBillLine.scaleOf(context),
                  child: Row(
                    children: [
                      SizedBox(
                        width:
                            (_monthStart == 1 ? 46 : 66) *
                            FtBillLine.scaleOf(context),
                        child: Text(
                          _monthName(month.start),
                          maxLines: 1,
                          style: FlowText.body.copyWith(
                            color: t.ink,
                            fontWeight: here
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      Expanded(
                        child: hidden || whole == null
                            ? const SizedBox.shrink()
                            : FtMiniBand(
                                mark: cap > BigInt.zero
                                    ? _words.yuan(cap) / scale
                                    : null,
                                parts: [
                                  for (final (id, sum) in sums)
                                    (
                                      part: _words.yuan(sum) / scale,
                                      tone: FtBandTone.plain,
                                      faded: chosen != null && id != chosen,
                                    ),
                                ],
                              ),
                      ),
                      const SizedBox(width: FlowSpace.x2),
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 78),
                        child: Text(
                          shown == null ? '待核对' : _money(shown),
                          textAlign: TextAlign.right,
                          style: FlowText.amount.copyWith(
                            color: t.ink,
                            fontWeight: FlowHeft.amount(
                              shown == null ? 0 : _yuan(shown),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }(),
      ],
    );
  }

  Widget _income(LedgerView view, ReportResult report) {
    final t = context.ft;
    final hidden = _prefs.hideAmounts;
    final totals = report.totals!;
    final income = totals.income.minor, spent = totals.expense.minor;
    final left = totals.net.minor;
    final whole = income > spent ? income : spent;
    final kinds = <(String, BigInt)>[
      for (final MapEntry(:key, :value)
          in (report.categoryIncomeMinor ?? const {}).entries)
        if (parseMinor(value) > BigInt.zero)
          (view.categoryName(key), parseMinor(value)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    Widget back(String key, String name, Money? value) =>
        value == null || value.minor == BigInt.zero
        ? const SizedBox.shrink()
        : FtLine(
            key: Key(key),
            title: name,
            note: '已从花销里减掉',
            amount: _money(value.minor),
          );
    return FtBlock(
      '收入',
      note: _money(income),
      children: [
        if (income == BigInt.zero)
          const _None('这段时间没有收入')
        else ...[
          if (!hidden)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: FlowSpace.x3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FtMiniBand(
                    parts: [
                      (
                        part: reportRatio(spent, whole),
                        tone: FtBandTone.plain,
                        faded: false,
                      ),
                      (
                        part: 1 - reportRatio(spent, whole),
                        tone: FtBandTone.kept,
                        faded: false,
                      ),
                    ],
                  ),
                  const SizedBox(height: FlowSpace.x2),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '花掉 ${_share(spent, income)}',
                          style: FlowText.bodySmall.copyWith(color: t.ink2),
                        ),
                      ),
                      Text(
                        '${left.isNegative ? '多花了' : '留下'} ${_money(left.abs())}',
                        key: const Key('stats-net'),
                        style: FlowText.bodySmall.copyWith(
                          color: left.isNegative ? t.danger : t.income,
                          fontWeight: FontWeight.w600,
                          fontFeatures: FlowText.tabular,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          if (kinds.length > 1)
            for (final (name, sum) in kinds)
              FtLine(title: name, amount: _money(sum), yuan: _yuan(sum)),
        ],
        back('stats-refund', '退款', totals.refund),
        back('stats-reimbursement', '报销', totals.reimbursement),
        if (!report.allocationBreakdownAvailable)
          const _None('有些退款或报销的原账单你看不到，这里按能确认的部分计算。'),
      ],
    );
  }

  void _openChart() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) =>
          ReportChartPage(app: widget.app, space: widget.space, query: _query),
    ),
  );

  // ---------------------------------------------------------------- 日历

  Widget _calendar(LedgerView view, ReportResult report) {
    final length = businessDate(_query.endDateExclusive).difference(_start);
    return length.inDays > 45 ? _yearly(view, report) : _monthly(view, report);
  }

  Widget _yearly(LedgerView view, ReportResult report) {
    final sums = <String, BigInt>{};
    for (final MapEntry(:key, :value) in (report.calendar ?? {}).entries) {
      final month = '${key.substring(0, 7)}-01';
      sums[month] = (sums[month] ?? BigInt.zero) + value.expense.minor;
    }
    final months = <String>[];
    for (
      var at = DateTime.utc(_start.year, _start.month);
      isoBusinessDate(at).compareTo(_query.endDateExclusive) < 0;
      at = DateTime.utc(at.year, at.month + 1)
    ) {
      months.add(isoBusinessDate(at));
    }
    final ranked = sums.entries.where((e) => e.value > BigInt.zero).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final best = ranked.firstOrNull;
    final hidden = _prefs.hideAmounts;
    String name(String start) => '${businessDate(start).month}月';
    return _page(
      figure: FtTopFigure(
        valueKey: const Key('stats-expense'),
        lead: best == null || hidden ? '花了' : name(best.key),
        value: _money(hidden ? BigInt.zero : best?.value ?? BigInt.zero),
        text: hidden
            ? '金额已隐藏'
            : best == null
            ? '还没有账单'
            : '$_spanName花得最多的一个月',
        turn: _query.startDate,
      ),
      picture: HeftMonths(
        selected: null,
        onSelected: _openMonth,
        months: [
          for (final start in months)
            (
              start: start,
              name: '${businessDate(start).month}',
              amount: hidden ? '' : _words.short(sums[start] ?? BigInt.zero),
              yuan: _yuan(sums[start] ?? BigInt.zero),
            ),
        ],
      ),
      children: [
        FtBlock(
          '每个月',
          children: [
            if (ranked.isEmpty) const _None('这段时间没有支出'),
            for (final start in months.reversed)
              if ((sums[start] ?? BigInt.zero) > BigInt.zero)
                FtLine(
                  title: name(start),
                  amount: _money(sums[start]!),
                  yuan: _yuan(sums[start]!),
                  onTap: () => _openMonth(start),
                ),
          ],
        ),
      ],
    );
  }

  Widget _monthly(LedgerView view, ReportResult report) {
    final hidden = _prefs.hideAmounts;
    final calendar = report.calendar ?? const {};
    final days = <String>[
      for (
        var at = _start;
        isoBusinessDate(at).compareTo(_query.endDateExclusive) < 0;
        at = DateTime.utc(at.year, at.month, at.day + 1)
      )
        isoBusinessDate(at),
    ];
    BigInt spent(String day) => calendar[day]?.expense.minor ?? BigInt.zero;
    BigInt earned(String day) => calendar[day]?.income.minor ?? BigInt.zero;
    final ranked = days.where((day) => spent(day) > BigInt.zero).toList()
      ..sort((a, b) => spent(b).compareTo(spent(a)));
    final day = _day != null && days.contains(_day)
        ? _day!
        : days.contains(_today)
        ? _today
        : hidden
        ? days.first
        : ranked.firstOrNull ?? days.first;
    final bills = _billsOf(view);
    final mine = bills.where((bill) => bill.brief.day == day).toList()
      ..sort(latestFirst);
    final date = businessDate(day);
    final plus = earned(day);
    String biggest(String day) {
      final top = [
        for (final bill in bills)
          if (bill.brief.day == day && bill.brief.billType == 'expense') bill,
      ]..sort(_bigger);
      return top.isEmpty ? '' : BillLine.present(view, top.first, _prefs).title;
    }

    return _page(
      figure: FtTopFigure(
        valueKey: const Key('stats-expense'),
        lead: day == _today ? '今天' : _monthDay(date),
        value: _money(spent(day)),
        text: [
          _weekdays[date.weekday - 1],
          mine.isEmpty ? '没有记录' : '${mine.length} 笔',
          if (plus > BigInt.zero && !hidden) '收入 ${_money(plus)}',
        ].join('，'),
        turn: day,
      ),
      picture: HeftCalendar(
        days: days,
        today: _today,
        weekStartsMonday: _prefs.weekStartsMonday,
        selected: day,
        onSelected: (day) => setState(() => _day = day),
        mark: (day) => (
          yuan: _yuan(spent(day)),
          income: earned(day) > BigInt.zero,
          amount: hidden || spent(day) == BigInt.zero
              ? ''
              : _words.short(spent(day)),
          says: hidden
              ? '金额已隐藏'
              : spent(day) > BigInt.zero
              ? '花了 ${_money(spent(day))}'
              : '没有花钱',
        ),
      ),
      children: [
        FtSplit(
          columns: [
            [
              FtBlock(
                _monthDay(date),
                key: const Key('calendar-day-header'),
                action: FtTextAction(
                  '补记一笔',
                  key: const Key('calendar-add-entry'),
                  onPressed: view.canCreate('bill', widget.bookId)
                      ? () => _addDay(day)
                      : null,
                ),
                children: [
                  if (mine.isEmpty) const _None('这天没有记录'),
                  for (final bill in mine) _line(view, bill),
                ],
              ),
            ],
            [
              if (!hidden && ranked.isNotEmpty)
                FtBlock(
                  '花得多的几天',
                  children: [
                    for (final day in ranked.take(5))
                      FtLine(
                        title: _monthStart == 1 && _span == 'month'
                            ? '${businessDate(day).day}日'
                            : _monthDay(businessDate(day)),
                        note: biggest(day),
                        amount: _money(spent(day)),
                        yuan: _yuan(spent(day)),
                        onTap: () => setState(() => _day = day),
                      ),
                  ],
                ),
            ],
          ],
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- 外壳

  Widget _bar() {
    if (_key == null) {
      return PeriodBar(title: '统计', arrows: false, onPick: null);
    }
    final (title, year) = _periodLabel;
    return PeriodBar(
      title: title,
      note: year,
      titleKey: const Key('stats-period'),
      back: '上一期',
      next: '下一期',
      onPick: _pickPeriod,
      onBack: _start.year > 1900 ? () => _shift(false) : null,
      onNext: businessDate(_query.endDateExclusive).year < 2101
          ? () => _shift(true)
          : null,
    );
  }

  /// 三页共用的外框；[figure] 为 null 时只有标题和选项。
  Widget _page({
    Widget? figure,
    Widget? picture,
    required List<Widget> children,
  }) {
    final ready = _key != null;
    return FtTopPage(
      listKey: const Key('stats-list'),
      bar: _bar(),
      figure: figure,
      picture: picture,
      id: (_tab, _span, ready ? _query.startDate : '', _day),
      options: !ready
          ? null
          : FtOptions<int>(
              key: const Key('stats-tabs'),
              options: const [
                FtOption(0, '去向'),
                FtOption(1, '日历'),
                FtOption(2, '预算'),
              ],
              selected: _tab,
              onSelected: (tab) => setState(() => _tab = tab),
            ),
      more: !ready || _tab == 2
          ? null
          : FtOptions<String>(
              key: const Key('stats-mode'),
              options: const [
                FtOption('month', '月'),
                FtOption('year', '年'),
                FtOption('custom', '自选'),
              ],
              selected: _mode,
              onSelected: _selectMode,
            ),
      children: children,
    );
  }

  Widget _unavailable(ReportResult report) {
    final rates = report.issues.contains('fx.report_unavailable');
    return _page(
      figure: const FtTopFigure(lead: '花了', value: '待核对', text: '原始账单都在'),
      children: [
        FtEmpty(
          title: rates ? '有几笔外币账单缺少汇率' : '有些账单还没核对完',
          message: rates ? '给这些账单补上汇率后就能统计。' : '同步完成、处理好冲突或退款关联后会自动更新。',
          action: '查看同步与备份',
          onAction: () => Navigator.pushNamed(context, '/sync'),
        ),
      ],
    );
  }

  Widget _content(LedgerView view, LedgerEntity book) {
    final report = _report;
    if (_failed) {
      return _page(
        children: const [FtEmpty(title: '统计暂时读不出来', message: '请返回后再试一次。')],
      );
    }
    if (report == null) return _page(children: const []);
    if (_tab == 2) {
      return BudgetView(
        app: widget.app,
        space: widget.space,
        book: book,
        view: view,
        query: _query,
        report: report,
        today: _today,
        page: _page,
      );
    }
    if (!report.available) return _unavailable(report);
    return _tab == 1 ? _calendar(view, report) : _where(view, report);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) {
      if (!_current) {
        return const FtTopPage(
          title: '统计',
          children: [FtEmpty(title: '已切换到其他账号', message: '请回到当前账本查看统计。')],
        );
      }
      return StreamBuilder<LedgerView>(
        stream: _ledgerStream,
        builder: (context, snapshot) {
          final view = snapshot.data;
          final book = view?.find('book', widget.bookId);
          if (snapshot.hasError) {
            return const FtTopPage(
              title: '统计',
              children: [FtEmpty(title: '账本暂时读不出来', message: '请稍后再打开这一页。')],
            );
          }
          if (view == null) return const FtTopPage(title: '统计');
          if (book == null) {
            return const FtTopPage(
              title: '统计',
              children: [FtEmpty(title: '看不到这个账本', message: '你可能已经不是这个账本的成员。')],
            );
          }
          _work(book);
          return _content(view, book);
        },
      );
    },
  );
}

/// 一段里没有内容时的一句话。
class _None extends StatelessWidget {
  const _None(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(
      text,
      style: FlowText.bodySmall.copyWith(color: context.ft.ink2),
    ),
  );
}
