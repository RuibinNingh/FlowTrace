import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/assets/asset_read_repository.dart';
import '../../data/ledger/ledger_models.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/search/note_text.dart';
import '../transactions/bill_detail_page.dart';
import 'asset_history_page.dart';
import '../../ui/ui.dart';
import 'asset_read_view.dart';
import 'credit_calendar_page.dart';

class AssetAccountPage extends StatefulWidget {
  const AssetAccountPage({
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
  State<AssetAccountPage> createState() => _AssetAccountPageState();
}

class _AssetAccountPageState extends State<AssetAccountPage> {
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
  int _offset = 0;
  bool get _current =>
      widget.app.space?.id == widget.space.id && !widget.app.switchingSpace;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) => Scaffold(
      appBar: const FtTopBar(title: '账户明细'),
      body: !_current
          ? const FtEmpty(title: '已切换到其他账号', message: '请返回后重新打开。')
          : StreamBuilder<LedgerView>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const FtEmpty(title: '账户暂时读不出来', message: '请返回后再试一次。');
                }
                final view = snapshot.data;
                if (view == null) return const SizedBox.shrink();
                final account = view.find('account', widget.accountId);
                if (account == null || account.deleted) {
                  return const FtEmpty(title: '找不到这个账户', message: '它可能已经被删除。');
                }
                final opening = Money.fromJson(account.payload['opening']);
                final t = context.ft;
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
                            key: const Key('asset-account-name'),
                            style: FlowText.leadSmall.copyWith(color: t.ink),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: FlowSpace.x4),
                    Text(
                      '本机原币余额 ${_money(view.balances[account.id]?.value)}',
                      key: const Key('asset-account-local-balance'),
                      style: FlowText.amount.copyWith(color: t.ink),
                    ),
                    Text(
                      '期初 ${_money(opening)} · 启用日期 ${account.payload['opening_date'] ?? '未记录'}',
                      style: FlowText.captionSmall.copyWith(color: t.ink2),
                    ),
                    if (account.pending)
                      Text(
                        '这个账户有还没同步的修改，下面的明细暂时不包含它们。',
                        style: FlowText.captionSmall.copyWith(color: t.ink2),
                      ),
                    const SizedBox(height: FlowSpace.x4),
                    Wrap(
                      spacing: FlowSpace.x2,
                      runSpacing: FlowSpace.x2,
                      children: [
                        FtButton.quiet(
                          '资产趋势',
                          key: const Key('asset-account-history'),
                          icon: Icons.show_chart_rounded,
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute<void>(
                              builder: (_) => AssetHistoryPage(
                                app: widget.app,
                                space: widget.space,
                                scopeId: account.scopeId,
                                initialDate: _date,
                              ),
                            ),
                          ),
                        ),
                        if (account.payload['kind'] == 'credit_card')
                          FtButton.quiet(
                            '信用卡账期',
                            key: const Key('asset-account-credit'),
                            icon: Icons.credit_card_rounded,
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => CreditCalendarPage(
                                  app: widget.app,
                                  space: widget.space,
                                  accountId: account.id,
                                  initialDate: _date,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: FlowSpace.x2),
                    AssetDateRange(
                      start: _start,
                      endExclusive: _end,
                      onChanged: (start, end) {
                        if (_current) {
                          setState(() {
                            _start = start;
                            _end = end;
                            _offset = 0;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    AssetReadView(
                      app: widget.app,
                      space: widget.space,
                      repository: _repository,
                      query: AssetReadQuery.entries(
                        scopeId: account.scopeId,
                        accountId: account.id,
                        startDate: _start,
                        endDateExclusive: _end,
                        offset: _offset,
                      ),
                      builder: (context, result) {
                        final entries = result.data as AssetAccountEntries;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FtKeyValues([
                              FtKeyValue(
                                '期初',
                                _money(entries.openingBalance),
                                key: const Key('asset-entry-opening'),
                              ),
                              FtKeyValue(
                                '期末',
                                _money(entries.closingBalance),
                                key: const Key('asset-entry-closing'),
                              ),
                            ]),
                            for (final issue in entries.issues)
                              Text(
                                assetReadIssue(issue),
                                style: FlowText.captionSmall.copyWith(
                                  color: t.ink2,
                                ),
                              ),
                            const SizedBox(height: FlowSpace.x3),
                            Text(
                              '共 ${entries.totalCount} 笔 · 第 ${entries.offset + 1}–${entries.offset + entries.entries.length} 笔',
                              style: FlowText.captionSmall.copyWith(
                                color: t.ink2,
                              ),
                            ),
                            if (entries.entries.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: FlowSpace.x4,
                                ),
                                child: Text(
                                  '这段时间没有已同步的明细。',
                                  style: FlowText.caption.copyWith(
                                    color: t.ink2,
                                  ),
                                ),
                              ),
                            for (final entry in entries.entries)
                              _entry(view, entry),
                            const SizedBox(height: FlowSpace.x3),
                            Wrap(
                              spacing: FlowSpace.x2,
                              children: [
                                FtButton.quiet(
                                  '上一页',
                                  key: const Key('asset-entries-previous'),
                                  onPressed: _offset == 0
                                      ? null
                                      : () => setState(
                                          () => _offset =
                                              (_offset - entries.limit).clamp(
                                                0,
                                                50000,
                                              ),
                                        ),
                                ),
                                FtButton.quiet(
                                  '下一页',
                                  key: const Key('asset-entries-next'),
                                  onPressed: !entries.hasNext
                                      ? null
                                      : () => setState(
                                          () =>
                                              _offset += entries.entries.length,
                                        ),
                                ),
                              ],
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

  Widget _entry(LedgerView view, AssetEntry entry) {
    final bill = entry.billId == null ? null : view.find('bill', entry.billId!);
    final canOpen =
        entry.detailAvailable &&
        bill != null &&
        !bill.deleted &&
        bill.scopeId == entry.bookId;
    final category = entry.categoryId == null
        ? null
        : view.find('category', entry.categoryId!);
    final tags = [
      for (final id in entry.tagIds) view.find('tag', id)?.name ?? '标签待同步',
    ];
    final open = !canOpen
        ? null
        : () => Navigator.push(
            context,
            MaterialPageRoute<void>(
              builder: (_) => BillDetailPage(
                app: widget.app,
                space: widget.space,
                entityId: entry.billId!,
              ),
            ),
          );
    final money = entry.money;
    return FtLedgerRow(
      key: Key('asset-entry-${entry.id}'),
      leading: entry.detailAvailable
          ? FtGlyph.of(
              category?.name ?? '·',
              glyph: category?.payload['glyph'] as String?,
            )
          : const FtGlyph('', icon: Icons.lock_outline_rounded),
      title:
          '${entry.businessDate} · ${entry.component == 'fee' ? '手续费' : category?.name ?? '本金'}',
      subtitle: entry.detailAvailable
          ? [
              if (noteLine(entry.note!).isNotEmpty) noteLine(entry.note!),
              if (tags.isNotEmpty) tags.join('、'),
              if (!canOpen) '同步后可打开账单',
            ].join(' · ')
          : '原账本当前不可访问，仅保留本人分录金额和业务日期。',
      trailing: FtAmount(
        _money(money),
        tone: money.minor.isNegative ? FtTone.expense : FtTone.neutral,
      ),
      onTap: open,
    );
  }
}
