import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/reporting/reporting.dart' show uncategorizedReportCategory;
import '../../ui/ui.dart';
import '../entry/entry_preview.dart';
import '../shared/money_format.dart';
import 'month_pulse.dart';
import 'pulse_builder.dart';
import 'pulse_view.dart';

const _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
const _openEnd = '9999-12-31';

String weekdayOf(String day) => _weekdays[businessDate(day).weekday - 1];

String monthDayOf(String day) {
  final d = businessDate(day);
  return '${d.month}月${d.day}日';
}

/// 「流水」页。上面是一个数字、一句话和一条线，下面是按天排的账单；
/// 线和账单互相带着走。宽屏把账单按上、中、下旬分成三栏。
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
    required this.onBillMenu,
    required this.syncBadge,
    this.preview,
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
  final void Function(LedgerEntity bill, Offset position) onBillMenu;
  final VoidCallback? onImport;
  final Widget syncBadge;

  /// 桌面上正在写的那一笔。
  final ValueListenable<EntryPreview?>? preview;

  /// 刚出现的账单（新记的、刚导入的），会闪一下。
  final Set<String> freshIds;

  @override
  State<HomeLedgerTab> createState() => _HomeLedgerTabState();
}

/// 一天的账单。
typedef _Day = ({String date, List<LedgerEntity> bills});

class _HomeLedgerTabState extends State<HomeLedgerTab> {
  final _scroll = ScrollController();

  /// 走势线停在第几格；为 null 时在线的尽头。
  final _mark = ValueNotifier<int?>(null);
  static final _nothing = ValueNotifier<EntryPreview?>(null);
  bool _calendar = false, _small = false, _steering = false, _pointing = false;
  String? _selectedDay, _filter;

  // Where every block of the phone list starts, to go from the line to a day
  // and back without laying the whole month out.
  List<double> _tops = const [];
  List<String?> _dates = const [];
  MonthPulse? _pulse;

  AppPreferences get _prefs => widget.app.preferences.value;
  Map<String, Object?> get _bookPayload => widget.book.payload;
  String get _mode => _bookPayload['display_mode'] as String? ?? 'month';
  String get _currency => _bookPayload['currency'] as String;
  int get _scale => currencyScales[_currency]!;
  bool get _thirds =>
      _mode == 'month' && MediaQuery.sizeOf(context).width >= FlowLayout.thirds;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_scrolled);
  }

  @override
  void didUpdateWidget(HomeLedgerTab old) {
    super.didUpdateWidget(old);
    if (old.month != widget.month) _reset();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _mark.dispose();
    super.dispose();
  }

  void _reset() {
    _mark.value = null;
    _selectedDay = null;
    _small = false;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  (String, String?) _period(List<LedgerEntity> bills) {
    if (_mode == 'all') {
      String? first, last;
      for (final bill in bills) {
        final day = bill.brief.day!;
        if (first == null || day.compareTo(first) < 0) first = day;
        if (last == null || day.compareTo(last) > 0) last = day;
      }
      if (first != null) {
        return (
          first,
          last == _openEnd
              ? null
              : isoBusinessDate(
                  businessDate(last).add(const Duration(days: 1)),
                ),
        );
      }
    }
    if (_mode == 'year') {
      return ('${widget.month.year}-01-01', '${widget.month.year + 1}-01-01');
    }
    return periodBounds(
      isoBusinessDate(widget.month),
      _bookPayload['month_start_day'] as int? ?? 1,
    );
  }

  void _shiftPeriod(int delta) {
    final m = widget.month;
    widget.onMonthChanged(
      _mode == 'year'
          ? DateTime(m.year + delta, m.month, 1)
          : DateTime(m.year, m.month + delta, 1),
    );
    setState(_reset);
  }

  String get _periodTitle => switch (_mode) {
    'all' => '全部账单',
    'year' => '${widget.month.year}年',
    _ => '${widget.month.month}月',
  };

  /// 上一段时间怎么称呼：“11月”“2025年”。
  String get _beforeTitle => _mode == 'year'
      ? '${widget.month.year - 1}年'
      : '${DateTime(widget.month.year, widget.month.month - 1).month}月';

  // ---------------------------------------------------------------- 数字

  PulseWords get _words => PulseWords(_prefs, _currency, _scale);
  String _money(BigInt minor) => _words.money(minor);

  // ---------------------------------------------------------------- 分类

  /// 一笔支出算在哪个顶层分类下。
  String _root(String? id) {
    if (id == null) return uncategorizedReportCategory;
    var at = id;
    for (var i = 0; i < 100; i++) {
      final parent = widget.view.find('category', at)?.brief.parent;
      if (parent == null) return at;
      at = parent;
    }
    return at;
  }

  bool _fits(LedgerEntity bill) => switch (_filter) {
    null => true,
    incomeFilter => bill.brief.billType == 'income',
    final root =>
      bill.brief.billType == 'expense' && _root(bill.brief.category) == root,
  };

  String _categoryName(String id) => id == uncategorizedReportCategory
      ? '未分类'
      : widget.view.find('category', id)?.name ?? '未分类';

  List<FtOption<String>> _categories(ReportResult? report) {
    final hide = _prefs.hideAmounts;
    final sums = report?.available == true
        ? report!.categoryExpenseRollupMinor
        : null;
    final roots = <(String, BigInt)>[
      for (final MapEntry(:key, :value) in (sums ?? const {}).entries)
        if (key == _root(key) || key == uncategorizedReportCategory)
          (key, parseMinor(value)),
    ]..sort((a, b) => b.$2.compareTo(a.$2));
    final income = report?.available == true
        ? report!.totals?.income.minor ?? BigInt.zero
        : BigInt.zero;
    return [
      const FtOption('', '全部'),
      for (final (id, value) in roots)
        if (value > BigInt.zero || id == _filter)
          FtOption(
            id,
            _categoryName(id),
            detail: hide ? null : _words.short(value),
            key: ValueKey('home-category-$id'),
          ),
      if (_filter != null &&
          _filter != incomeFilter &&
          !roots.any((e) => e.$1 == _filter))
        FtOption(_filter!, _categoryName(_filter!)),
      if (income > BigInt.zero || _filter == incomeFilter)
        FtOption(
          incomeFilter,
          '收入',
          detail: hide ? null : _words.short(income),
          key: const Key('home-category-income'),
        ),
    ];
  }

  void _choose(String value) => setState(() {
    _filter = value.isEmpty ? null : value;
    _mark.value = null;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  });

  // ---------------------------------------------------------------- 构建

  @override
  Widget build(BuildContext context) {
    final book = widget.book;
    final all = [
      for (final bill in widget.view.bills)
        if (bill.brief.book == book.id) bill,
    ];
    final (start, end) = _period(all);
    final bills = [
      for (final bill in all)
        if (_mode == 'all' ||
            bill.brief.day!.compareTo(start) >= 0 &&
                (end == null || bill.brief.day!.compareTo(end) < 0))
          bill,
    ];
    return ValueListenableBuilder<EntryPreview?>(
      valueListenable: widget.preview ?? _nothing,
      builder: (context, preview, _) => PulseBuilder(
        app: widget.app,
        space: widget.space,
        book: book,
        start: start,
        end: end,
        today: widget.today,
        monthly: _mode != 'month',
        compare: _mode != 'all',
        filter: _filter,
        builder: (context, state) {
          var pulse = state.pulse;
          if (preview != null && pulse != null && _filter == null) {
            pulse = preview.on(pulse);
          }
          _pulse = pulse;
          return _layout(context, bills, state, pulse, preview);
        },
      ),
    );
  }

  Widget _layout(
    BuildContext context,
    List<LedgerEntity> bills,
    PulseState state,
    MonthPulse? pulse,
    EntryPreview? preview,
  ) {
    final wide = FlowLayout.isWide(context);
    final shown = bills.where(_fits).toList()
      ..sort((a, b) {
        final d = b.brief.day!.compareTo(a.brief.day!);
        return d != 0 ? d : b.id.compareTo(a.id);
      });
    return Column(
      children: [
        FtTopArea(
          child: SafeArea(
            bottom: false,
            top: !wide,
            child: _top(context, wide, state, pulse, preview),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: _calendar && _mode == 'month'
                ? _plain(_calendarView(context, shown, state.report))
                : shown.isEmpty && preview == null
                ? _plain([_empty()])
                : _thirds
                ? _columns(context, shown, pulse, preview)
                : _days(context, shown, pulse),
          ),
        ),
      ],
    );
  }

  Widget _plain(List<Widget> children) {
    _tops = const [];
    return ListView(
      key: const Key('home-transactions-list'),
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _listPadding,
      children: [for (final child in children) FtReadable(child: child)],
    );
  }

  EdgeInsets get _listPadding =>
      EdgeInsets.only(bottom: 48 + MediaQuery.paddingOf(context).bottom);

  Future<void> _refresh() async {
    final report = await widget.app.autoSync.syncNow();
    if (!mounted) return;
    if (report == null && !widget.app.canSync) {
      showFtToast(context, '现在离线，联网后会自动同步。');
    }
  }

  Widget _empty() {
    final imported = widget.view.bills.any(
      (b) => b.brief.book == widget.book.id,
    );
    if (_filter != null) {
      return FtEmpty(
        title:
            '${_filter == incomeFilter ? '收入' : _categoryName(_filter!)}没有记录',
        secondary: '看全部',
        onSecondary: () => _choose(''),
      );
    }
    return FtEmpty(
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

  // ---------------------------------------------------------------- 顶部

  Widget _periodBar(BuildContext context, bool wide) {
    final t = context.ft;
    final canMove = _mode != 'all';
    final atEnd =
        _mode == 'month' &&
        isoBusinessDate(
              DateTime(widget.month.year, widget.month.month, 1),
            ).compareTo(widget.today.substring(0, 7)) >=
            0;
    final otherYear =
        _mode == 'month' &&
        !widget.today.startsWith('${widget.month.year}'.padLeft(4, '0'));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (canMove)
          IconButton(
            tooltip: _mode == 'year' ? '上一年' : '上个月',
            visualDensity: wide ? VisualDensity.compact : null,
            onPressed: () => _shiftPeriod(-1),
            icon: const Icon(Icons.chevron_left_rounded),
          ),
        Flexible(
          child: InkWell(
            key: const Key('home-period'),
            borderRadius: BorderRadius.circular(FlowRadius.segment),
            onTap: widget.onPickPeriod,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: canMove ? 4 : 10,
                vertical: 8,
              ),
              child: Text.rich(
                TextSpan(
                  text: _periodTitle,
                  children: [
                    if (otherYear)
                      TextSpan(
                        text: '  ${widget.month.year}',
                        style: FlowText.caption.copyWith(color: t.onTop2),
                      ),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: FlowText.title.copyWith(color: t.onTop),
              ),
            ),
          ),
        ),
        if (canMove)
          IconButton(
            tooltip: _mode == 'year' ? '下一年' : '下个月',
            visualDensity: wide ? VisualDensity.compact : null,
            onPressed: atEnd ? null : () => _shiftPeriod(1),
            icon: const Icon(Icons.chevron_right_rounded),
          ),
      ],
    );
  }

  List<Widget> _actions() => [
    if (_mode == 'month')
      IconButton(
        key: const Key('home-calendar-toggle'),
        tooltip: _calendar ? '列表' : '日历',
        onPressed: () => setState(() {
          _calendar = !_calendar;
          _reset();
        }),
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
  ];

  Widget _top(
    BuildContext context,
    bool wide,
    PulseState state,
    MonthPulse? pulse,
    EntryPreview? preview,
  ) {
    final x = FlowSpace.page(context);
    final options = _categories(state.report);
    // Two controls of the phone bar are icons, so their edges line up with x.
    final categories = SingleChildScrollView(
      key: const Key('home-categories'),
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: wide ? 0 : x - 11),
      child: FtOptions<String>(
        options: options,
        selected: _filter ?? '',
        onSelected: _choose,
        height: wide ? 40 : 44,
      ),
    );
    final showTrace = _prefs.showHomeTrend && !_prefs.hideAmounts;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: _small ? 1 : 0),
      duration: FlowMotion.of(context, FlowMotion.base),
      curve: FlowMotion.ease,
      builder: (context, small, _) {
        double mix(double a, double b) => a + (b - a) * small;
        final figure = !_prefs.showHomeSummary
            ? null
            : KeyedSubtree(
                key: const Key('home-summary-card'),
                child: ValueListenableBuilder<int?>(
                  valueListenable: _mark,
                  builder: (context, mark, _) {
                    final (lead, value, text) = _say(
                      state,
                      pulse,
                      mark,
                      preview,
                    );
                    return FtTopFigure(
                      valueKey: const Key('home-expense'),
                      lead: lead,
                      value: value,
                      text: text,
                      size: wide ? mix(56, 40) : mix(50, 28),
                      inline: wide,
                    );
                  },
                ),
              );
        final trace = !showTrace
            ? null
            : KeyedSubtree(
                key: const Key('home-trend-card'),
                child: pulse == null || pulse.slots < 2
                    ? SizedBox(height: wide ? 24 : 16)
                    : Padding(
                        padding: EdgeInsets.fromLTRB(
                          x,
                          mix(10, 4),
                          x,
                          mix(wide ? 14 : 4, 12),
                        ),
                        child: _trace(
                          context,
                          state,
                          pulse,
                          wide ? mix(158, 64) : mix(124, 56),
                          wide,
                        ),
                      ),
              );
        if (wide) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(x - 12, 0, x - 12, 0),
                child: Row(
                  children: [
                    _periodBar(context, true),
                    const SizedBox(width: FlowSpace.x6),
                    Expanded(
                      child: _prefs.showHomeSummary
                          ? Align(
                              alignment: Alignment.centerRight,
                              child: categories,
                            )
                          : const SizedBox.shrink(),
                    ),
                    const SizedBox(width: FlowSpace.x2),
                    ..._actions(),
                  ],
                ),
              ),
              Column(
                // From the bottom up: the figure is painted over the picture
                // the drop bends, which reaches a little above the line.
                verticalDirection: VerticalDirection.up,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  trace ?? const SizedBox(height: FlowSpace.x4),
                  if (figure != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(x, 2, x, 0),
                      child: figure,
                    ),
                ],
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: SizedBox(
                height: 48,
                child: Row(
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _periodBar(context, false),
                      ),
                    ),
                    widget.syncBadge,
                    ..._actions(),
                  ],
                ),
              ),
            ),
            Column(
              verticalDirection: VerticalDirection.up,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                ?trace,
                if (figure != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(x, mix(6, 0), x, 0),
                    child: figure,
                  ),
              ],
            ),
            if (_prefs.showHomeSummary)
              ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: 1 - small,
                  child: Padding(
                    padding: EdgeInsets.only(
                      top: trace == null ? 8 : 0,
                      bottom: 6,
                    ),
                    child: categories,
                  ),
                ),
              )
            else
              const SizedBox(height: FlowSpace.x3),
          ],
        );
      },
    );
  }

  Widget _trace(
    BuildContext context,
    PulseState state,
    MonthPulse pulse,
    double height,
    bool wide,
  ) {
    return ValueListenableBuilder<int?>(
      valueListenable: _mark,
      builder: (context, mark, _) {
        return PulseTrace(
          id: state.id ?? '',
          pulse: pulse,
          words: _words,
          budget: _prefs.showHomeBudget && _filter == null,
          yearly: _mode != 'month',
          before: _beforeTitle,
          height: height,
          mark: mark,
          hover: wide,
          labels: !_small,
          semanticLabel: '${_mode == 'year' ? '今年' : '这个月'}的花销走势，左右键按天看',
          describe: (slot) {
            final (lead, value, text) = _say(state, pulse, slot, null);
            return '$lead $value。$text';
          },
          onPick: (slot, done) => _look(slot, done: done),
        );
      },
    );
  }

  String _slotName(MonthPulse pulse, int slot) =>
      PulseTrace.slotName(pulse, slot, yearly: _mode != 'month');

  /// 顶部永远是一个数字加一句话，说的都是线上当前那个位置。
  (String, String, String) _say(
    PulseState state,
    MonthPulse? pulse,
    int? mark,
    EntryPreview? preview,
  ) {
    final income = _filter == incomeFilter;
    final spent = income
        ? '收入'
        : _filter == null
        ? '花了'
        : '${_categoryName(_filter!)}花了';
    if (pulse == null) {
      return (
        spent,
        '待核对',
        state.query != null && state.report == null
            ? '正在汇总…'
            : '汇总还在核对，同步完成后会自动更新。',
      );
    }
    if (preview == null && mark != null && mark >= 1 && mark <= pulse.upto) {
      final one = pulse.spend[mark], monthly = _mode != 'month';
      final what = one == BigInt.zero
          ? '没有记录'
          : '${income ? '收入' : '花了'} ${_money(one)}';
      return (
        '到${_slotName(pulse, mark)}',
        _money(pulse.total[mark]),
        monthly ? '当月$what' : '${weekdayOf(pulse.starts[mark - 1])}，当天$what',
      );
    }
    if (preview != null) {
      return (spent, _money(pulse.sum), _words.draft(pulse, preview));
    }
    final left = _prefs.showHomeBudget ? pulse.left : null;
    final parts = <String>[];
    final before = pulse.beforeHere;
    if (before != null && _mode != 'all') {
      final gap = pulse.sum - before;
      final than = '$_beforeTitle${pulse.running ? '同期' : ''}';
      parts.add(
        _prefs.hideAmounts
            ? ''
            : gap == BigInt.zero
            ? '和$than一样'
            : '比$than${gap > BigInt.zero ? '多' : '少'} ${_money(gap.abs())}',
      );
    }
    // The days that are left say it in the list below; no need to say it twice.
    if (left != null &&
        _filter == null &&
        (!pulse.running || pulse.upto == pulse.slots || left < BigInt.zero)) {
      parts.add(_prefs.hideAmounts ? '' : _words.remains(left));
    }
    final text = parts.where((part) => part.isNotEmpty).join('，');
    return (
      spent,
      _money(pulse.sum),
      _prefs.hideAmounts ? '金额已隐藏，走势图暂不展示。' : text,
    );
  }

  // ---------------------------------------------------------------- 线和账单

  /// 线上走到第 [slot] 格：手机把那天的账单滚过来，桌面把那天留亮。
  void _look(int? slot, {required bool done}) {
    _mark.value = slot;
    final pulse = _pulse;
    if (_thirds) {
      if (_pointing != (slot != null)) setState(() => _pointing = slot != null);
      return;
    }
    if (slot == null || pulse == null || _tops.isEmpty) return;
    if (!_scroll.hasClients) return;
    final day = _mode == 'month'
        ? pulse.starts[slot - 1]
        : slot < pulse.slots
        ? isoBusinessDate(
            businessDate(pulse.starts[slot]).subtract(const Duration(days: 1)),
          )
        : _openEnd;
    var index = _dates.indexWhere(
      (date) => date != null && date.compareTo(day) <= 0,
    );
    if (index < 0) index = _dates.length - 1;
    final position = _scroll.position, max = position.maxScrollExtent;
    if (max <= 0) return;
    final middle = (_tops[index] + _tops[index + 1]) / 2;
    _steering = true;
    _scroll.jumpTo(
      (middle / (1 + position.viewportDimension / max)).clamp(0.0, max),
    );
    _steering = false;
  }

  void _scrolled() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final top = position.pixels, max = position.maxScrollExtent;
    if (!_steering) {
      // The list gets taller once the line has shrunk; with few bills it would
      // jump back and forth.
      if (!_small && top > 24 && max > 230) setState(() => _small = true);
      if (_small && top < 4) setState(() => _small = false);
    }
    final pulse = _pulse;
    if (_steering || _thirds || _tops.isEmpty || pulse == null) return;
    if (top < 4 || max <= 0) {
      _mark.value = null;
      return;
    }
    // The reading point moves from the top of the screen to the bottom, so the
    // first and the last day can both be reached.
    final probe = top + top / max * position.viewportDimension;
    String? day;
    for (var i = 0; i < _dates.length && _tops[i] <= probe; i++) {
      day = _dates[i] ?? day;
    }
    final slot = day == null ? 0 : pulse.slotOf(day);
    _mark.value = slot < 1 ? null : slot.clamp(1, pulse.upto);
  }

  // ---------------------------------------------------------------- 账单列表

  List<_Day> _group(List<LedgerEntity> bills) {
    final days = <_Day>[];
    for (final bill in bills) {
      final date = bill.brief.day!;
      if (days.isEmpty || days.last.date != date) {
        days.add((date: date, bills: []));
      }
      days.last.bills.add(bill);
    }
    return days;
  }

  /// 月底之前剩下的日子。
  Widget? _ahead(MonthPulse? pulse, {bool dense = false}) {
    if (pulse == null ||
        !_prefs.showHomeBudget ||
        _filter != null ||
        _mode != 'month' ||
        !pulse.running ||
        pulse.upto >= pulse.slots ||
        pulse.left == null) {
      return null;
    }
    final t = context.ft;
    final from = businessDate(pulse.starts[pulse.upto]).day;
    final to = businessDate(pulse.starts.last).day;
    final daily = pulse.daily;
    return FtDayBlock(
      key: const Key('home-budget-card'),
      day: from == to ? '$to' : '$from–$to',
      dense: dense,
      faded: dense && _pointing,
      children: [
        SizedBox(
          height: FtBillLine.heightOf(context, dense: dense),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              _prefs.hideAmounts
                  ? '预算金额已隐藏'
                  : daily == null
                  ? '预算已经用完了'
                  : '还能花 ${_money(pulse.left!)}，每天 ${_words.short(daily)} 左右',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: FlowText.bodySmall.copyWith(color: t.ink2),
            ),
          ),
        ),
      ],
    );
  }

  Widget _days(
    BuildContext context,
    List<LedgerEntity> bills,
    MonthPulse? pulse,
  ) {
    final days = _group(bills);
    final ahead = _ahead(pulse);
    final heights = [
      if (ahead != null) FtDayBlock.heightOf(context, 1),
      for (final day in days) FtDayBlock.heightOf(context, day.bills.length),
    ];
    var at = 0.0;
    _tops = [0, for (final height in heights) at += height];
    _dates = [if (ahead != null) null, for (final day in days) day.date];
    final first = ahead == null ? 0 : 1;
    return ListView.builder(
      key: const Key('home-transactions-list'),
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: _listPadding,
      itemCount: heights.length,
      itemExtentBuilder: (index, _) =>
          index < heights.length ? heights[index] : null,
      itemBuilder: (context, index) {
        if (index < first) return ahead;
        final day = days[index - first];
        return _day(day, last: index == heights.length - 1);
      },
    );
  }

  Widget _day(_Day day, {bool last = false}) {
    final open = day.date == _openEnd;
    final date = businessDate(day.date);
    final yesterday = isoBusinessDate(
      businessDate(widget.today).subtract(const Duration(days: 1)),
    );
    return FtDayBlock(
      day: open ? '未定' : '${date.day}',
      word: open
          ? null
          : day.date == widget.today
          ? '今天'
          : day.date == yesterday
          ? '昨天'
          : _mode == 'month'
          ? weekdayOf(day.date)
          : '${date.month}月',
      divider: !last,
      children: [for (final bill in day.bills) _bill(bill)],
    );
  }

  Widget _columns(
    BuildContext context,
    List<LedgerEntity> bills,
    MonthPulse? pulse,
    EntryPreview? preview,
  ) {
    _tops = const [];
    final t = context.ft;
    final (start, end) = periodBounds(
      isoBusinessDate(widget.month),
      _bookPayload['month_start_day'] as int? ?? 1,
    );
    final first = businessDate(start);
    String after(int days) => isoBusinessDate(
      DateTime.utc(first.year, first.month, first.day + days),
    );
    final cuts = [start, after(10), after(20), end];
    final ordinary = first.day == 1;
    final replaced = preview?.replaces;
    final days = {
      for (final day in _group(bills.reversed.toList())) day.date: day.bills,
    };
    final ghost =
        preview != null &&
            preview.day.compareTo(start) >= 0 &&
            preview.day.compareTo(end) < 0
        ? preview
        : null;
    if (ghost != null) days.putIfAbsent(ghost.day, () => []);
    final dates = days.keys.toList()..sort();
    String name(int i) {
      if (ordinary) return const ['上旬', '中旬', '下旬'][i];
      final last = isoBusinessDate(
        businessDate(cuts[i + 1]).subtract(const Duration(days: 1)),
      );
      return '${monthDayOf(cuts[i])}–${monthDayOf(last)}';
    }

    Widget column(int i, int? mark) {
      final from = cuts[i], to = cuts[i + 1];
      final mine = [
        for (final date in dates)
          if (date.compareTo(from) >= 0 && date.compareTo(to) < 0) date,
      ];
      var sum = BigInt.zero;
      if (pulse != null) {
        for (var slot = 1; slot <= pulse.upto; slot++) {
          final day = pulse.starts[slot - 1];
          if (day.compareTo(from) >= 0 && day.compareTo(to) < 0) {
            sum += pulse.spend[slot];
          }
        }
      }
      final here = mark == null || pulse == null || mark > pulse.upto
          ? null
          : pulse.starts[mark - 1];
      final reached =
          pulse == null || pulse.starts[pulse.upto - 1].compareTo(from) >= 0;
      final ends =
          pulse != null && pulse.starts[pulse.upto - 1].compareTo(to) < 0;
      final ahead = reached && ends ? _ahead(pulse, dense: true) : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(0, 14, 0, 10),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.line)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    name(i),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: FlowText.bodySmall.copyWith(
                      color: t.ink2,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (sum > BigInt.zero)
                  Text(
                    _money(sum),
                    style: FlowText.bodySmall.copyWith(
                      color: t.ink2,
                      fontWeight: FontWeight.w500,
                      fontFeatures: FlowText.tabular,
                    ),
                  ),
              ],
            ),
          ),
          for (final date in mine)
            FtDayBlock(
              day: '${businessDate(date).day}',
              dense: true,
              here: date == here,
              faded: _pointing && here != null && date != here,
              children: [
                for (final bill in days[date]!)
                  if (bill.id != replaced) _bill(bill, dense: true),
                if (ghost != null && ghost.day == date)
                  FtBillLine(
                    key: const Key('home-entry-preview'),
                    title: ghost.title,
                    detail: ghost.detail,
                    amount: ghost.amount,
                    yuan: ghost.yuan,
                    draft: true,
                    dense: true,
                  ),
              ],
            ),
          ?ahead,
          if (mine.isEmpty && reached && ahead == null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                '没有记录',
                style: FlowText.bodySmall.copyWith(color: t.ink2),
              ),
            ),
        ],
      );
    }

    return ListView(
      key: const Key('home-transactions-list'),
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        FlowSpace.page(context),
        0,
        FlowSpace.page(context),
        FlowSpace.x12,
      ),
      children: [
        ValueListenableBuilder<int?>(
          valueListenable: _mark,
          builder: (context, mark, _) => Row(
            key: const Key('home-desktop-panes'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 44),
                Expanded(child: column(i, mark)),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _bill(LedgerEntity bill, {bool dense = false}) {
    final view = widget.view;
    final p = bill.payload;
    final money = Money.fromJson(p['money']);
    final type = p['bill_type'];
    final category = p['category_id'] == null
        ? null
        : view.find('category', p['category_id'] as String);
    String? account(Object? id) =>
        id is String ? view.find('account', id)?.name : null;
    // The public copy leaves the user's own accounts out.
    final to = type == 'transfer' || type == 'credit_repayment'
        ? account((bill.editablePayload ?? p)['to_account_id'])
        : null;
    final name =
        category?.name ??
        switch (type) {
          'income' => '收入',
          'expense' => '未分类',
          'transfer' => to == null ? '转账' : '转到$to',
          'credit_repayment' => to == null ? '还款' : '还$to',
          'refund' => '退款',
          'reimbursement' => '报销',
          _ => '账务记录',
        };
    final parentId = category?.payload['parent_id'];
    final shown = BillPresentation.create(
      preferences: _prefs,
      category: name,
      note: p['note'] as String? ?? '',
      parentCategory: parentId is String
          ? view.find('category', parentId)?.name
          : null,
    );
    final tone = MoneyFormat.tone(type);
    final counted =
        !_prefs.hideAmounts && (type == 'expense' || type == 'income');
    return FtBillLine(
      key: ValueKey('bill-${bill.id}'),
      leading: !_prefs.showCategoryIcons
          ? null
          : type == 'transfer'
          ? const FtGlyph(
              '',
              icon: Icons.swap_horiz_rounded,
              size: FtGlyphSize.small,
            )
          : FtGlyph.of(
              name,
              glyph: category?.payload['glyph'] as String?,
              tone: type == 'income' ? FtGlyphTone.income : FtGlyphTone.neutral,
              size: FtGlyphSize.small,
            ),
      title: shown.title,
      detail: shown.subtitle,
      tag: bill.conflicted
          ? '有冲突'
          : type == 'refund' && shown.title != '退款'
          ? '退款'
          : type == 'reimbursement' && shown.title != '报销'
          ? '报销'
          : null,
      amount: MoneyFormat.listed(_prefs, money, type, bookCurrency: _currency),
      yuan: counted
          ? money.minor.toDouble() /
                BigInt.from(10).pow(money.currencyScale).toDouble()
          : 0,
      tone: tone == FtTone.neutral ? FtTone.muted : tone,
      color: MoneyFormat.colorOverride(context, _prefs, tone),
      fresh: widget.freshIds.contains(bill.id),
      dense: dense,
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
                  color: isSelected ? t.fill : null,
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
                        // Heavier on the days that cost more, like the bills.
                        fontWeight: _prefs.hideAmounts
                            ? null
                            : FlowHeft.amount(_words.yuan(expense)),
                        color: isSelected
                            ? t.onAccent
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
                          color: isSelected ? t.onAccent : t.ink2,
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
        : bills.where((b) => b.brief.day == selected).toList();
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
              // Not the room the navigation takes at the end of the page.
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1.05,
              children: cells,
            ),
          ],
        ),
      ),
      if (selected != null) ...[
        const SizedBox(height: FlowSpace.x3),
        if (dayBills.isEmpty)
          FtDayBlock(
            day: '${businessDate(selected).day}',
            word: weekdayOf(selected),
            divider: false,
            children: [
              SizedBox(
                height: FtBillLine.heightOf(context),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '这天没有记账。',
                    style: FlowText.bodySmall.copyWith(color: t.ink2),
                  ),
                ),
              ),
            ],
          )
        else
          _day((date: selected, bills: dayBills), last: true),
      ],
    ];
  }
}
