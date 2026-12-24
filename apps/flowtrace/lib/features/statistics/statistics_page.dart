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
import '../entry/entry_page.dart';
import '../search/search_page.dart';
import '../shared/money_format.dart';
import '../transactions/bill_detail_page.dart';
import 'report_widgets.dart';
import 'report_daily_chart.dart';

export 'report_daily_chart.dart' show ReportDailyChart;

const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String _monthDay(DateTime d) => '${d.month}月${d.day}日';

/// 「统计」页：期间切换（月 / 年 / 自定义），内部再分统计、日历、预算三块。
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
  late final _reports = LedgerReportingService(widget.app.repository);
  Stream<ReportResult>? _stream, _previousStream;
  ReportQuery? _query;
  String? _signature;
  late int _tab = widget.initialTab;
  String _mode = 'month';
  String? _anchor, _customStart, _customEnd;
  String _today = isoBusinessDate(DateTime.now());
  int _monthStart = 1;
  bool _incomeCategories = false;
  bool get _current =>
      mounted &&
      widget.app.space?.id == widget.space.id &&
      !widget.app.switchingSpace;
  AppPreferences get _prefs => widget.app.preferences.value;

  @override
  void initState() {
    super.initState();
    _loadCalendarPreference();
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

  Future<void> _setCalendarPreference(bool monday) async {
    if (!_current) return;
    try {
      await widget.app.preferences.update(
        widget.app.preferences.value.copyWith(weekStartsMonday: monday),
      );
    } catch (_) {
      if (mounted && _current) {
        showFtToast(context, '“每周从哪天开始”没有保存，请再试一次。');
      }
    }
  }

  void _configure(LedgerEntity book) {
    _today = instantBusinessDate(
      DateTime.now().toUtc().toIso8601String(),
      book.payload['timezone'] as String,
    );
    _anchor ??= widget.initialDate ?? _today;
    final day = businessDate(_anchor!);
    final currency = book.payload['currency'] as String;
    final monthStart = book.payload['month_start_day'] as int? ?? 1;
    _monthStart = monthStart;
    final (start, end) = switch (_mode) {
      'year' => (
        '${day.year.toString().padLeft(4, '0')}-01-01',
        '${(day.year + 1).toString().padLeft(4, '0')}-01-01',
      ),
      'custom' => (_customStart!, _customEnd!),
      _ => periodBounds(_anchor!, monthStart),
    };
    final signature = '${book.id}:$currency:$start:$end';
    if (_signature == signature) return;
    _signature = signature;
    _query = ReportQuery(
      bookId: book.id,
      reportCurrency: currency,
      reportScale: currencyScales[currency]!,
      startDate: start,
      endDateExclusive: end,
    );
    _stream = _reports.watch(widget.space, _query!);
    final (previousStart, previousEnd) = _mode == 'month'
        ? periodBounds(
            isoBusinessDate(
              businessDate(start).subtract(const Duration(days: 1)),
            ),
            monthStart,
          )
        : _mode == 'year'
        ? ('${(day.year - 1).toString().padLeft(4, '0')}-01-01', start)
        : (
            isoBusinessDate(
              businessDate(
                start,
              ).subtract(businessDate(end).difference(businessDate(start))),
            ),
            start,
          );
    _previousStream = _reports.watch(
      widget.space,
      ReportQuery(
        bookId: book.id,
        reportCurrency: currency,
        reportScale: currencyScales[currency]!,
        startDate: previousStart,
        endDateExclusive: previousEnd,
      ),
    );
  }

  Future<void> _selectMode(String mode) async {
    if (mode == 'custom') {
      final q = _query!;
      final result = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime(2100, 12, 31),
        initialDateRange: DateTimeRange(
          start: businessDate(q.startDate),
          end: businessDate(
            q.endDateExclusive,
          ).subtract(const Duration(days: 1)),
        ),
      );
      if (result == null || !_current) return;
      setState(() {
        _mode = mode;
        _customStart = isoBusinessDate(result.start);
        _customEnd = isoBusinessDate(result.end.add(const Duration(days: 1)));
        _signature = null;
      });
    } else {
      setState(() {
        _mode = mode;
        _signature = null;
      });
    }
  }

  Future<void> _pickPeriod() async {
    if (_mode == 'custom') return _selectMode('custom');
    final picked = await showDatePicker(
      context: context,
      initialDate: businessDate(_anchor!),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
      initialDatePickerMode: _mode == 'year'
          ? DatePickerMode.year
          : DatePickerMode.day,
      helpText: _mode == 'year' ? '选择年份' : '选择月份中的任意一天',
    );
    if (picked == null || !_current) return;
    setState(() {
      _anchor = isoBusinessDate(
        DateTime.utc(picked.year, picked.month, picked.day),
      );
      _signature = null;
    });
  }

  void _shift(bool forward) {
    final q = _query!;
    setState(() {
      if (_mode == 'month') {
        _anchor = forward
            ? q.endDateExclusive
            : isoBusinessDate(
                businessDate(q.startDate).subtract(const Duration(days: 1)),
              );
      } else if (_mode == 'year') {
        _anchor = '${businessDate(_anchor!).year + (forward ? 1 : -1)}-01-01';
      } else {
        final delta =
            businessDate(
              q.endDateExclusive,
            ).difference(businessDate(q.startDate)) *
            (forward ? 1 : -1);
        _customStart = isoBusinessDate(businessDate(q.startDate).add(delta));
        _customEnd = isoBusinessDate(
          businessDate(q.endDateExclusive).add(delta),
        );
      }
      _signature = null;
    });
  }

  Future<void> _openBills({String? day, String? category}) async {
    final q = _query!;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => SearchPage(
          app: widget.app,
          space: widget.space,
          initialBookId: widget.bookId,
          initialFilter: BillFilter(
            bookIds: {widget.bookId},
            fromDate: day ?? q.startDate,
            endDateExclusive: day == null
                ? q.endDateExclusive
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

  Future<void> _addDay(String day) => Navigator.push<void>(
    context,
    MaterialPageRoute<void>(
      builder: (_) => EntryPage(
        app: widget.app,
        space: widget.space,
        bookId: widget.bookId,
        initialBusinessDate: day,
      ),
    ),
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

  DateTime get _start => businessDate(_query!.startDate);
  DateTime get _lastDay =>
      businessDate(_query!.endDateExclusive).subtract(const Duration(days: 1));

  /// 顶栏的期间名，例如“12月  2026”“10月31日 – 11月29日  2026”“2026年”。
  (String, String?) get _periodLabel {
    final a = _start, b = _lastDay;
    if (_mode == 'year') return ('${a.year}年', null);
    if (_mode == 'month' && _monthStart == 1) {
      return ('${a.month}月', '${a.year}');
    }
    if (a.year == b.year) {
      return ('${_monthDay(a)} – ${_monthDay(b)}', '${a.year}');
    }
    return ('${a.year}年${_monthDay(a)} – ${b.year}年${_monthDay(b)}', null);
  }

  String get _heroLabel => switch (_mode) {
    'year' => '${_start.year}年支出',
    'month' when _monthStart == 1 => '${_start.month}月支出',
    'month' => '本期支出',
    _ => '这段时间支出',
  };

  String get _previousName {
    final before = _start.subtract(const Duration(days: 1));
    return switch (_mode) {
      'year' => '${_start.year - 1} 年',
      'month' when _monthStart == 1 => '${before.month} 月',
      'month' => '上期',
      _ => '前一段时间',
    };
  }

  String _plain(BigInt minor) => MoneyFormat.plain(
    _prefs,
    Money(_query!.reportCurrency, _query!.reportScale, minor),
  );

  String get _symbol => MoneyFormat.symbol(_query!.reportCurrency);

  // ---------------------------------------------------------------- 统计

  Widget _hero(LedgerView view, ReportResult report) {
    final t = context.ft;
    final totals = report.totals!;
    final q = _query!;
    final days = businessDate(
      q.endDateExclusive,
    ).difference(businessDate(q.startDate)).inDays;
    final average = roundHalfUp(totals.expense.minor, BigInt.from(days));
    final hidden = _prefs.hideAmounts;
    return FtHeroBlock(
      key: const Key('stats-summary'),
      children: [
        FtLabel(_heroLabel),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: FtHeroNumber(
            key: const Key('stats-expense'),
            prefix: hidden ? null : _symbol,
            value: _plain(totals.expense.minor),
          ),
        ),
        const SizedBox(height: FlowSpace.x2),
        StreamBuilder<ReportResult>(
          key: ValueKey('previous-$_signature'),
          stream: _previousStream,
          builder: (context, snapshot) {
            final previous = snapshot.data?.totals;
            final name = _previousName;
            final spaced = RegExp(r'^\d').hasMatch(name) ? ' $name' : name;
            String? text;
            if (snapshot.hasError) {
              text = '$_previousName的数据还在核对';
            } else if (previous == null) {
              text = null;
            } else if (previous.expense.minor == BigInt.zero) {
              text = '$_previousName还没有记录';
            } else if (!hidden) {
              final delta = totals.expense.minor - previous.expense.minor;
              text = delta == BigInt.zero
                  ? '和$spaced持平'
                  : '比$spaced${delta.isNegative ? '少' : '多'} $_symbol${_plain(delta.abs())}';
            }
            return Text(
              text ?? '',
              key: const Key('stats-compare'),
              style: FlowText.caption.copyWith(
                color: t.ink2,
                fontFeatures: FlowText.tabular,
              ),
            );
          },
        ),
        const SizedBox(height: FlowSpace.x4),
        FtKeyValues([
          FtKeyValue(
            '收入',
            _plain(totals.income.minor),
            tone: FtTone.income,
            key: const Key('stats-income'),
          ),
          FtKeyValue(
            '结余',
            _plain(totals.net.minor),
            key: const Key('stats-net'),
          ),
          FtKeyValue('日均支出', _plain(average), key: const Key('stats-average')),
        ]),
        if (!report.allocationBreakdownAvailable) ...[
          const SizedBox(height: FlowSpace.x3),
          Text(
            '有些退款或报销的原账单你看不到，结余按能确认的部分计算。',
            style: FlowText.captionSmall.copyWith(color: t.ink2),
          ),
        ],
      ],
    );
  }

  Widget _chart(ReportResult report) {
    final q = _query!;
    final points = reportChartPoints(report, q);
    final unit = points.firstOrNull?.unit ?? '日';
    final title = switch (unit) {
      '日' => '每日支出',
      '月' => '每月支出',
      _ => '每年支出',
    };
    final header = ReportHeader(
      title,
      caption: _prefs.hideAmounts ? null : '点柱子看金额',
      trailing: IconButton(
        tooltip: '全屏趋势',
        visualDensity: VisualDensity.compact,
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => _ReportChartPage(
              app: widget.app,
              space: widget.space,
              query: q,
            ),
          ),
        ),
        icon: Icon(
          Icons.open_in_full_rounded,
          size: 18,
          color: context.ft.ink2,
        ),
      ),
      padding: ftPagePadding(context, top: 20, bottom: 4).copyWith(right: 8),
    );
    if (_prefs.hideAmounts) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [header, const ReportNote('金额已隐藏，图表暂不显示。')],
      );
    }
    final stride = points.length <= 12
        ? 1
        : points.length <= 31
        ? 7
        : (points.length / 6).ceil();
    final bars = <FtBar>[
      for (var i = 0; i < points.length; i++)
        () {
          final point = points[i];
          final d = businessDate(point.start);
          return FtBar(
            value: point.expense.toDouble(),
            label: switch (point.unit) {
              '日' => '${_monthDay(d)} ${_weekdays[d.weekday - 1]}',
              '月' => '${d.year}年${d.month}月',
              _ => point.label,
            },
            valueText: '$_symbol${_plain(point.expense)}',
            axisLabel: i % stride != 0
                ? null
                : switch (point.unit) {
                    '日' => '${d.day}日',
                    '月' => '${d.month}月',
                    _ => '${d.year}',
                  },
            highlight:
                _today.compareTo(point.start) >= 0 &&
                _today.compareTo(point.end) < 0,
            future: point.start.compareTo(_today) > 0,
          );
        }(),
    ];
    final scale = BigInt.from(10).pow(q.reportScale).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Padding(
          padding: ftPagePadding(context, top: 8),
          child: FtBarChart(
            key: const Key('stats-chart'),
            bars: bars,
            height: 150,
            semanticLabel: title,
            tickFormat: (v) {
              final yuan = v / scale;
              return yuan >= 10000
                  ? '${(yuan / 10000).toStringAsFixed(yuan % 10000 == 0 ? 0 : 1)}万'
                  : yuan.round().toString();
            },
          ),
        ),
      ],
    );
  }

  Widget _ranking(LedgerView view, ReportResult report, int count) {
    final values = (_incomeCategories
        ? report.categoryIncomeMinor
        : report.categoryExpenseMinor)!;
    final rows =
        values.entries
            .map((e) => MapEntry(e.key, parseMinor(e.value)))
            .where((e) => e.value != BigInt.zero)
            .toList()
          ..sort((a, b) => b.value.compareTo(a.value));
    final sum = values.values.fold(BigInt.zero, (s, v) => s + parseMinor(v));
    const limit = 6;
    final shown = rows.take(limit).toList();
    final rest = rows.skip(limit).fold(BigInt.zero, (s, e) => s + e.value);
    final max = shown.isEmpty ? BigInt.zero : shown.first.value;
    String nameOf(String id) => id == uncategorizedReportCategory
        ? '未分类'
        : view.find('category', id)?.name ?? '已删除的分类';
    Widget body;
    if (_prefs.hideAmounts) {
      body = const ReportNote('金额已隐藏。');
    } else if (rows.isEmpty) {
      body = ReportNote(_incomeCategories ? '这段时间没有收入。' : '这段时间没有支出。');
    } else {
      body = Padding(
        padding: ftPagePadding(context),
        child: Column(
          children: [
            for (var i = 0; i < shown.length; i++)
              FtRankItem(
                key: ValueKey('stats-rank-${shown[i].key}'),
                glyph: FtGlyph.glyphFor(
                  nameOf(shown[i].key),
                  view.find('category', shown[i].key)?.payload['glyph']
                      as String?,
                ),
                name: nameOf(shown[i].key),
                amount: _plain(shown[i].value),
                share: reportPercent(shown[i].value, sum),
                ratio: reportRatio(shown[i].value, max),
                first: i == 0,
                onTap: shown[i].key == uncategorizedReportCategory
                    ? null
                    : () => _openBills(category: shown[i].key),
              ),
            if (rest != BigInt.zero)
              FtRankItem(
                glyph: '…',
                name: '其他 ${rows.length - limit} 类',
                amount: _plain(rest),
                share: reportPercent(rest, sum),
                ratio: reportRatio(rest, max),
                onTap: () => _openBills(),
              ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ReportHeader(
          '花在哪儿',
          caption: '共 $count 笔',
          trailing: FtSegmented<bool>(
            segments: const [(false, '支出'), (true, '收入')],
            selected: _incomeCategories,
            onChanged: (v) => setState(() => _incomeCategories = v),
          ),
        ),
        body,
        if (!_prefs.hideAmounts && rows.isNotEmpty)
          const ReportNote(
            '父分类不含子分类的金额。点分类看对应的账单。',
            padding: EdgeInsets.fromLTRB(0, 4, 0, 0),
          ),
      ],
    );
  }

  Widget _budgetBlock(ReportResult report) {
    final data = report.budget;
    final header = ReportHeader(
      '本期预算',
      trailing: FtTextAction(
        data == null ? '设置' : '调整',
        onPressed: () => setState(() => _tab = 2),
      ),
    );
    if (_prefs.hideAmounts || data == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          ReportNote(_prefs.hideAmounts ? '预算金额已隐藏。' : '这期还没有预算。'),
        ],
      );
    }
    final spent = parseMinor(data['spent_minor']);
    final limit = parseMinor(data['limit_minor']);
    final remaining = parseMinor(data['remaining_minor']);
    final over = remaining < BigInt.zero;
    final q = _query!;
    final days = _today.compareTo(q.startDate) < 0
        ? '还没开始'
        : _today.compareTo(q.endDateExclusive) >= 0
        ? '已结束'
        : '剩 ${businessDate(q.endDateExclusive).difference(businessDate(_today)).inDays} 天';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Padding(
          padding: ftPagePadding(context),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FtHeroNumber(
                key: const Key('stats-budget-percent'),
                small: true,
                value: reportWholePercent(spent, limit),
                suffix: '%',
                tone: over ? FtTone.danger : FtTone.neutral,
              ),
              const SizedBox(height: FlowSpace.x3),
              FtMeter(
                key: const Key('stats-budget-meter'),
                value: reportRatio(spent, limit),
                over: over,
                left: '已用 ${_plain(spent)} / ${_plain(limit)}',
                right: over ? '超出 ${_plain(-remaining)}' : days,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _details(ReportResult report, int count) {
    final totals = report.totals!;
    String part(Money? value) => value == null ? '看不到明细' : _plain(value.minor);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ReportHeader('明细'),
        FtGroup(
          children: [
            FtListItem(
              key: const Key('stats-count'),
              title: '查看这段时间的账单',
              value: '$count 笔',
              onTap: () => _openBills(),
            ),
            FtListItem(
              key: const Key('stats-refund'),
              title: '退款冲减',
              value: part(totals.refund),
            ),
            FtListItem(
              key: const Key('stats-reimbursement'),
              title: '报销冲减',
              value: part(totals.reimbursement),
            ),
          ],
        ),
      ],
    );
  }

  Widget _statsView(LedgerView view, ReportResult report) {
    final q = _query!;
    final count = view.bills
        .where(
          (b) =>
              b.scopeId == widget.bookId &&
              (b.payload['business_date'] as String).compareTo(q.startDate) >=
                  0 &&
              (b.payload['business_date'] as String).compareTo(
                    q.endDateExclusive,
                  ) <
                  0,
        )
        .length;
    final left = [_hero(view, report), _chart(report)];
    final right = [
      _ranking(view, report, count),
      if (_mode == 'month') _budgetBlock(report),
      _details(report, count),
    ];
    if (!FlowLayout.isWide(context)) {
      return Column(children: [...left, ...right]);
    }
    return Row(
      key: const Key('stats-wide'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: left,
          ),
        ),
        Expanded(
          flex: 2,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: right,
          ),
        ),
      ],
    );
  }

  Widget _unavailable(ReportResult report) => FtEmpty(
    title: report.issues.contains('fx.report_unavailable')
        ? '有几笔外币账单缺少汇率'
        : '有些账单还没核对完',
    message: report.issues.contains('fx.report_unavailable')
        ? '给这些账单补上汇率后就能统计。原始账单都在。'
        : '同步完成、处理好冲突或退款关联后会自动更新。原始账单都在。',
    action: '查看同步与备份',
    onAction: () => Navigator.pushNamed(context, '/sync'),
  );

  // ---------------------------------------------------------------- 外壳

  FtTopBar _topBar() {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final q = _query;
    final (title, year) = q == null ? ('统计', null) : _periodLabel;
    return FtTopBar(
      leading: q == null
          ? null
          : IconButton(
              tooltip: '上一期',
              onPressed: businessDate(q.startDate).year > 1900
                  ? () => _shift(false)
                  : null,
              icon: Icon(Icons.chevron_left_rounded, color: t.ink2),
            ),
      titleWidget: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: InkWell(
              borderRadius: BorderRadius.circular(FlowRadius.segment),
              onTap: q == null ? null : _pickPeriod,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Text.rich(
                  TextSpan(
                    text: title,
                    children: [
                      if (year != null)
                        TextSpan(
                          text: '  $year',
                          style: FlowText.label.copyWith(color: t.ink2),
                        ),
                    ],
                  ),
                  key: const Key('stats-period'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: (wide ? FlowText.titleWide : FlowText.title).copyWith(
                    color: t.ink,
                  ),
                ),
              ),
            ),
          ),
          if (q != null)
            IconButton(
              tooltip: '下一期',
              onPressed: businessDate(q.endDateExclusive).year < 2101
                  ? () => _shift(true)
                  : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
        ],
      ),
      actions: [
        FtSegmented<String>(
          key: const Key('stats-mode'),
          segments: const [('month', '月'), ('year', '年'), ('custom', '自定义')],
          selected: _mode,
          onChanged: q == null ? null : _selectMode,
        ),
      ],
    );
  }

  Widget _body(
    BuildContext context,
    LedgerView view,
    LedgerEntity book,
    ReportResult? report,
  ) {
    final q = _query!;
    final prefs = _prefs;
    final Widget content;
    if (report == null) {
      content = const SizedBox(height: FlowSpace.x12);
    } else if (_tab == 2) {
      content = prefs.hideAmounts
          ? const FtEmpty(title: '预算金额已隐藏', message: '关闭“隐藏金额”后可以查看和修改预算。')
          : _mode != 'month'
          ? const FtEmpty(title: '预算按月设置', message: '切换到“月”后查看和设置这个月的预算。')
          : BudgetView(
              app: widget.app,
              space: widget.space,
              book: book,
              view: view,
              query: q,
              report: report,
            );
    } else if (!report.available) {
      content = _unavailable(report);
    } else if (_tab == 1) {
      content = LedgerCalendar(
        query: q,
        report: report,
        canAdd: view.canCreate('bill', widget.bookId),
        weekStartsMonday: prefs.weekStartsMonday,
        preferences: prefs,
        onWeekStartChanged: _setCalendarPreference,
        onOpenDay: (day) => _openBills(day: day),
        onAddDay: _addDay,
        view: view,
        bookId: widget.bookId,
        today: _today,
        onOpenBill: _openBill,
      );
    } else {
      content = _statsView(view, report);
    }
    final around = MediaQuery.paddingOf(context);
    return ListView(
      key: const Key('stats-list'),
      padding: EdgeInsets.only(
        top: around.top,
        bottom: FlowSpace.x12 + around.bottom,
      ),
      children: [
        Padding(
          padding: ftPagePadding(context, top: 4, bottom: 4),
          child: Align(
            alignment: Alignment.centerLeft,
            child: FtSegmented<int>(
              key: const Key('stats-tabs'),
              segments: const [(0, '统计'), (1, '日历'), (2, '预算')],
              selected: _tab,
              onChanged: (v) => setState(() => _tab = v),
            ),
          ),
        ),
        FtReadable(maxWidth: 1200, child: content),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) {
      if (!_current) {
        return Scaffold(
          appBar: const FtTopBar(title: '统计'),
          body: const FtEmpty(title: '已切换到其他账号', message: '请回到当前账本查看统计。'),
        );
      }
      return StreamBuilder<LedgerView>(
        stream: _ledgerStream,
        builder: (context, snapshot) {
          final view = snapshot.data;
          final book = view?.find('book', widget.bookId);
          if (book != null) _configure(book);
          Widget body;
          if (snapshot.hasError) {
            body = const FtEmpty(title: '账本暂时读不出来', message: '请稍后再打开这一页。');
          } else if (view == null) {
            body = const SizedBox.shrink();
          } else if (book == null) {
            body = const FtEmpty(title: '看不到这个账本', message: '你可能已经不是这个账本的成员。');
          } else {
            body = StreamBuilder<ReportResult>(
              key: ValueKey(_signature),
              stream: _stream,
              builder: (context, reportSnapshot) => reportSnapshot.hasError
                  ? const FtEmpty(title: '统计暂时读不出来', message: '请返回后再试一次。')
                  : _body(context, view, book, reportSnapshot.data),
            );
          }
          if (FtBarLayout.floats(context)) {
            return Scaffold(
              body: FtBarLayout(bar: _topBar(), child: body),
            );
          }
          return Scaffold(appBar: _topBar(), body: body);
        },
      );
    },
  );
}

class _ReportChartPage extends StatefulWidget {
  const _ReportChartPage({
    required this.app,
    required this.space,
    required this.query,
  });
  final AppController app;
  final DataSpace space;
  final ReportQuery query;
  @override
  State<_ReportChartPage> createState() => _ReportChartPageState();
}

class _ReportChartPageState extends State<_ReportChartPage> {
  late final _stream = LedgerReportingService(
    widget.app.repository,
  ).watch(widget.space, widget.query);
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) {
      final Widget body;
      if (widget.app.space?.id != widget.space.id ||
          widget.app.switchingSpace) {
        body = const FtEmpty(title: '已切换到其他账号', message: '请返回后重新打开。');
      } else {
        body = StreamBuilder<ReportResult>(
          stream: _stream,
          builder: (context, snapshot) {
            final report = snapshot.data;
            if (snapshot.hasError) {
              return const FtEmpty(title: '趋势暂时读不出来', message: '请返回后再试一次。');
            }
            if (report == null) return const SizedBox.shrink();
            if (!report.available) {
              return const FtEmpty(
                title: '暂时算不出汇总',
                message: '同步完成或重新获得查看权限后再看。',
              );
            }
            return FtReadable(
              maxWidth: 1200,
              child: SingleChildScrollView(
                padding: ftPagePadding(context, top: 8, bottom: 32),
                child: ReportDailyChart(
                  report: report,
                  query: widget.query,
                  preferences: widget.app.preferences.value,
                ),
              ),
            );
          },
        );
      }
      return Scaffold(
        appBar: const FtTopBar(title: '收支趋势'),
        body: body,
      );
    },
  );
}
