import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../data/people/bill_people.dart';
import '../../data/people/people_models.dart';
import '../../data/preferences/app_preferences.dart';
import '../../ui/ui.dart';
import '../shared/account_guard.dart';
import '../shared/money_format.dart';
import '../shared/month_list.dart';
import 'people_shell.dart';

/// 谁留下的，不带“已退出”。
String snapshotOwner(BillPeople people, PeopleDeparture gone) => people
    .user(
      gone.userId,
      people.info?.books.values
              .where((book) => book.departures.any((one) => one.id == gone.id))
              .firstOrNull
              ?.bookId ??
          '',
    )
    .replaceFirst('（已退出）', '');

/// 快照里的一笔：数字空心，写明是谁留下的。它不是账单，不算进任何合计。
class SnapshotLine extends StatelessWidget {
  const SnapshotLine({
    required this.bill,
    required this.by,
    required this.preferences,
    required this.currency,
    this.when,
    this.dense = false,
    this.onTap,
    super.key,
  });
  final DepartedBill bill;

  /// 旁边没有日期时写上哪一天。
  final String? when;

  /// 谁留下的；已经在说一个人时不用写。
  final String? by;
  final AppPreferences preferences;
  final String currency;
  final bool dense;
  final VoidCallback? onTap;

  static String titleOf(DepartedBill bill) {
    final note = bill.note.split('\n').first.trim();
    return note.isNotEmpty ? note : bill.category ?? _kind(bill.type);
  }

  static String _kind(String type) => switch (type) {
    'income' => '收入',
    'refund' => '退款',
    'reimbursement' => '报销',
    'transfer' => '转账',
    'credit_repayment' => '还款',
    'expense' => '未分类',
    _ => '账务记录',
  };

  @override
  Widget build(BuildContext context) => FtBillLine(
    title: titleOf(bill),
    detail: by == null ? bill.category : ['$by的快照', ?when].join('，'),
    amount: MoneyFormat.listed(
      preferences,
      bill.money,
      bill.type,
      bookCurrency: currency,
    ),
    hollow: true,
    dense: dense,
    onTap: onTap,
  );
}

/// 点开一笔快照：只能看。
Future<void> showSnapshot(
  BuildContext context, {
  required AppPreferences preferences,
  required BillPeople people,
  required String book,
  required DepartedBill bill,
  required String by,
  required String today,
}) => showFtSheet<void>(
  context,
  title: SnapshotLine.titleOf(bill),
  builder: (context) {
    final payer = bill.payer;
    final paid = switch (payer?.member) {
      final id? => people.user(id, book).replaceFirst('（已退出）', ''),
      _ => bill.personName ?? people.payerName(payer, book) ?? '没写',
    };
    final recorder = bill.recordedBy == null
        ? null
        : people.user(bill.recordedBy, book).replaceFirst('（已退出）', '');
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FtListItem(
          title: '金额',
          value:
              '${MoneyFormat.listed(preferences, bill.money, bill.type)}'
              '${bill.money.currency == 'CNY' ? '' : ' ${bill.money.currency}'}',
        ),
        FtListItem(title: '日期', value: dayWords(bill.day, today)),
        if (bill.category case final category?)
          FtListItem(title: '分类', value: category),
        if (const {'expense', 'income'}.contains(bill.type))
          FtListItem(title: bill.type == 'income' ? '谁收的' : '谁付的', value: paid),
        if (recorder != null && recorder != paid)
          FtListItem(title: '谁记的', value: recorder),
        if (bill.tags.isNotEmpty)
          FtListItem(title: '标签', value: bill.tags.join('、')),
        if (bill.images > 0)
          FtListItem(title: '图片', value: '${bill.images} 张，没有留下'),
        if (bill.note.contains('\n'))
          FtListItem(title: '备注', subtitle: bill.note),
        FtFoot('$by退出时留下的，只能看，不算进这本账。'),
        const SizedBox(height: FlowSpace.x4),
      ],
    );
  },
);

/// 一个人退出时留下的全部快照。
class SnapshotsPage extends StatelessWidget {
  const SnapshotsPage({
    required this.app,
    required this.space,
    required this.bookId,
    required this.departure,
    required this.clock,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final String bookId;
  final PeopleDeparture departure;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) => app.identity == null
      ? _read()
      : AccountGuard(app: app, title: '快照', builder: (_) => _read());

  Widget _read() => PeopleReader(
    app: app,
    space: space,
    title: '快照',
    builder: (context, seen) {
      final (:view, :people, reading: _) = seen;
      final book = view.find('book', bookId);
      final kept = app.people.departed(departure.id);
      final by = people
          .user(departure.userId, bookId)
          .replaceFirst('（已退出）', '');
      if (book == null || kept == null) {
        return FtTopPage(
          title: '快照',
          children: [
            FtEmpty(
              title: book == null ? '这本账已经不在这里了' : '快照还没取到',
              message: book == null ? '可能已经退出，或者被删掉了。' : '联网后会自动补上。',
            ),
          ],
        );
      }
      final today = todayIn(book, clock());
      final currency = book.payload['currency'] as String? ?? 'CNY';
      final bills = [...kept]
        ..sort((a, b) {
          final day = b.day.compareTo(a.day);
          return day != 0 ? day : b.id.compareTo(a.id);
        });
      return FtTopPage(
        title: '快照',
        listKey: const Key('snapshots'),
        figure: FtTopFigure(
          lead: '$by的快照',
          value: '${bills.length}',
          unit: '笔',
          text: '退出时留下的样子，只能看，不算进「${book.name}」',
        ),
        slivers: monthSlivers(
          context,
          dates: [for (final bill in bills) bill.day],
          today: today,
          line: (index, dense) => SnapshotLine(
            key: ValueKey('snapshot-${bills[index].id}'),
            bill: bills[index],
            by: null,
            preferences: app.preferences.value,
            currency: currency,
            dense: dense,
            onTap: () => showSnapshot(
              context,
              preferences: app.preferences.value,
              people: people,
              book: bookId,
              bill: bills[index],
              by: by,
              today: today,
            ),
          ),
        ),
      );
    },
  );
}
