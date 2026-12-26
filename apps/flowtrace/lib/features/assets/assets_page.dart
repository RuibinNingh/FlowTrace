import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/assets/asset_config_repository.dart';
import '../../data/assets/asset_config_store.dart';
import '../../data/assets/asset_days.dart';
import '../../data/assets/asset_repository.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/sync/sync_engine.dart';
import '../../domain/assets/asset_catalog.dart';
import '../../domain/assets/asset_config.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import '../currencies/currencies_page.dart';
import '../entry/entry_route.dart';
import '../shared/bill_line.dart';
import '../transactions/bill_detail_page.dart';
import 'account_editor.dart';
import 'asset_groups_page.dart';
import 'asset_account_page.dart';
import 'asset_history_page.dart';
import 'credit_calendar_page.dart';

/// 「资产」：钱的多少随日子走。拖到哪天，各账户就回到哪天的余额。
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

  /// 正在看的那个账户，null 是全部。
  String? _account;

  /// 拖到的那天，null 是现在。
  String? _on;
  bool get _amounts => !widget.app.preferences.value.hideAmounts;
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
    _refreshing = true;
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
        showFtToast(context, '分组、币种和手动汇率都已更新。');
      }
    } catch (_) {
      if (mounted && _current) {
        showFtToast(context, '没能更新分组和汇率，本机内容都还在。联网登录后再试。');
      }
    } finally {
      _refreshing = false;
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
    final selected = books.length == 1
        ? books.single.id
        : await showFtSheet<String>(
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
                            leading: FtGlyph.of(
                              book.name,
                              size: FtGlyphSize.small,
                            ),
                            title: book.name,
                            onTap: () => Navigator.pop(context, book.id),
                          ),
                      ],
                    ),
            ),
          );
    if (!mounted || !_current || selected == null) return;
    await openEntry(
      context,
      app: widget.app,
      space: widget.space,
      bookId: selected,
      initialType: type,
      initialAccountId: account.id,
    );
  }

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

  Future<void> _push(Widget page) => Navigator.push<void>(
    context,
    MaterialPageRoute<void>(builder: (_) => page),
  );

  Future<void> _open(String value) async {
    if (!_current) return;
    switch (value) {
      case 'hidden':
        setState(() => _hidden = !_hidden);
      case 'archived':
        setState(() => _archived = !_archived);
      case 'refresh':
        await _refresh();
      case 'history':
        await _push(AssetHistoryPage(app: widget.app, space: widget.space));
      case 'groups':
        await _push(AssetGroupsPage(app: widget.app, space: widget.space));
      default:
        await _push(CurrenciesPage(app: widget.app, space: widget.space));
    }
  }

  // ---------------------------------------------------------------- 文案

  /// 不带正负号；和合计的币种不同时写明代码。
  String _abs(Money? money, String base) {
    if (!_amounts) return '••••';
    if (money == null) return '待核对';
    final text = widget.app.preferences.value.formatMoney(
      Money(money.currency, money.currencyScale, money.minor.abs()),
    );
    return money.currency == base ? text : '${money.currency} $text';
  }

  String _signed(Money? money, String base) =>
      '${_amounts && money != null && money.minor.isNegative ? '−' : ''}${_abs(money, base)}';

  double _yuan(Money? money) => !_amounts || money == null
      ? 0
      : money.minor.abs().toDouble() / math.pow(10, money.currencyScale);

  String _day(String day) {
    final d = businessDate(day);
    return '${d.month}月${d.day}日';
  }

  static bool _owes(LedgerEntity account) =>
      {'credit_card', 'loan_payable'}.contains(account.payload['kind']);

  /// 欠着的账户，小字说什么时候还。
  String _debt(LedgerEntity account, Money? balance) {
    if (balance != null && !balance.minor.isNegative) return '已经还清';
    final credit = account.payload['credit'];
    if (credit is Map) {
      if (credit['due_mode'] == 'fixed_day' && credit['due_day'] != null) {
        return '每月 ${credit['due_day']} 日还款';
      }
      if (credit['due_mode'] == 'days_after' && credit['due_days'] != null) {
        return '出账后 ${credit['due_days']} 天内还';
      }
    }
    return account.payload['kind'] == 'credit_card' ? '还没设还款日' : '';
  }

  /// 有备注写备注，没有写分类。
  String _title(LedgerView view, LedgerEntity bill) =>
      BillLine.present(view, bill, widget.app.preferences.value).title;

  /// 动过这些账户的账单，新的在前，只到 [day] 为止。
  List<LedgerEntity> _touched(
    LedgerView view,
    Iterable<LedgerEntity> accounts,
    String? day,
  ) {
    final seen = <String>{};
    return [
      for (final account in accounts)
        for (final move
            in view.movements[account.id]?.list ?? const <LedgerMovement>[])
          if ((day == null || move.day.compareTo(day) <= 0) &&
              seen.add(move.billId))
            if (view.find('bill', move.billId) case final bill?)
              if (!bill.deleted) bill,
    ]..sort(latestFirst);
  }

  Widget _line(LedgerView view, LedgerEntity bill, String base) => BillLine(
    key: ValueKey('asset-bill-${bill.id}'),
    view: view,
    bill: bill,
    preferences: widget.app.preferences.value,
    currency: base,
    people: widget.app.people.of(view, widget.space),
    onTap: () => _push(
      BillDetailPage(app: widget.app, space: widget.space, entityId: bill.id),
    ),
  );

  // ---------------------------------------------------------------- 页面

  List<Widget> _actions() => [
    IconButton(
      key: const Key('asset-toggle-amounts'),
      tooltip: _amounts ? '隐藏金额' : '显示金额',
      onPressed: _toggleAmounts,
      icon: Icon(
        _amounts ? Icons.visibility_outlined : Icons.visibility_off_outlined,
        size: 20,
      ),
    ),
    FtMenuButton<String>(
      tooltip: '资产设置',
      icon: const Icon(Icons.more_horiz_rounded),
      onSelected: _open,
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'history', child: Text('按日期核对资产')),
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
  ];

  Widget _plainPage(LocalAssetSnapshot? data, List<Widget> children) =>
      FtTopPage(
        listKey: const Key('assets-list'),
        actions: _actions(),
        title: '资产',
        children: children,
      );

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) => !_current
        ? const FtTopPage(
            title: '资产',
            children: [FtEmpty(title: '已切换到其他账号', message: '请回到当前账本查看资产。')],
          )
        : StreamBuilder<LocalAssetSnapshot>(
            stream: _stream,
            builder: (context, snapshot) {
              final data = snapshot.data;
              if (snapshot.hasError) {
                return _plainPage(null, const [
                  FtEmpty(title: '资产暂时读不出来', message: '请稍后再打开这一页。'),
                ]);
              }
              if (data == null) return _plainPage(null, const []);
              return _content(data);
            },
          ),
  );

  Widget _content(LocalAssetSnapshot data) {
    final view = data.ledger, base = data.preferences.baseCurrency;
    final visible = [
      for (final account in data.accounts)
        if ((_hidden || account.payload['hidden'] != true) &&
            (_archived || !account.effectiveArchived))
          account,
    ];
    final canAdd = view.canCreate('account', widget.space.userId);
    if (visible.isEmpty) {
      return _plainPage(data, [
        FtEmpty(
          title: data.accounts.isEmpty ? '还没有账户' : '没有要显示的账户',
          message: data.accounts.isEmpty
              ? '加上银行卡、现金或信用卡，记账时就能选。'
              : '已隐藏或已归档的账户可以在右上角“⋯”里显示。',
          action: data.accounts.isEmpty && canAdd ? '加个账户' : null,
          actionKey: const Key('new-account'),
          onAction: () => _edit(data),
        ),
      ]);
    }
    final one = visible.where((account) => account.id == _account).firstOrNull;
    final days = data.days;
    // Something to draw: every day up to today, without a gap.
    final line = one == null ? days.totals : days.account(one.id) ?? const [];
    final from = AssetDays.runFrom(line);
    final last = line.length - 1;
    final drawn = _amounts && last - from >= 1;
    final picked = _on == null ? -1 : days.days.indexOf(_on!);
    final at = !drawn || picked < from ? last : picked;
    final today = !drawn || at == last;
    final day = drawn && !today ? days.days[at] : null;

    Money? balanceOf(LedgerEntity account) {
      final now = view.balances[account.id]?.value;
      if (day == null || now == null) return now;
      final then = days.account(account.id)?[at];
      return then == null ? null : Money(now.currency, now.currencyScale, then);
    }

    final net = data.totals.net;
    final Money? value;
    if (one != null) {
      value = balanceOf(one);
    } else if (day != null && net != null) {
      value = Money(net.currency, net.currencyScale, line[at]!);
    } else {
      value = net;
    }
    Money like(BigInt minor) =>
        Money(value!.currency, value.currencyScale, minor);
    final negative = value != null && value.minor.isNegative;
    final touched = _touched(view, one == null ? visible : [one], day);

    final String lead, text;
    if (day != null) {
      lead = '${_day(day)}${negative ? '，欠' : ''}';
      final moved = at > from ? line[at]! - line[at - 1]! : BigInt.zero;
      final why = touched
          .where((bill) => bill.brief.day == day)
          .fold<LedgerEntity?>(null, (most, bill) {
            BigInt of(LedgerEntity bill) =>
                Money.fromJson(bill.payload['money']).minor;
            return most == null || of(bill) > of(most) ? bill : most;
          });
      text = moved == BigInt.zero
          ? '那天没有动'
          : '那天${moved > BigInt.zero ? '多了' : '少了'} ${_abs(like(moved), base)}${why == null ? '' : '，${_title(view, why)}'}';
    } else {
      lead = one == null
          ? negative
                ? '一共欠'
                : '一共有'
          : negative
          ? '欠'
          : '有';
      if (!_amounts) {
        text = '金额已隐藏';
      } else if (value == null) {
        text = one == null ? '有账户的余额或汇率还没确认' : '同步完成后会自动更新';
      } else if (one != null && _owes(one)) {
        text = _debt(one, value);
      } else if (drawn) {
        final since = line[last]! - line[from]!;
        final start = _day(days.days[from]);
        text = since == BigInt.zero
            ? '和$start一样'
            : '比$start${since > BigInt.zero ? '多' : '少'} ${_abs(like(since), base)}';
      } else {
        text = one != null
            ? assetKindNames[one.payload['kind']] ?? ''
            : '${visible.length} 个账户';
      }
    }
    final ticks = <int, String>{};
    if (drawn) {
      for (var i = from; i <= last; i++) {
        final d = businessDate(days.days[i]);
        if (d.day == 1) ticks[i - from] = '${d.month}月';
      }
    }
    String describe(int i) =>
        '${_day(days.days[from + i])} ${_signed(like(line[from + i]!), base)}';
    final code = value == null || value.currency == 'CNY'
        ? null
        : value.currency;
    return FtTopPage(
      listKey: const Key('assets-list'),
      title: '资产',
      actions: _actions(),
      id: one?.id,
      figure: FtTopFigure(
        valueKey: const Key('asset-net'),
        lead: lead,
        value: !_amounts
            ? '••••'
            : value == null
            ? '待核对'
            : _abs(value, value.currency),
        unit: _amounts ? code : null,
        text: text,
        turn: one?.id ?? 'all',
      ),
      picture: !drawn
          ? null
          : FtWave(
              key: const Key('asset-wave'),
              values: [
                for (var i = from; i <= last; i++) _yuanAt(like(line[i]!)),
              ],
              at: at - from,
              label: '回到哪一天，左右键按天看',
              describe: describe,
              ticks: ticks,
              onAt: (i) => setState(
                () => _on = from + i == last ? null : days.days[from + i],
              ),
            ),
      options: FtOptions<String>(
        key: const Key('asset-accounts'),
        options: [
          const FtOption('', '全部'),
          for (final account in visible) FtOption(account.id, account.name),
        ],
        selected: one?.id ?? '',
        onSelected: (id) => setState(() => _account = id.isEmpty ? null : id),
      ),
      slivers: one == null
          ? [
              SliverList.list(
                children: _all(data, visible, touched, day, balanceOf, canAdd),
              ),
            ]
          : _single(data, one, touched, base),
    );
  }

  /// 画图用的数，带正负。
  static double _yuanAt(Money money) =>
      money.minor.toDouble() / math.pow(10, money.currencyScale);

  // ---------------------------------------------------------------- 全部

  List<Widget> _all(
    LocalAssetSnapshot data,
    List<LedgerEntity> visible,
    List<LedgerEntity> touched,
    String? day,
    Money? Function(LedgerEntity) balanceOf,
    bool canAdd,
  ) {
    final view = data.ledger, base = data.preferences.baseCurrency;
    // Not opened yet on that day.
    final open = [
      for (final account in visible)
        if (day == null ||
            ((account.payload['opening_date'] as String?) ?? '').compareTo(
                  day,
                ) <=
                0)
          account,
    ];
    final named = {for (final group in data.groups) group.id};
    final sections = <(String, List<LedgerEntity>)>[
      for (final group in data.groups)
        (
          group.name,
          [
            for (final a in open)
              if (a.payload['group_id'] == group.id) a,
          ],
        ),
    ];
    final rest = [
      for (final a in open)
        if (!named.contains(a.payload['group_id'])) a,
    ];
    BigInt size(LedgerEntity a) => balanceOf(a)?.minor ?? BigInt.zero;
    final hold = [
      for (final a in rest)
        if (!_owes(a) && a.payload['kind'] != 'loan_receivable') a,
    ];
    // Sorting by size would give hidden amounts away.
    if (_amounts) hold.sort((a, b) => size(b).compareTo(size(a)));
    final owe = [
      for (final a in rest)
        if (_owes(a)) a,
    ];
    sections
      ..add(('手里的', hold))
      ..add((
        '借给别人的',
        [
          for (final a in rest)
            if (a.payload['kind'] == 'loan_receivable') a,
        ],
      ))
      ..add(('要还的', owe));
    sections.removeWhere((section) => section.$2.isEmpty);

    final due = day != null
        ? <LedgerEntity>[]
        : ([
            for (final a in visible)
              if (a.payload['kind'] == 'credit_card' &&
                  size(a).isNegative &&
                  !a.effectiveArchived)
                a,
          ]..sort((a, b) => size(a).compareTo(size(b))));
    return [
      FtSplit(
        columns: [
          [
            for (final (title, accounts) in sections)
              FtBlock(
                title,
                key: ValueKey('asset-group-$title'),
                note: _sum(accounts, balanceOf, base),
                children: [
                  for (final account in accounts)
                    _accountLine(view, account, balanceOf(account), day, base),
                ],
              ),
            if (day == null && (canAdd || due.isNotEmpty))
              FtDoing(
                children: [
                  if (canAdd)
                    FtButton.quiet(
                      '加个账户',
                      key: const Key('new-account'),
                      onPressed: () => _edit(data),
                    ),
                  if (due.isNotEmpty)
                    FtButton.quiet(
                      '还信用卡',
                      key: const Key('asset-repay'),
                      onPressed: () =>
                          _fund(data, due.first, 'credit_repayment'),
                    ),
                ],
              ),
            for (final note in _notes(data)) FtFoot(note),
          ],
          [
            FtBlock(
              day == null ? '最近动过' : '${_day(day)}和之前',
              children: [
                if (touched.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      '还没有动过',
                      style: FlowText.bodySmall.copyWith(
                        color: context.ft.ink2,
                      ),
                    ),
                  ),
                BillDays(
                  bills: touched.take(12).toList(),
                  today: data.days.today,
                  line: (bill) => _line(view, bill, base),
                ),
              ],
            ),
          ],
        ],
      ),
    ];
  }

  List<String> _notes(LocalAssetSnapshot data) => [
    if (!data.totals.available && data.accounts.length > 1)
      '有账户的余额还没确认，或缺少当天的汇率，暂时算不出合计。每个账户的余额照常显示。',
    if (!data.configurationConfirmed &&
        data.accounts.any(
          (a) =>
              data.ledger.balances[a.id]?.value?.currency !=
              data.preferences.baseCurrency,
        ))
      '外币没有确认汇率时不算进合计。联网后可以更新汇率设置。',
    for (final quote in data.totals.usedRates.values)
      '${quote.fromCurrency} → ${quote.toCurrency}  ${quote.rate}（${quote.effectiveDate}）',
    '账户只属于你自己，共享账本的成员看不到余额。',
  ];

  /// 同一币种时写合计；混合币种或有余额未确认时不写。
  String? _sum(
    List<LedgerEntity> accounts,
    Money? Function(LedgerEntity) balanceOf,
    String base,
  ) {
    if (accounts.length < 2) return null;
    final balances = [for (final a in accounts) balanceOf(a)];
    if (balances.any((b) => b == null)) return null;
    final first = balances.first!;
    if (balances.any((b) => b!.currency != first.currency)) return null;
    final sum = balances.fold(BigInt.zero, (s, b) => s + b!.minor);
    final money = Money(first.currency, first.currencyScale, sum);
    return accounts.every(_owes) ? _abs(money, base) : _signed(money, base);
  }

  Widget _accountLine(
    LedgerView view,
    LedgerEntity account,
    Money? balance,
    String? day,
    String base,
  ) {
    final owes = _owes(account);
    final latest = _touched(view, [account], day).firstOrNull;
    final note = [
      if (account.payload['hidden'] == true) '已隐藏',
      if (account.effectiveArchived) '已归档',
      if (account.payload['include_in_net_assets'] == false) '不计入合计',
      if (owes && day == null && _amounts)
        _debt(account, balance)
      else if (latest != null)
        '${_day(latest.brief.day!)} ${_title(view, latest)}',
    ].where((part) => part.isNotEmpty).join('，');
    return FtLine(
      key: ValueKey('asset-account-${account.id}'),
      title: account.name,
      note: note,
      amount: owes && (balance == null || balance.minor <= BigInt.zero)
          ? _abs(balance, base)
          : _signed(balance, base),
      // A balance is many bills: it takes more to look heavy.
      yuan: _yuan(balance) / 6,
      onTap: () => setState(() => _account = account.id),
    );
  }

  // ---------------------------------------------------------------- 一个账户

  List<Widget> _single(
    LocalAssetSnapshot data,
    LedgerEntity account,
    List<LedgerEntity> touched,
    String base,
  ) {
    final kind = account.payload['kind'];
    Widget fund(String label, String type) => FtButton.quiet(
      label,
      key: ValueKey('asset-$type'),
      onPressed: () => _fund(data, account, type),
    );
    final currency =
        data.ledger.balances[account.id]?.value?.currency ??
        Money.fromJson(account.payload['opening']).currency;
    final days = BillDays.group(touched);
    return [
      SliverToBoxAdapter(
        child: FtDoing(
          children: [
            if (account.canEdit && !account.effectiveArchived) ...[
              ...switch (kind) {
                'credit_card' => [
                  fund('还款', 'credit_repayment'),
                  fund('记一笔', 'expense'),
                ],
                'loan_receivable' => [
                  fund('借出', 'loan_lend'),
                  fund('收回', 'loan_collect'),
                ],
                'loan_payable' => [
                  fund('借入', 'loan_borrow'),
                  fund('偿还', 'loan_repay'),
                ],
                _ => [fund('转到别的账户', 'transfer'), fund('记一笔', 'expense')],
              },
              fund('改余额', 'balance_adjustment'),
            ],
            if (account.canEdit)
              FtButton.quiet(
                '编辑账户',
                key: const Key('edit-account'),
                onPressed: () => _edit(data, account),
              ),
            if (kind == 'credit_card')
              FtButton.quiet(
                '账期',
                key: const Key('asset-credit-calendar'),
                onPressed: () => _push(
                  CreditCalendarPage(
                    app: widget.app,
                    space: widget.space,
                    accountId: account.id,
                  ),
                ),
              ),
            FtButton.quiet(
              '对账',
              key: const Key('asset-account-details'),
              onPressed: () => _push(
                AssetAccountPage(
                  app: widget.app,
                  space: widget.space,
                  accountId: account.id,
                ),
              ),
            ),
          ],
        ),
      ),
      if (touched.isEmpty)
        const SliverToBoxAdapter(
          child: FtEmpty(title: '还没有动过', message: '用这个账户记的每一笔都会列在这里。'),
        ),
      SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: FlowSpace.page(context)),
        sliver: SliverList.builder(
          itemCount: days.length,
          itemBuilder: (context, i) => FlowSide(
            0,
            child: BillDays.block(
              days[i].$1,
              [
                for (final bill in days[i].$2)
                  _line(data.ledger, bill, currency),
              ],
              today: data.days.today,
              divider: i < days.length - 1,
            ),
          ),
        ),
      ),
    ];
  }
}

/// 弹层里的一句说明（身份切换后替代原内容）。
class _SheetNote extends StatelessWidget {
  const _SheetNote(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => FtPad(
    top: FlowSpace.x3,
    bottom: FlowSpace.x3,
    child: Text(text, style: FlowText.body.copyWith(color: context.ft.ink2)),
  );
}
