import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../data/ledger/ledger_lens.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../domain/ledger/calendar_rules.dart';
import 'month_pulse.dart';

/// 只看收入。
const incomeFilter = 'income';

/// 一本账这个月的预算还剩多少。
typedef PulseRoom = ({
  LedgerEntity book,
  String start,
  String end,
  BigInt left,
});

/// 流水页和记一笔顶部共用的取数。
@immutable
final class PulseState {
  const PulseState({
    this.id,
    this.query,
    this.report,
    this.pulse,
    this.rooms = const [],
    this.missing = const [],
  });

  /// 换了时间才会变，换分类不变；走势线据此决定是重新走一遍还是变形过去。
  final Object? id;
  final ReportQuery? query;

  /// 整段时间、不分类的报表；还没核对完时为 null 或不可用。
  final ReportResult? report;
  final MonthPulse? pulse;

  /// 合计不能直接和预算比时（看几本账，或只看一个人付的），每本账各剩多少。
  /// 今天不在这段时间里、或者只看一本账时是空的。
  final List<PulseRoom> rooms;

  /// 还没核对完、合计里没有的账本。
  final List<LedgerEntity> missing;
}

/// 订阅一段时间和它上一段时间的报表，拼成 [MonthPulse]。
class PulseBuilder extends StatefulWidget {
  const PulseBuilder({
    required this.app,
    required this.space,
    required this.lens,
    required this.start,
    required this.end,
    required this.today,
    required this.builder,
    this.monthly = false,
    this.compare = true,
    this.filter,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final LedgerLens lens;
  final String start;

  /// 不含这一天；为 null 时没有可汇总的范围。
  final String? end;
  final String today;

  /// 按年看：一格一个月。
  final bool monthly;

  /// 是否和上一段时间比。
  final bool compare;

  /// 一个顶层分类、[uncategorizedReportCategory] 或 [incomeFilter]。
  final String? filter;
  final Widget Function(BuildContext context, PulseState state) builder;

  @override
  State<PulseBuilder> createState() => _PulseBuilderState();
}

class _PulseBuilderState extends State<PulseBuilder> {
  StreamSubscription<LedgerReading>? _subscription;
  LedgerReading? _reading;
  bool _failed = false;

  // Worked out once, not on every frame of an animation.
  Object? _key;
  ReportQuery? _query;
  PulseState _state = const PulseState();

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  @override
  void didUpdateWidget(PulseBuilder old) {
    super.didUpdateWidget(old);
    if (!identical(old.app.repository, widget.app.repository) ||
        old.space.id != widget.space.id) {
      _subscribe();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  void _subscribe() {
    _subscription?.cancel();
    _reading = null;
    _failed = false;
    _key = _query = null;
    _state = const PulseState();
    _subscription = LedgerReportingService(widget.app.repository)
        .watchReading(widget.space)
        .listen(
          (reading) => setState(() {
            _reading = reading;
            _failed = false;
          }),
          onError: (Object _) => setState(() => _failed = true),
        );
  }

  /// What is asked for now. Another category or month is worked out from the
  /// reading at hand, so everything on the page changes in the same frame.
  void _work() {
    final lens = widget.lens;
    final end = widget.end;
    final period = (
      widget.space.id,
      lens.look,
      widget.start,
      end,
      widget.monthly,
      widget.compare,
    );
    final key = (_reading, lens.key, period, widget.filter, widget.today);
    if (key == _key) return;
    _key = key;
    if (end == null) {
      _query = null;
      _state = const PulseState();
      return;
    }
    final query = _query = lens.query(widget.start, end);
    if (_reading == null) return;
    final reading = LensReading(_reading!, lens);
    ReportQuery? before;
    if (widget.compare && widget.start.compareTo('0002') > 0) {
      if (widget.monthly) {
        final year = businessDate(widget.start).year;
        before = lens.query(
          isoBusinessDate(DateTime.utc(year - 1)),
          isoBusinessDate(DateTime.utc(year)),
        );
      } else {
        final (start, stop) = periodBounds(
          isoBusinessDate(
            businessDate(widget.start).subtract(const Duration(days: 1)),
          ),
          lens.monthStart,
        );
        before = lens.query(start, stop);
      }
    }
    final income = widget.filter == incomeFilter;
    final category = income ? null : widget.filter;
    final reports = reading.reports([
      (query: query, category: null),
      if (category != null) (query: query, category: category),
      if (before != null) (query: before, category: category),
    ]);
    final report = reports.first;
    _state = PulseState(
      id: period,
      query: query,
      report: report,
      pulse: MonthPulse.of(
        category == null ? report : reports[1],
        query: query,
        today: widget.today,
        previous: before == null ? null : reports.last,
        previousQuery: before,
        budget: widget.filter == null && lens.plain && report.available
            ? report.budget
            : null,
        income: income,
        monthly: widget.monthly,
      ),
      rooms: [
        if (!lens.plain &&
            !widget.monthly &&
            widget.today.compareTo(query.startDate) >= 0 &&
            widget.today.compareTo(end) < 0)
          for (final (book, report) in reading.budgets(widget.today))
            (
              book: book,
              start: lens.monthOf(book, widget.today).startDate,
              end: lens.monthOf(book, widget.today).endDateExclusive,
              left: BigInt.parse(report.budget!['remaining_minor']! as String),
            ),
      ],
      missing: reading.missing(query),
    );
  }

  @override
  Widget build(BuildContext context) {
    _work();
    final valid =
        !_failed &&
        widget.app.space?.id == widget.space.id &&
        !widget.app.switchingSpace;
    return widget.builder(
      context,
      valid && _reading != null ? _state : PulseState(query: _query),
    );
  }
}
