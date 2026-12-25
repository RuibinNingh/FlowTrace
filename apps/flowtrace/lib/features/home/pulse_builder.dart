import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/currency_catalog.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../domain/ledger/calendar_rules.dart';
import 'month_pulse.dart';

/// 只看收入。
const incomeFilter = 'income';

/// 流水页和记一笔顶部共用的取数。
@immutable
final class PulseState {
  const PulseState({this.id, this.query, this.report, this.pulse});

  /// 换了时间或分类才会变；走势线据此决定要不要重新走一遍。
  final Object? id;
  final ReportQuery? query;

  /// 整段时间、不分类的报表；还没核对完时为 null 或不可用。
  final ReportResult? report;
  final MonthPulse? pulse;
}

/// 订阅一段时间和它上一段时间的报表，拼成 [MonthPulse]。
class PulseBuilder extends StatefulWidget {
  const PulseBuilder({
    required this.app,
    required this.space,
    required this.book,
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
  final LedgerEntity book;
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
  Stream<List<ReportResult>>? _stream;
  Object? _signature;
  ReportQuery? _query, _before;
  // A result is parsed once, not on every frame of an animation.
  List<ReportResult>? _seen;
  (String, String?, bool)? _seenFor;
  PulseState _state = const PulseState();

  void _subscribe() {
    final currency = widget.book.payload['currency'] as String;
    final scale = currencyScales[currency]!;
    final end = widget.end;
    final signature = (
      widget.app.repository,
      widget.space.id,
      widget.book.id,
      currency,
      widget.start,
      end,
      widget.monthly,
      widget.compare,
      widget.filter,
      widget.book.payload['month_start_day'],
    );
    if (signature == _signature) return;
    _signature = signature;
    _seen = null;
    if (end == null) {
      _query = _before = null;
      _stream = null;
      return;
    }
    ReportQuery make(String start, String end) => ReportQuery(
      bookId: widget.book.id,
      reportCurrency: currency,
      reportScale: scale,
      startDate: start,
      endDateExclusive: end,
    );
    final query = _query = make(widget.start, end);
    ReportQuery? before;
    if (widget.compare && widget.start.compareTo('0002') > 0) {
      if (widget.monthly) {
        final year = businessDate(widget.start).year;
        before = make(
          isoBusinessDate(DateTime.utc(year - 1)),
          isoBusinessDate(DateTime.utc(year)),
        );
      } else {
        final (start, stop) = periodBounds(
          isoBusinessDate(
            businessDate(widget.start).subtract(const Duration(days: 1)),
          ),
          widget.book.payload['month_start_day'] as int? ?? 1,
        );
        before = make(start, stop);
      }
    }
    _before = before;
    final filter = widget.filter == incomeFilter ? null : widget.filter;
    _stream = LedgerReportingService(widget.app.repository)
        .watchAll(widget.space, [
          (query: query, category: null),
          if (filter != null) (query: query, category: filter),
          if (before != null) (query: before, category: filter),
        ]);
  }

  PulseState _read(List<ReportResult>? reports) {
    if (reports == null || _query == null) return PulseState(query: _query);
    final key = (widget.today, widget.filter, widget.monthly);
    if (identical(reports, _seen) && key == _seenFor) return _state;
    _seen = reports;
    _seenFor = key;
    final own = widget.filter != null && widget.filter != incomeFilter;
    final report = reports.first, main = own ? reports[1] : report;
    return _state = PulseState(
      id: _signature,
      query: _query,
      report: report,
      pulse: MonthPulse.of(
        main,
        query: _query!,
        today: widget.today,
        previous: _before == null ? null : reports.last,
        previousQuery: _before,
        budget: widget.filter == null && report.available
            ? report.budget
            : null,
        income: widget.filter == incomeFilter,
        monthly: widget.monthly,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _subscribe();
    return StreamBuilder<List<ReportResult>>(
      key: ValueKey(_signature.hashCode),
      stream: _stream,
      builder: (context, snapshot) {
        final valid =
            !snapshot.hasError &&
            widget.app.space?.id == widget.space.id &&
            !widget.app.switchingSpace;
        // Another month or category takes a moment to read; until then the
        // previous line stays instead of an empty flash.
        final waiting = valid && snapshot.data == null && _query != null;
        return widget.builder(
          context,
          waiting && _state.query != null
              ? _state
              : _read(valid ? snapshot.data : null),
        );
      },
    );
  }
}
