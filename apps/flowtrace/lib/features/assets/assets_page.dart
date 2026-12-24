import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/assets/asset_config_repository.dart';
import '../../data/assets/asset_config_store.dart';
import '../../data/assets/asset_repository.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/sync/sync_engine.dart';
import '../../domain/assets/asset_catalog.dart';
import '../../domain/assets/asset_config.dart';
import '../../ui/ui.dart';
import '../currencies/currencies_page.dart';
import '../entry/entry_page.dart';
import '../shared/money_format.dart';
import 'account_editor.dart';
import 'asset_groups_page.dart';
import 'asset_account_page.dart';
import 'asset_history_page.dart';

/// 「资产」：净资产大数字，账户按分组列出（每组写合计）。
///
/// 作为底栏主页时没有返回按钮；从记一笔“管理账户”推入时自动带返回。
class AssetsPage extends StatefulWidget {
  const AssetsPage({required this.app, required this.space, super.key});
  final AppController app;
  final DataSpace space;
  @override
  State<AssetsPage> createState() => _AssetsPageState();
}

class _AssetsPageState extends State<AssetsPage> {
  late final _config = AssetConfigStore(widget.app.repository);
  late final _assets = AssetRepository(widget.app.ledger, _config);
  late final _stream = _assets.watch(
    widget.space,
    valuationDate: DateTime.now().toIso8601String().substring(0, 10),
  );
  bool _hidden = false, _archived = false, _refreshing = false;
  bool get _amounts => !widget.app.preferences.value.hideAmounts;
  String? _message;
  bool get _current =>
      widget.app.space?.id == widget.space.id && !widget.app.switchingSpace;
  AssetConfigRepository get _configuration => AssetConfigRepository(
    _config,
    refreshPermissions: (lease) async {
      await widget.app.syncEngine.refreshScopes(lease);
    },
  );

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _message = null;
    });
    try {
      final identity = widget.app.identity;
      if (identity == null || !_current) {
        throw const DomainError('identity_changed');
      }
      final captured = SyncLease.capture(identity);
      final lease = SyncLease(
        space: captured.space,
        clientId: captured.clientId,
        epoch: captured.epoch,
        supportsGroupPull: captured.supportsGroupPull,
        request: captured.request,
        isCurrent: () => _current && captured.isCurrent(),
      );
      for (final section in AssetConfigSection.values) {
        await _configuration.refresh(lease, section);
      }
      if (mounted && _current) {
        setState(() => _message = '分组、币种和手动汇率都已更新。');
      }
    } catch (_) {
      if (mounted && _current) {
        setState(() => _message = '没能更新分组和汇率，本机内容都还在。联网登录后再试。');
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _edit(LocalAssetSnapshot snapshot, [LedgerEntity? entity]) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => AccountEditor(
          app: widget.app,
          space: widget.space,
          groups: snapshot.groups,
          preferredCurrencies: snapshot.preferences.enabledCodes,
          entity: entity,
        ),
      );

  Future<void> _fund(
    LocalAssetSnapshot snapshot,
    LedgerEntity account,
    String type,
  ) async {
    final books = snapshot.ledger.books
        .where(
          (book) =>
              snapshot.ledger.canCreate('bill', book.id) &&
              !book.effectiveArchived,
        )
        .toList();
    if (books.isEmpty) {
      showFtToast(context, '先建一个可以记账的账本。');
      return;
    }
    final selected = await showFtSheet<String>(
      context,
      title: '记到哪个账本',
      builder: (context) => AnimatedBuilder(
        animation: widget.app,
        builder: (context, _) => !_current
            ? const _SheetNote('已切换到其他账号，请关闭这个窗口。')
            : Column(
                children: [
                  for (final book in books)
                    FtPickItem(
                      leading: FtGlyph.of(book.name, size: FtGlyphSize.small),
                      title: book.name,
                      onTap: () => Navigator.pop(context, book.id),
                    ),
                ],
              ),
      ),
    );
    if (!mounted || !_current || selected == null) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => EntryPage(
          app: widget.app,
          space: widget.space,
          bookId: selected,
          initialType: type,
          initialAccountId: account.id,
        ),
      ),
    );
  }

  /// 账户余额：带币种代码，避免多币种账户混淆。
  String _money(Money? money) => !_amounts
      ? '••••'
      : money == null
      ? '暂不可用'
      : '${money.currency} ${MoneyFormat.plain(widget.app.preferences.value, money)}';

  String _plain(Money? money) => money == null
      ? '—'
      : MoneyFormat.plain(widget.app.preferences.value, money);

  Future<void> _toggleAmounts() async {
    try {
      if (!widget.app.preferences.ready) {
        await widget.app.preferences.initialize();
      }
      await widget.app.preferences.update(
        widget.app.preferences.value.copyWith(hideAmounts: _amounts),
      );
    } catch (_) {
      if (mounted && _current) {
        showFtToast(context, '金额显示设置没有保存，请再试一次。');
      }
    }
  }

  Future<void> _open(String value) async {
    if (!_current) return;
    switch (value) {
      case 'hidden':
        setState(() => _hidden = !_hidden);
      case 'archived':
        setState(() => _archived = !_archived);
      case 'refresh':
        await _refresh();
      default:
        await Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => value == 'history'
                ? AssetHistoryPage(app: widget.app, space: widget.space)
                : value == 'groups'
                ? AssetGroupsPage(app: widget.app, space: widget.space)
                : CurrenciesPage(app: widget.app, space: widget.space),
          ),
        );
    }
  }

  PreferredSizeWidget _topBar(LocalAssetSnapshot? data) => FtTopBar(
    title: '资产',
    actions: [
      IconButton(
        key: const Key('asset-toggle-amounts'),
        tooltip: _amounts ? '隐藏金额' : '显示金额',
        onPressed: _toggleAmounts,
        icon: Icon(
          _amounts ? Icons.visibility_outlined : Icons.visibility_off_outlined,
          size: 20,
        ),
      ),
      IconButton(
        key: const Key('new-account'),
        tooltip: '添加账户',
        onPressed:
            data != null &&
                _current &&
                data.ledger.canCreate('account', widget.space.userId)
            ? () => _edit(data)
            : null,
        icon: const Icon(Icons.add_rounded),
      ),
      FtMenuButton<String>(
        tooltip: '资产设置',
        icon: const Icon(Icons.more_horiz_rounded),
        onSelected: _open,
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'history', child: Text('资产趋势')),
          const PopupMenuItem(value: 'groups', child: Text('账户分组')),
          const PopupMenuItem(value: 'currencies', child: Text('币种与手动汇率')),
          PopupMenuItem(
            value: 'hidden',
            child: Text(_hidden ? '收起已隐藏账户' : '显示已隐藏账户'),
          ),
          PopupMenuItem(
            value: 'archived',
            child: Text(_archived ? '收起已归档账户' : '显示已归档账户'),
          ),
          const PopupMenuItem(value: 'refresh', child: Text('联网更新分组和汇率')),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) => !_current
        ? Scaffold(
            appBar: _topBar(null),
            body: const FtEmpty(title: '已切换到其他账号', message: '请回到当前账本查看资产。'),
          )
        : StreamBuilder<LocalAssetSnapshot>(
            stream: _stream,
            builder: (context, snapshot) {
              final data = snapshot.data;
              final Widget body;
              if (snapshot.hasError) {
                body = const FtEmpty(title: '资产暂时读不出来', message: '请稍后再打开这一页。');
              } else if (data == null) {
                body = const SizedBox.shrink();
              } else {
                body = ListView(
                  key: const Key('assets-list'),
                  padding: EdgeInsets.only(
                    bottom:
                        FlowSpace.x12 + MediaQuery.paddingOf(context).bottom,
                  ),
                  children: [
                    for (final child in _content(context, data))
                      FtReadable(child: child),
                  ],
                );
              }
              return Scaffold(appBar: _topBar(data), body: body);
            },
          ),
  );

  List<Widget> _content(BuildContext context, LocalAssetSnapshot data) {
    final t = context.ft;
    final totals = data.totals;
    final base = data.preferences.baseCurrency;
    final visible = data.accounts
        .where(
          (account) =>
              (_hidden || account.payload['hidden'] != true) &&
              (_archived || !account.effectiveArchived),
        )
        .toList();
    final notes = [
      if (!totals.available) '有账户的余额还没确认，或缺少当天的汇率，暂时算不出合计。每个账户的余额照常显示。',
      if (!data.configurationConfirmed) '外币没有确认汇率时不算进合计。联网后可以更新汇率设置。',
      for (final quote in totals.usedRates.values)
        '${quote.fromCurrency} → ${quote.toCurrency}  ${quote.rate}（${quote.effectiveDate}）',
    ];
    final optional = [
      if (totals.lent != null && totals.lent!.minor != BigInt.zero)
        FtKeyValue('借出', _amounts ? _plain(totals.lent) : '••••'),
      if (totals.borrowed != null && totals.borrowed!.minor != BigInt.zero)
        FtKeyValue('借入', _amounts ? _plain(totals.borrowed) : '••••'),
    ];
    return [
      FtHeroBlock(
        children: [
          const FtLabel('净资产'),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: FtHeroNumber(
              key: const Key('asset-net'),
              prefix: !_amounts || totals.net == null
                  ? null
                  : MoneyFormat.symbol(base),
              value: !_amounts
                  ? '••••'
                  : totals.net == null
                  ? '暂时算不出'
                  : _plain(totals.net),
              tone: totals.net == null ? FtTone.muted : FtTone.neutral,
            ),
          ),
          const SizedBox(height: FlowSpace.x4),
          FtKeyValues([
            FtKeyValue(
              '资产',
              _amounts ? _plain(totals.assets) : '••••',
              key: const Key('asset-total-assets'),
            ),
            FtKeyValue(
              '负债',
              _amounts ? _plain(totals.liabilities) : '••••',
              key: const Key('asset-total-liabilities'),
            ),
            ...optional,
          ]),
          for (final note in notes) ...[
            const SizedBox(height: FlowSpace.x2),
            Text(
              note,
              style: FlowText.captionSmall.copyWith(
                color: t.ink2,
                fontFeatures: FlowText.tabular,
              ),
            ),
          ],
        ],
      ),
      if (_message != null)
        FtBanner(
          message: _message!,
          onClose: () => setState(() => _message = null),
        ),
      if (_refreshing)
        Padding(
          padding: ftPagePadding(context, bottom: FlowSpace.x2),
          child: const LinearProgressIndicator(minHeight: 3),
        ),
      if (visible.isEmpty)
        FtEmpty(
          title: data.accounts.isEmpty ? '还没有账户' : '没有要显示的账户',
          message: data.accounts.isEmpty
              ? '加上银行卡、现金或信用卡，记账时就能选。'
              : '已隐藏或已归档的账户可以在右上角“⋯”里显示。',
          action:
              data.accounts.isEmpty &&
                  data.ledger.canCreate('account', widget.space.userId)
              ? '添加账户'
              : null,
          onAction: () => _edit(data),
        )
      else
        ..._groups(context, data, visible),
      Padding(
        padding: ftPagePadding(context, top: FlowSpace.x6),
        child: Text(
          '账户只属于你自己，共享账本的成员看不到余额。',
          style: FlowText.captionSmall.copyWith(color: t.ink2),
        ),
      ),
    ];
  }

  List<Widget> _groups(
    BuildContext context,
    LocalAssetSnapshot data,
    List<LedgerEntity> visible,
  ) {
    final named = {for (final group in data.groups) group.id: group.name};
    final sections = <String, List<LedgerEntity>>{};
    // User groups first (in their saved order), then the remaining accounts
    // by account type.
    for (final group in data.groups) {
      final members = visible
          .where((a) => a.payload['group_id'] == group.id)
          .toList();
      if (members.isNotEmpty) sections[group.name] = members;
    }
    for (final kind in [...assetKindNames.keys, null]) {
      final members = visible
          .where(
            (a) =>
                !named.containsKey(a.payload['group_id']) &&
                (kind == null
                    ? !assetKindNames.containsKey(a.payload['kind'])
                    : a.payload['kind'] == kind),
          )
          .toList();
      if (members.isEmpty) continue;
      final title = kind == null ? '其他账户' : assetKindNames[kind]!;
      sections.update(
        title,
        (list) => [...list, ...members],
        ifAbsent: () => members,
      );
    }
    return [
      for (final entry in sections.entries) ...[
        FtSectionHeader(
          entry.key,
          key: ValueKey('asset-group-${entry.key}'),
          caption: _groupTotal(data, entry.value),
        ),
        for (var i = 0; i < entry.value.length; i++)
          _accountRow(data, entry.value[i], last: i == entry.value.length - 1),
      ],
    ];
  }

  /// 同一币种时写合计；混合币种或有余额未确认时不写。
  String? _groupTotal(LocalAssetSnapshot data, List<LedgerEntity> accounts) {
    final balances = [
      for (final a in accounts) data.ledger.balances[a.id]?.value,
    ];
    if (balances.isEmpty || balances.any((b) => b == null)) return null;
    final currency = balances.first!.currency;
    if (balances.any((b) => b!.currency != currency)) return null;
    if (!_amounts) return '••••';
    final sum = balances.fold(BigInt.zero, (s, b) => s + b!.minor);
    return '${MoneyFormat.symbol(currency)}${_plain(Money(currency, balances.first!.currencyScale, sum))}';
  }

  Widget _accountRow(
    LocalAssetSnapshot data,
    LedgerEntity account, {
    bool last = false,
  }) {
    final t = context.ft;
    final balance = data.ledger.balances[account.id]?.value;
    final kind = account.payload['kind'];
    final owing = balance != null && balance.minor.isNegative;
    final subtitle = [
      if (account.payload['hidden'] == true) '已隐藏',
      if (account.effectiveArchived) '已归档',
      if (account.payload['include_in_net_assets'] == false) '不计入净资产',
      if (kind == 'credit_card' && owing) '本期待还',
    ].join(' · ');
    return FtLedgerRow(
      key: ValueKey('asset-account-${account.id}'),
      leading: FtGlyph.of(
        account.name,
        glyph: account.payload['glyph'] as String?,
      ),
      title: account.name,
      subtitle: subtitle.isEmpty ? null : subtitle,
      divider: !last,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FtAmount(
            _money(balance),
            tone: owing ? FtTone.expense : FtTone.neutral,
          ),
          if (account.canEdit)
            FtMenuButton<String>(
              tooltip: '${account.name}操作',
              icon: Icon(Icons.more_vert_rounded, size: 18, color: t.ink3),
              onSelected: (action) async {
                if (!_current) return;
                if (action == 'edit') {
                  await _edit(data, account);
                } else {
                  await _fund(data, account, action);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('编辑账户')),
                if (!account.effectiveArchived) ...[
                  const PopupMenuItem(
                    value: 'balance_adjustment',
                    child: Text('余额调账'),
                  ),
                  if ({'cash', 'bank', 'prepaid', 'investment'}.contains(kind))
                    const PopupMenuItem(value: 'transfer', child: Text('转账')),
                  if (kind == 'credit_card')
                    const PopupMenuItem(
                      value: 'credit_repayment',
                      child: Text('信用卡还款'),
                    ),
                  if (kind == 'loan_receivable') ...[
                    const PopupMenuItem(
                      value: 'loan_lend',
                      child: Text('借出本金'),
                    ),
                    const PopupMenuItem(
                      value: 'loan_collect',
                      child: Text('收回本金'),
                    ),
                  ],
                  if (kind == 'loan_payable') ...[
                    const PopupMenuItem(
                      value: 'loan_borrow',
                      child: Text('借入本金'),
                    ),
                    const PopupMenuItem(
                      value: 'loan_repay',
                      child: Text('偿还本金'),
                    ),
                  ],
                ],
              ],
            ),
        ],
      ),
      onTap: () => Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => AssetAccountPage(
            app: widget.app,
            space: widget.space,
            accountId: account.id,
          ),
        ),
      ),
    );
  }
}

/// 弹层里的一句说明（身份切换后替代原内容）。
class _SheetNote extends StatelessWidget {
  const _SheetNote(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: ftPagePadding(context, top: FlowSpace.x3, bottom: FlowSpace.x3),
    child: Text(text, style: FlowText.body.copyWith(color: context.ft.ink2)),
  );
}
