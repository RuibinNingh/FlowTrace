import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_lens.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_query.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../data/preferences/app_preferences.dart';
import '../../data/preferences/preferences_controller.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/ledger/timezone_rules.dart';
import '../../ui/ui.dart';
import '../budgets/budget_books.dart';
import '../budgets/budget_view.dart';
import '../calendar/calendar_view.dart';
import '../entry/entry_route.dart';
import '../home/pulse_view.dart';
import '../search/search_page.dart';
import '../shared/bill_line.dart';
import '../shared/lens_bar.dart';
import '../shared/period_bar.dart';
import '../transactions/bill_detail_page.dart';
import 'beat_view.dart';
import 'change_view.dart';
import 'report_chart_page.dart';
import 'spending.dart';
import 'stats_scope.dart';
import 'where_view.dart';

export 'report_daily_chart.dart' show ReportDailyChart;

String _monthDay(DateTime d) => '${d.month}月${d.day}日';

/// 统计的五页。
enum StatsTab {
  where('去向'),
  beat('节奏'),
  change('变化'),
  calendar('日历'),
  budget('预算');

  const StatsTab(this.title);
  final String title;

  /// 这两页只按月。
  bool get monthly => this == change || this == budget;
}

/// 「统计」：钱去了哪儿、什么时候花的、比上个月多了还是少了、每天花多少、
/// 预算还剩多少。五页同一套结构，顶部那张图就是控制器：点中哪一类、哪一天，
/// 下面就讲哪一类、哪一天。
class StatisticsPage extends StatefulWidget {
  const StatisticsPage({
    required this.app,
    required this.space,
    this.bookId,
    this.initialDate,
    this.initialTab = StatsTab.where,
    this.initialBudget,
    this.writeTo,
    this.onManage,
    this.clock,
    super.key,
  });
  final AppController app;
  final DataSpace space;

  /// 只看这一本；为 null 时跟着大家共用的选择走。
  final String? bookId;
  final String? initialDate;
  final StatsTab initialTab;

  /// 看几本账时，预算那一页先打开这一本的。
  final String? initialBudget;

  /// 补记的一笔记到哪一本；不能记账时为 null。
  final String? writeTo;
  final VoidCallback? onManage;
  final DateTime Function()? clock;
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

  late StatsTab _tab = widget.initialTab;
  String _mode = 'month';
  String? _anchor, _customStart, _customEnd;
  String _today = isoBusinessDate(DateTime.now());
  LedgerLens? _lens;
  int get _monthStart => _lens?.monthStart ?? 1;

  /// 看几本账时，预算点进了哪一本。
  late String? _budget = widget.initialBudget;

  /// 日历里选中的那天；其余页点了什么在 [_picks] 里。
  String? _day;
  final _picks = StatsPicks();

  // Worked out once for a reading and a period, not on every frame.
  Object? _key;
  late ReportQuery _query;
  ReportResult? _report;

  // Filled when a page asks for them.
  LedgerView? _seen;
  List<Spend>? _spends;
  Set<String>? _fixed;
  StatsChange? _change;
  final _memo = <Object, Object>{};

  bool get _current =>
      mounted &&
      widget.app.space?.id == widget.space.id &&
      !widget.app.switchingSpace;
  AppPreferences get _prefs => widget.app.preferences.value;

  String get _span => _tab.monthly ? 'month' : _mode;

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

  LensReading? get _books => switch ((_reading, _lens)) {
    (final reading?, final lens?) => LensReading(reading, lens),
    _ => null,
  };

  void _work(LedgerView view, LedgerLens lens) {
    if (_lens case final old? when old.look != lens.look) {
      _looked(old, lens);
    } else if (_lens case final old? when !identical(old.view, lens.view)) {
      // A sync can change which book's category stands for the others.
      final category = _picks.category;
      if (category != null) {
        _picks.category = lens.carry(category, old) ?? category;
      }
    }
    _lens = lens;
    _today = instantBusinessDate(
      (widget.clock ?? DateTime.now)().toUtc().toIso8601String(),
      lens.timezone,
    );
    final anchor = _anchor ??= widget.initialDate ?? _today;
    final key = (
      _reading,
      lens.key,
      anchor,
      _span,
      _customStart,
      _customEnd,
      _today,
    );
    if (key == _key && identical(view, _seen)) return;
    _seen = view;
    _spends = _fixed = _change = null;
    _memo.clear();
    if (key == _key) return;
    _key = key;
    final year = businessDate(anchor).year;
    final (start, end) = switch (_span) {
      'year' => (
        isoBusinessDate(DateTime.utc(year)),
        isoBusinessDate(DateTime.utc(year + 1)),
      ),
      'custom' => (_customStart!, _customEnd!),
      _ => periodBounds(anchor, _monthStart),
    };
    _query = lens.query(start, end);
    _report = _books?.reports([(query: _query, category: null)]).single;
  }

  /// 换了看的账本：点着的那一类还在就留着，别的放下。
  void _looked(LedgerLens old, LedgerLens lens) {
    final category = _picks.category;
    if (category != null) _picks.category = lens.carry(category, old);
    _picks.moved();
    _day = null;
  }

  /// 同样几本账的另一段时间。
  ReportQuery _over((String, String) bounds) =>
      _lens!.query(bounds.$1, bounds.$2);

  List<Spend> _spent(LedgerView view) =>
      _spends ??= readSpending(_lens!, _books?.expenses(_query));

  (String, String) _before(String start) => periodBounds(
    isoBusinessDate(businessDate(start).subtract(const Duration(days: 1))),
    _monthStart,
  );

  /// 这个月和上个月。这个月没过完时，两边都只算到同一天，这样才公平。
  StatsChange _compare(LedgerView view) {
    final (start, end) = (_query.startDate, _query.endDateExclusive);
    int days(String from, String to) =>
        businessDate(to).difference(businessDate(from)).inDays;
    final passed = days(start, _today) + 1;
    final running = passed > 0 && passed < days(start, end);
    final name = _monthStart == 1
        ? '${_start.subtract(const Duration(days: 1)).month}月'
        : '上个月';
    final months = _latest();
    StatsChange made(List<Spend> was, {String? reason}) => StatsChange(
      now: [
        for (final spend in _spent(view))
          if (!running || spend.day.compareTo(_today) <= 0) spend,
      ],
      was: was,
      than: running ? '$name同期' : name,
      reason: reason,
      months: months,
    );
    if (passed <= 0) return made(const [], reason: '这个月还没开始');
    if (start.compareTo('1900-02') < 0 ||
        !view.bills.any(
          (bill) => _lens!.adds(bill) && bill.brief.day!.compareTo(start) < 0,
        )) {
      return made(const [], reason: '再往前没有账单，没法比');
    }
    final last = _before(start);
    final same = isoBusinessDate(
      businessDate(last.$1).add(Duration(days: passed)),
    );
    final was = _books?.expenses(
      _over((last.$1, running && same.compareTo(last.$2) < 0 ? same : last.$2)),
    );
    return was == null
        ? made(const [], reason: '$name还没核对完，暂时没法比')
        : made(readSpending(_lens!, was));
  }

  /// 最近六个月，新的在前；看的是更早的月份时，数到那个月为止。
  List<StatsMonth> _latest() {
    List<(String, String)> upTo((String, String) last) {
      final result = [last];
      while (result.length < 6 && result.last.$1.compareTo('1900-02') > 0) {
        result.add(_before(result.last.$1));
      }
      return result;
    }

    final here = (_query.startDate, _query.endDateExclusive);
    final recent = upTo(periodBounds(_today, _monthStart));
    final bounds = recent.contains(here) ? recent : upTo(here);
    final reports = _books!.reports([
      for (final month in bounds) (query: _over(month), category: null),
    ]);
    final all = <StatsMonth>[
      for (final (i, (start, end)) in bounds.indexed)
        (start: start, end: end, name: _monthName(start), report: reports[i]),
    ];
    // Months from before the first bill say nothing.
    while (all.length > 1 &&
        all.last.start != here.$1 &&
        all.last.report.available &&
        all.last.report.totals!.expense.minor == BigInt.zero &&
        all.last.report.totals!.income.minor == BigInt.zero) {
      all.removeLast();
    }
    return all;
  }

  // ---------------------------------------------------------------- 换时间

  void _go(VoidCallback change) => setState(() {
    change();
    _day = null;
    _picks.moved();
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

  void _openBills({String? category}) => _openSearch(
    SearchPage(
      app: widget.app,
      space: widget.space,
      initialFilter: BillFilter(
        bookIds: _lens!.one == null && _lens!.full ? null : _lens!.ids,
        fromDate: _query.startDate,
        endDateExclusive: _query.endDateExclusive,
        categoryIds: category == null ? null : _lens!.alike(category),
        includeDescendants: true,
      ),
    ),
  );

  /// 就看这几笔，不多不少。
  void _openThese(Set<String> bills, String name) => _openSearch(
    SearchPage(
      app: widget.app,
      space: widget.space,
      withinIds: bills,
      withinName: name,
    ),
  );

  void _openSearch(SearchPage page) => Navigator.push<void>(
    context,
    MaterialPageRoute<void>(builder: (_) => page),
  );

  String? get _writeTo => widget.bookId ?? widget.writeTo;

  Future<void> _addDay(String day) => openEntry(
    context,
    app: widget.app,
    space: widget.space,
    bookId: _writeTo!,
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
    // Beside it on a phone is the choice of month or year.
    final short = !FlowLayout.isWide(context);
    if (_span == 'year') return ('${a.year}年', null);
    if (_span == 'month' && _monthStart == 1) {
      return (
        '${a.month}月',
        _today.startsWith('${a.year}'.padLeft(4, '0')) ? null : '${a.year}',
      );
    }
    if (short) {
      String day(DateTime d) => a.year == b.year
          ? '${d.month}/${d.day}'
          : '${d.year % 100}/${d.month}/${d.day}';
      return ('${day(a)}–${day(b)}', null);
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

  List<LedgerEntity> _billsOf(LedgerView view) => [
    for (final bill in view.bills)
      if (_lens!.covers(bill) &&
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
    faint: _lens!.faint(bill),
    place: _lens!.place(bill),
    people: widget.app.people.of(view, widget.space),
    onTap: () => _openBill(bill),
  );

  static int _bigger(LedgerEntity a, LedgerEntity b) {
    BigInt of(LedgerEntity bill) => Money.fromJson(bill.payload['money']).minor;
    return of(b).compareTo(of(a));
  }

  StatsScope _scope(LedgerView view, ReportResult report) => StatsScope(
    view: view,
    lens: _lens!,
    people: widget.app.people.of(view, widget.space),
    prefs: _prefs,
    query: _query,
    report: report,
    spends: _spent(view),
    today: _today,
    monthStart: _monthStart,
    monthly: _span == 'month',
    spanName: _spanName,
    picks: _picks,
    memo: _memo,
    update: setState,
    frame: _page,
    line: (bill) => _line(view, bill),
    openPeriod: _openBills,
    openCategory: (category) => _openBills(category: category),
    openThese: _openThese,
    onlyBook: (book) => widget.app.lens.only(view, book),
    openChart: _openChart,
  );

  void _openChart() => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (_) => ReportChartPage(
        app: widget.app,
        space: widget.space,
        lens: _lens!,
        query: _query,
      ),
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
            if (ranked.isEmpty) const StatsNone('这段时间没有支出'),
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
          statsWeekdays[date.weekday - 1],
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
                  onPressed:
                      _writeTo != null && view.canCreate('bill', _writeTo!)
                      ? () => _addDay(day)
                      : null,
                ),
                children: [
                  if (mine.isEmpty) const StatsNone('这天没有记录'),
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

  /// 手机上账本名写在最左边；电脑上它在导航那一行。
  bool _named(LedgerView? view) =>
      widget.bookId == null &&
      view != null &&
      LensName.useful(view) &&
      !FlowLayout.isWide(context);

  Widget _bar() {
    if (_key == null) {
      return PeriodBar(title: '统计', arrows: false, onPick: null);
    }
    final (title, year) = _periodLabel;
    final named = _named(_seen);
    final period = PeriodBar(
      tight: named,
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
    return !named
        ? period
        : Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: LensName(
                    app: widget.app,
                    view: _seen!,
                    onManage: widget.onManage,
                  ),
                ),
              ),
              period,
            ],
          );
  }

  /// 合计旁边再放上看哪种钱；还没核对完的账本写在图下面。
  Widget? _figure(Widget? figure) {
    final lens = _lens;
    if (figure == null ||
        lens == null ||
        widget.bookId != null ||
        !LensChoices.useful(lens)) {
      return figure;
    }
    final choices = Transform.translate(
      offset: const Offset(11, 0),
      child: LensChoices(app: widget.app, lens: lens),
    );
    return FlowLayout.isWide(context)
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(child: figure),
              const SizedBox(width: FlowSpace.x5),
              choices,
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [choices, figure],
          );
  }

  Widget? _missing() {
    if (_key == null) return null;
    final missing = _books?.missing(_query) ?? const [];
    return missing.isEmpty
        ? null
        : FtAsks(
            children: [
              FtAsk(
                key: const Key('stats-missing'),
                text:
                    '${missing.map((book) => book.name).join('、')}'
                    '还没核对完，没算进来',
                onTap: () => Navigator.pushNamed(context, '/sync'),
              ),
            ],
          );
  }

  /// 五页共用的外框；[figure] 为 null 时只有标题和选项。
  Widget _page({
    Widget? figure,
    Widget? picture,
    required List<Widget> children,
  }) {
    final ready = _key != null;
    final wide = FlowLayout.isWide(context);
    final mode = !ready || _tab.monthly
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
          );
    return FtTopPage(
      listKey: const Key('stats-list'),
      bar: _bar(),
      figure: _figure(figure),
      picture: picture,
      id: (
        _tab,
        _span,
        ready ? _query.startDate : '',
        _tab == StatsTab.calendar ? _day : null,
        _tab == StatsTab.budget ? _budget : null,
        _lens?.look,
      ),
      // Five pages take the whole row of a phone.
      actions: [if (!wide) ?mode],
      options: !ready
          ? null
          : FtOptions<StatsTab>(
              key: const Key('stats-tabs'),
              options: [
                for (final tab in StatsTab.values) FtOption(tab, tab.title),
              ],
              selected: _tab,
              onSelected: (tab) => setState(() => _tab = tab),
            ),
      more: wide ? mode : null,
      children: [?_missing(), ...children],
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

  /// 看几本账时先列出每本的预算，点进去才是那一本的。
  Widget _budgets(LedgerView view, LedgerLens lens, ReportResult report) {
    final book =
        lens.one ?? (_budget == null ? null : view.find('book', _budget!));
    if (book == null || !lens.ids.contains(book.id)) {
      return BudgetBooks(
        app: widget.app,
        lens: lens,
        reading: _reading!,
        day: _query.startDate,
        today: _today,
        page: _page,
        onOpen: (book) => setState(() => _budget = book),
      );
    }
    final alone = lens.plain ? lens : LedgerLens.single(view, book);
    final query = lens.plain ? _query : alone.monthOf(book, _query.startDate);
    return BudgetView(
      key: ValueKey('budget-${book.id}'),
      app: widget.app,
      space: widget.space,
      book: book,
      view: view,
      query: query,
      report: lens.plain
          ? report
          : _reading!.reports([(query: query, category: null)]).single,
      today: _today,
      named: lens.one == null,
      page: lens.one != null
          ? _page
          : ({figure, picture, required children}) => _page(
              figure: figure,
              picture: picture,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: FtPad(
                    top: 8,
                    child: FtTextAction(
                      '‹ 每本账的预算',
                      key: const Key('budget-books'),
                      onPressed: () => setState(() => _budget = null),
                    ),
                  ),
                ),
                ...children,
              ],
            ),
    );
  }

  Widget _content(LedgerView view, LedgerLens lens) {
    final report = _report;
    if (_failed) {
      return _page(
        children: const [FtEmpty(title: '统计暂时读不出来', message: '请返回后再试一次。')],
      );
    }
    if (report == null) return _page(children: const []);
    if (_tab == StatsTab.budget) return _budgets(view, lens, report);
    if (!report.available) return _unavailable(report);
    return switch (_tab) {
      StatsTab.beat => buildBeat(
        context,
        _scope(view, report),
        _fixed ??= monthlyBills(lens, _query),
      ),
      StatsTab.change => buildChange(
        context,
        _scope(view, report),
        _change ??= _compare(view),
        _openMonth,
      ),
      StatsTab.calendar => _calendar(view, report),
      _ => buildWhere(context, _scope(view, report)),
    };
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.app, widget.app.lens]),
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
          final only = widget.bookId;
          final book = only == null ? null : view?.find('book', only);
          final lens = view == null
              ? null
              : only == null
              ? widget.app.lens.of(view)
              : book == null
              ? null
              : LedgerLens.single(view, book);
          if (snapshot.hasError) {
            return const FtTopPage(
              title: '统计',
              children: [FtEmpty(title: '账本暂时读不出来', message: '请稍后再打开这一页。')],
            );
          }
          if (view == null) return const FtTopPage(title: '统计');
          if (lens == null) {
            return const FtTopPage(
              title: '统计',
              children: [FtEmpty(title: '看不到这个账本', message: '你可能已经不是这个账本的成员。')],
            );
          }
          _work(view, lens);
          return _content(view, lens);
        },
      );
    },
  );
}
