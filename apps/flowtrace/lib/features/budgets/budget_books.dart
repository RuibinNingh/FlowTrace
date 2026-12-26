import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_lens.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_reporting.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import '../home/pulse_view.dart';
import '../statistics/report_widgets.dart';
import 'budget_view.dart' show StatisticsFrame;

/// 看几本账时的「预算」：一本一只杯子，互相不加在一起。点一只，去那一本。
class BudgetBooks extends StatelessWidget {
  const BudgetBooks({
    required this.app,
    required this.lens,
    required this.reading,
    required this.day,
    required this.today,
    required this.page,
    required this.onOpen,
    super.key,
  });
  final AppController app;
  final LedgerLens lens;
  final LedgerReading reading;

  /// 看的是哪个月，和今天。
  final String day, today;
  final StatisticsFrame page;
  final ValueChanged<String> onOpen;

  static BigInt _of(ReportResult report, String key) =>
      parseMinor(report.budget![key]);

  @override
  Widget build(BuildContext context) {
    if (app.preferences.value.hideAmounts) {
      return page(
        children: const [
          FtEmpty(title: '预算金额已隐藏', message: '关闭“隐藏金额”后可以查看和修改预算。'),
        ],
      );
    }
    final words = PulseWords(app.preferences.value, lens.currency, lens.scale);
    final budgets = LensReading(reading, lens).budgets(day);
    final set = {for (final (book, _) in budgets) book.id};
    final without = [
      for (final book in lens.counted)
        if (!set.contains(book.id)) book,
    ];
    double part(ReportResult report) {
      final spent = _of(report, 'spent_minor');
      return spent <= BigInt.zero
          ? 0
          : spent.toDouble() / _of(report, 'limit_minor').toDouble();
    }

    String percent(ReportResult report) =>
        '${reportWholePercent(_of(report, 'spent_minor'), _of(report, 'limit_minor'))}%';
    final over = [
      for (final (book, report) in budgets)
        if (_of(report, 'remaining_minor').isNegative) book.name,
    ];
    final most = budgets.isEmpty
        ? null
        : budgets.reduce((a, b) => part(b.$2) > part(a.$2) ? b : a);
    // One dashed line only makes sense when every month is the same month.
    final (start, end) = periodBounds(day, lens.monthStart);
    final days = businessDate(end).difference(businessDate(start)).inDays;
    final passed =
        businessDate(today).difference(businessDate(start)).inDays + 1;
    final due = lens.mixedStarts || passed <= 0 || passed >= days
        ? null
        : passed / days;
    Widget none(LedgerEntity book) => FtLine(
      key: ValueKey('budget-book-${book.id}'),
      title: book.name,
      note: '去设一个',
      amount: '',
      onTap: () => onOpen(book.id),
    );
    return page(
      figure: FtTopFigure(
        lead: budgets.isEmpty ? '还没有预算' : '${budgets.length} 本账',
        text: most == null
            ? '每本账各定各的，不加在一起'
            : over.isNotEmpty
            ? '${over.join('、')}超出预算了'
            : budgets.length == 1
            ? '${most.$1.name}用了 ${percent(most.$2)}'
            : '都在预算里，${most.$1.name}用得最多，${percent(most.$2)}',
        turn: day,
      ),
      picture: budgets.isEmpty
          ? null
          : FtCups(
              key: const Key('budget-books-cups'),
              lead: false,
              cups: [
                for (final (book, report) in budgets)
                  FtCup(
                    book.id,
                    book.name,
                    part(report),
                    text: percent(report),
                    says: '${book.name}，用了 ${percent(report)}',
                  ),
              ],
              selected: null,
              onSelected: (id) => onOpen(id as String),
              due: due,
              dueText: due == null ? null : '今天该到 ${(due * 100).round()}%',
            ),
      children: [
        if (budgets.isNotEmpty)
          FtBlock(
            '一本账一份预算',
            note: '点开看那一本',
            children: [
              for (final (book, report) in budgets)
                FtLine(
                  key: ValueKey('budget-book-${book.id}'),
                  title: book.name,
                  note: switch (_of(report, 'remaining_minor')) {
                    final left when left.isNegative =>
                      '超出 ${words.money(-left)}',
                    final left => '还剩 ${words.money(left)}',
                  },
                  bad: _of(report, 'remaining_minor').isNegative,
                  amount: words.money(_of(report, 'spent_minor')),
                  yuan: words.yuan(_of(report, 'spent_minor')),
                  onTap: () => onOpen(book.id),
                ),
            ],
          ),
        if (without.isNotEmpty)
          FtBlock('没设预算的', children: [for (final book in without) none(book)]),
      ],
    );
  }
}
