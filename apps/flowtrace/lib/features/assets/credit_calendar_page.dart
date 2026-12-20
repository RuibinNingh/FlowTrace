import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/assets/asset_read_repository.dart';
import '../../data/ledger/ledger_models.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import 'asset_read_view.dart';

class CreditCalendarPage extends StatefulWidget {
  const CreditCalendarPage({
    required this.app,
    required this.space,
    required this.accountId,
    this.initialDate,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final String accountId;
  final DateTime? initialDate;
  @override
  State<CreditCalendarPage> createState() => _CreditCalendarPageState();
}

class _CreditCalendarPageState extends State<CreditCalendarPage> {
  String _money(Money? value) =>
      assetMoney(value, widget.app.preferences.value);
  late final _repository = assetReads(widget.app);
  late final _stream = widget.app.ledger.watch(
    widget.space,
    query: const LedgerQuery(includeArchived: true),
  );
  late final _date = widget.initialDate ?? DateTime.now();
  late String _start = isoBusinessDate(DateTime.utc(_date.year, _date.month));
  late String _end = isoBusinessDate(DateTime.utc(_date.year, _date.month + 1));
  bool get _current =>
      widget.app.space?.id == widget.space.id && !widget.app.switchingSpace;
  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) => Scaffold(
      appBar: const FtTopBar(title: '信用卡账期'),
      body: !_current
          ? const FtEmpty(title: '已切换到其他账号', message: '请返回后重新打开。')
          : StreamBuilder<LedgerView>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const FtEmpty(
                    title: '信用卡暂时读不出来',
                    message: '请返回后再试一次。',
                  );
                }
                final view = snapshot.data;
                if (view == null) return const SizedBox.shrink();
                final account = view.find('account', widget.accountId);
                if (account == null ||
                    account.deleted ||
                    account.payload['kind'] != 'credit_card') {
                  return const FtEmpty(
                    title: '这个账户没有信用卡账期',
                    message: '只有信用卡账户才有出账日和还款日。',
                  );
                }
                final t = context.ft;
                final small = FlowText.captionSmall.copyWith(
                  color: t.ink2,
                  fontFeatures: FlowText.tabular,
                );
                Widget line(String text, {Key? key, bool strong = false}) =>
                    Text(
                      text,
                      key: key,
                      style: strong
                          ? FlowText.amount.copyWith(color: t.ink)
                          : small,
                    );
                return ListView(
                  padding: ftPagePadding(context, top: 4, bottom: 32),
                  children: [
                    Row(
                      children: [
                        FtGlyph.of(account.name, size: FtGlyphSize.large),
                        const SizedBox(width: FlowSpace.x3),
                        Expanded(
                          child: Text(
                            account.name,
                            style: FlowText.leadSmall.copyWith(color: t.ink),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: FlowSpace.x3),
                    Text(
                      '按已同步的账单、你设的出账日和还款日推算，先还最早的欠款。免息天数只是日期差，请以银行账单为准。',
                      style: FlowText.caption.copyWith(color: t.ink2),
                    ),
                    const SizedBox(height: FlowSpace.x3),
                    AssetDateRange(
                      start: _start,
                      endExclusive: _end,
                      onChanged: (start, end) {
                        if (_current) {
                          setState(() {
                            _start = start;
                            _end = end;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    AssetReadView(
                      app: widget.app,
                      space: widget.space,
                      repository: _repository,
                      query: AssetReadQuery.creditCalendar(
                        scopeId: account.scopeId,
                        accountId: account.id,
                        startDate: _start,
                        endDateExclusive: _end,
                      ),
                      builder: (context, result) {
                        final calendar = result.data as AssetCreditCalendar;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: FlowSpace.x2,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  line(
                                    '服务器已同步总欠款 ${_money(calendar.totalDebt)}',
                                    key: const Key('credit-total-debt'),
                                    strong: true,
                                  ),
                                  const SizedBox(height: FlowSpace.x1),
                                  Wrap(
                                    spacing: FlowSpace.x4,
                                    children: [
                                      line(
                                        '溢缴 ${_money(calendar.overpayment)}',
                                      ),
                                      line(
                                        '可用额度 ${_money(calendar.availableCredit)}',
                                      ),
                                      line('超额 ${_money(calendar.overLimit)}'),
                                      line(
                                        '期初未归属账期欠款 ${_money(calendar.openingCarry)}',
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            if (!calendar.repaymentAvailable)
                              line('有的账期资料不全，算不出完整的应还金额。'),
                            for (final issue in calendar.issues)
                              line(assetReadIssue(issue)),
                            if (calendar.cycles.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: FlowSpace.x4,
                                ),
                                child: line('这段时间没有出账日。检查信用卡的出账日设置，或换一个日期范围。'),
                              ),
                            for (final cycle in calendar.cycles)
                              Container(
                                key: Key('credit-cycle-${cycle.statementDate}'),
                                padding: const EdgeInsets.symmetric(
                                  vertical: FlowSpace.x3,
                                ),
                                decoration: BoxDecoration(
                                  border: Border(
                                    top: BorderSide(color: t.line),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '出账日 ${cycle.statementDate}',
                                      style: FlowText.section.copyWith(
                                        color: t.ink,
                                        fontFeatures: FlowText.tabular,
                                      ),
                                    ),
                                    line(
                                      '账期 ${cycle.startDate} 至 ${isoBusinessDate(businessDate(cycle.endDateExclusive).subtract(const Duration(days: 1)))} · 还款日 ${cycle.dueDate}',
                                    ),
                                    const SizedBox(height: FlowSpace.x1),
                                    line(
                                      '出账时应还 ${_money(cycle.statementDue)}',
                                      strong: true,
                                    ),
                                    line('期间消费 ${_money(cycle.charges)}'),
                                    line(
                                      '服务器已同步剩余应还 ${_money(cycle.remainingDue)}',
                                    ),
                                    line(
                                      '所配日历免息日数 ${cycle.minInterestFreeDays}–${cycle.maxInterestFreeDays} 天',
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                );
              },
            ),
    ),
  );
}
