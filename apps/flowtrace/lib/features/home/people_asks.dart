import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../core/network/api_failure.dart';
import '../../data/ledger/ledger_lens.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/people/bill_people.dart';
import '../../data/people/people_controller.dart' show payerWrite;
import '../../domain/attribution/attribution.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import '../shared/bill_line.dart';
import '../shared/money_format.dart';

/// 流水最上面的提醒：[first] 之后是别人记成我付的账，和第一次有人替我记的账本。
/// 不点也不影响别的。
class PeopleAsks extends StatefulWidget {
  const PeopleAsks({
    required this.app,
    required this.space,
    required this.view,
    required this.lens,
    this.first = const [],
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final LedgerView view;
  final LedgerLens lens;
  final List<Widget> first;

  @override
  State<PeopleAsks> createState() => _PeopleAsksState();
}

class _PeopleAsksState extends State<PeopleAsks> {
  String? _open;
  bool _busy = false;

  BillPeople get _people => widget.app.people.of(widget.view, widget.space);

  void _toggle(String what) =>
      setState(() => _open = _open == what ? null : what);

  Future<void> _do(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } on ApiFailure catch (failure) {
      if (mounted) showFtToast(context, failure.message);
    } catch (_) {
      if (mounted) showFtToast(context, '没有改成，请再试一次');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _write(List<LedgerEntity> bills, Payer payer) => _do(
    () => widget.app.ledger.saveBatch(widget.space, [
      for (final bill in bills) payerWrite(bill, payer),
    ]),
  );

  Future<void> _answer(String book, bool yes) => _do(() async {
    await widget.app.people.act((source) => source.setMine(book, proxy: yes));
    if (mounted) setState(() => _open = null);
  });

  String _title(LedgerEntity bill) =>
      BillLine.present(widget.view, bill, widget.app.preferences.value).title;

  /// 只有一种钱时才有合计。
  String? _sum(List<LedgerEntity> bills) {
    final all = [for (final b in bills) Money.fromJson(b.payload['money'])];
    if ({for (final money in all) money.currency}.length != 1 ||
        {for (final b in bills) b.brief.billType}.length != 1) {
      return null;
    }
    return MoneyFormat.plain(
      widget.app.preferences.value,
      Money(
        all.first.currency,
        all.first.currencyScale,
        all.fold(BigInt.zero, (sum, money) => sum + money.minor),
      ),
    );
  }

  String _by(BillPeople people, List<LedgerEntity> bills) => {
    for (final bill in bills)
      people.user(people.of(bill)?.recordedBy, bill.scopeId),
  }.join('、');

  Widget _claimed(BillPeople people, List<LedgerEntity> bills) => FtAsk(
    key: const Key('home-claimed'),
    text: '${bills.length} 笔记成你付的',
    value: _sum(bills),
    open: _open == 'mine',
    onTap: () => _toggle('mine'),
    children: [
      for (final bill in bills)
        FtAskRow(
          key: ValueKey('claimed-${bill.id}'),
          title: _title(bill),
          detail: [
            '${_by(people, [bill])}记',
            _day(bill.brief.day!),
            if (widget.lens.one == null)
              ?widget.view.find('book', bill.scopeId)?.name,
          ].join('，'),
          warning: people.amended(bill) ? '金额改过，看看对不对' : null,
          amount: MoneyFormat.listed(
            widget.app.preferences.value,
            Money.fromJson(bill.payload['money']),
            bill.brief.billType,
            bookCurrency: widget.lens.currency,
          ),
          answers: [
            FtAnswer(
              '没错',
              key: ValueKey('claimed-yes-${bill.id}'),
              onPressed: _busy
                  ? null
                  : () => _write([bill], Payer.member(people.me)),
            ),
            FtAnswer(
              bill.brief.billType == 'expense' ? '不是我付的' : '不是我收的',
              key: ValueKey('claimed-no-${bill.id}'),
              onPressed: _busy
                  ? null
                  : () => _write([bill], const Payer.unknown()),
            ),
          ],
        ),
      Row(
        children: [
          Expanded(
            child: Text(
              '不点也行，账照样算',
              style: FlowText.caption.copyWith(color: context.ft.ink2),
            ),
          ),
          FtTextAction(
            '都没错',
            key: const Key('claimed-all'),
            onPressed: _busy
                ? null
                : () => _write(bills, Payer.member(people.me)),
          ),
        ],
      ),
    ],
  );

  Widget _first(BillPeople people, String book, List<LedgerEntity> bills) {
    final t = context.ft, name = widget.view.find('book', book)?.name ?? '';
    final few = bills.take(3).map(_title).join('、');
    return FtAsk(
      key: ValueKey('home-proxy-$book'),
      text: '${_by(people, bills)}替你记了 ${bills.length} 笔',
      value: _sum(bills),
      open: _open == book,
      onTap: () => _toggle(book),
      children: [
        Text(
          '${_by(people, bills)}在「$name」里记了你付的钱：'
          '$few${bills.length > 3 ? '等 ${bills.length} 笔' : ''}。'
          '要算进你的花销吗？',
          style: FlowText.bodySmall.copyWith(color: t.ink, height: 1.5),
        ),
        const SizedBox(height: FlowSpace.x3),
        Wrap(
          spacing: FlowSpace.x2,
          runSpacing: FlowSpace.x2,
          children: [
            FtAnswer(
              '以后都算',
              key: ValueKey('proxy-yes-$book'),
              onPressed: _busy ? null : () => _answer(book, true),
            ),
            FtAnswer(
              '先不算',
              key: ValueKey('proxy-no-$book'),
              onPressed: _busy ? null : () => _answer(book, false),
            ),
          ],
        ),
        const SizedBox(height: FlowSpace.x3),
        Text(
          '不算的话，账还在「$name」里，只是不进你自己的合计。以后能在“一起记的人”里改。',
          style: FlowText.caption.copyWith(color: t.ink2),
        ),
      ],
    );
  }

  static String _day(String day) {
    final date = businessDate(day);
    return '${date.month}月${date.day}日';
  }

  @override
  Widget build(BuildContext context) {
    final people = _people;
    final books = <String, List<LedgerEntity>>{};
    for (final bill in people.claims) {
      if (widget.lens.covers(bill)) {
        books.putIfAbsent(bill.scopeId, () => []).add(bill);
      }
    }
    String consent(String book) =>
        people.book(book)?.member(people.me)?.consent ?? 'none';
    final claimed = [
      for (final MapEntry(:key, :value) in books.entries)
        if (consent(key) == 'on') ...value,
    ]..sort(latestFirst);
    final asks = [
      ...widget.first,
      if (claimed.isNotEmpty) _claimed(people, claimed),
      for (final MapEntry(:key, :value) in books.entries)
        if (consent(key) == 'none') _first(people, key, value),
    ];
    return asks.isEmpty ? const SizedBox.shrink() : FtAsks(children: asks);
  }
}
