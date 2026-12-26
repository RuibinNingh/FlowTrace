import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/people/people_models.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/search/bill_search.dart';
import '../../ui/ui.dart';
import '../shared/bill_line.dart';
import '../shared/money_format.dart';
import 'people_shell.dart';

/// 记一件来往的事，或者改 [favor]。只有“什么事”必须写。
class FavorBoard extends StatefulWidget {
  const FavorBoard({
    required this.person,
    required this.view,
    required this.preferences,
    required this.today,
    required this.currency,
    required this.busy,
    required this.onSave,
    this.favor,
    this.onRemove,
    this.onOpen,
    super.key,
  });
  final MyPerson person;
  final LedgerView view;
  final AppPreferences preferences;
  final String today, currency;
  final bool busy;
  final Favor? favor;
  final ValueChanged<Favor> onSave;
  final VoidCallback? onRemove;

  /// 去看挂着的那笔账。
  final ValueChanged<LedgerEntity>? onOpen;

  @override
  State<FavorBoard> createState() => _FavorBoardState();
}

class _FavorBoardState extends State<FavorBoard> {
  late final _what = TextEditingController(text: widget.favor?.what);
  late final _amount = TextEditingController(
    text: widget.favor?.amount?.display(),
  );
  late bool _they = widget.favor?.theyHelped ?? true;
  late String _day = widget.favor?.day ?? widget.today;
  late String? _bill = widget.favor?.bill;
  late final _id = widget.favor?.id ?? const Uuid().v4();
  String? _wrong;

  String get _currency => widget.favor?.amount?.currency ?? widget.currency;

  LedgerEntity? get _hung =>
      widget.view.bills.where((bill) => bill.id == _bill).firstOrNull;

  @override
  void dispose() {
    _what.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _date() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: businessDate(_day),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked != null && mounted) {
      setState(() => _day = isoBusinessDate(picked));
    }
  }

  Future<void> _hang() async {
    final bill = await showFtSheet<LedgerEntity>(
      context,
      title: '挂一笔账',
      scrollable: false,
      builder: (_) =>
          _BillList(view: widget.view, preferences: widget.preferences),
    );
    if (bill == null || !mounted) return;
    setState(() {
      _bill = bill.id;
      if (_what.text.trim().isEmpty) {
        _what.text = BillLine.present(
          widget.view,
          bill,
          widget.preferences,
        ).title;
        _they = bill.brief.billType != 'expense';
        _day = bill.brief.day!;
      }
    });
  }

  void _save() {
    final what = _what.text.trim(), typed = _amount.text.trim();
    if (what.isEmpty) return;
    Money? amount;
    if (typed.isNotEmpty) {
      try {
        amount = parseDisplay(typed, _currency, currencyScales[_currency]!);
      } on DomainError {
        amount = null;
      }
      if (amount == null || amount.minor <= BigInt.zero) {
        setState(() => _wrong = '金额没写对。没有金额就空着。');
        return;
      }
    }
    widget.onSave(
      Favor(
        id: _id,
        person: widget.person.id,
        theyHelped: _they,
        what: what,
        day: _day,
        amount: amount,
        bill: _bill,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.person.name, hung = _hung;
    const gap = SizedBox(height: FlowSpace.x2);
    return FtBoard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: FtSegmented<bool>(
              key: const Key('favor-who'),
              segments: [(true, '$name帮我'), (false, '我帮$name')],
              selected: _they,
              ground: context.ft.surface2,
              onChanged: (they) => setState(() => _they = they),
            ),
          ),
          gap,
          FtInputCell(
            label: '什么事',
            hint: '例如：帮忙搬家',
            controller: _what,
            fieldKey: const Key('favor-what'),
            maxLength: 200,
            autofocus: widget.favor == null,
            onChanged: (_) => setState(() {}),
            onSubmit: _save,
          ),
          gap,
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: FtCell(
                  key: const Key('favor-day'),
                  label: '哪天',
                  value: dayWords(_day, widget.today),
                  onTap: _date,
                ),
              ),
              const SizedBox(width: FlowSpace.x2),
              Expanded(
                child: FtInputCell(
                  label: _currency == 'CNY' ? '金额，可以不写' : '$_currency 金额，可以不写',
                  controller: _amount,
                  fieldKey: const Key('favor-amount'),
                  number: true,
                  onChanged: (_) => setState(() => _wrong = null),
                  onSubmit: _save,
                ),
              ),
            ],
          ),
          gap,
          FtCell(
            key: const Key('favor-bill'),
            label: '挂一笔账，例如红包、随礼',
            value: _bill == null
                ? null
                : hung == null
                ? '那笔账已经看不到了'
                : BillLine.present(widget.view, hung, widget.preferences).title,
            empty: '没挂',
            trailing: _bill == null
                ? null
                : FtTextAction(
                    '不挂了',
                    key: const Key('favor-unhang'),
                    onPressed: () => setState(() => _bill = null),
                  ),
            onTap: _hang,
          ),
          if (_wrong != null)
            Padding(
              padding: const EdgeInsets.only(top: FlowSpace.x2),
              child: Text(
                _wrong!,
                style: FlowText.caption.copyWith(color: context.ft.danger),
              ),
            ),
          FtDoing(
            children: [
              FtButton.quiet(
                widget.favor == null ? '记下' : '改好',
                key: const Key('favor-save'),
                busy: widget.busy,
                onPressed: widget.busy || _what.text.trim().isEmpty
                    ? null
                    : _save,
              ),
              if (hung != null && widget.onOpen != null)
                FtButton.text(
                  '看这笔账',
                  key: const Key('favor-open'),
                  onPressed: () => widget.onOpen!(hung),
                ),
              if (widget.onRemove != null)
                FtButton.danger(
                  '删掉',
                  key: const Key('favor-remove'),
                  onPressed: widget.busy ? null : widget.onRemove,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 从最近的账里挑一笔；打字能找。
class _BillList extends StatefulWidget {
  const _BillList({required this.view, required this.preferences});
  final LedgerView view;
  final AppPreferences preferences;
  @override
  State<_BillList> createState() => _BillListState();
}

class _BillListState extends State<_BillList> {
  static const _most = 60;
  final _text = TextEditingController();
  late final _all = [
    for (final bill in widget.view.bills)
      if (bill.brief.day != null &&
          const {'income', 'expense'}.contains(bill.brief.billType))
        bill,
  ]..sort(latestFirst);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool _has(LedgerEntity bill, List<String> words) {
    if (words.isEmpty) return true;
    final text = foldSearchText(
      '${BillLine.present(widget.view, bill, widget.preferences).title}\n'
      '${bill.payload['note'] ?? ''}\n'
      '${Money.fromJson(bill.payload['money']).display()}',
    );
    return words.every(text.contains);
  }

  @override
  Widget build(BuildContext context) {
    final words = [
      for (final word in splitSearchText(_text.text)) foldSearchText(word),
    ];
    final shown = _all.where((bill) => _has(bill, words)).take(_most).toList();
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FtPad(
            child: FtInputCell(
              label: '找一笔',
              hint: '红包、名字或金额',
              controller: _text,
              fieldKey: const Key('hang-find'),
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: FlowSpace.x7),
              children: [
                if (shown.isEmpty) const FtEmpty(title: '没有找到'),
                for (final bill in shown)
                  FtPad(
                    child: BillLine(
                      key: ValueKey('hang-${bill.id}'),
                      view: widget.view,
                      bill: bill,
                      preferences: widget.preferences,
                      currency: 'CNY',
                      place: dayWords(
                        bill.brief.day!,
                        isoBusinessDate(DateTime.now()),
                      ),
                      onTap: () => Navigator.pop(context, bill),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 一件事的金额：自己写了的用写的，没写而挂着账的用那笔账的。
String favorAmount(Favor favor, LedgerEntity? bill, AppPreferences prefs) {
  final money =
      favor.amount ??
      (bill == null ? null : Money.fromJson(bill.payload['money']));
  return money == null ? '' : MoneyFormat.plain(prefs, money);
}
