import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_lens.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/people/bill_people.dart';
import '../../data/people/people_models.dart';
import '../../ui/ui.dart';
import '../shared/account_guard.dart';
import '../shared/bill_line.dart';
import '../shared/money_format.dart';
import 'people_shell.dart';

/// 退出一本账：哪些跟我走、放进哪里，还是一笔勾销。
class LeavePage extends StatelessWidget {
  const LeavePage({
    required this.app,
    required this.bookId,
    required this.clock,
    super.key,
  });
  final AppController app;
  final String bookId;
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context) => AccountGuard(
    app: app,
    title: '退出',
    builder: (_) => leaveView(
      app: app,
      space: app.identity!.accountSpace!,
      bookId: bookId,
      clock: clock,
    ),
  );
}

@visibleForTesting
Widget leaveView({
  required AppController app,
  required DataSpace space,
  required String bookId,
  required DateTime Function() clock,
}) => _Leave(app: app, space: space, bookId: bookId, clock: clock);

class _Leave extends StatefulWidget {
  const _Leave({
    required this.app,
    required this.space,
    required this.bookId,
    required this.clock,
  });
  final AppController app;
  final DataSpace space;
  final String bookId;
  final DateTime Function() clock;
  @override
  State<_Leave> createState() => _LeaveState();
}

class _LeaveState extends State<_Leave> with PeopleDoing {
  final _password = TextEditingController();
  bool _wipe = false;

  /// 放进哪本已有的账本；为 null 时新建一本同名的。
  String? _target;

  /// 同一次退出反复点，也只会新建一本。
  final _fresh = const Uuid().v4();
  LeavePreview? _preview;
  String? _error, _into;
  bool _started = false, _finished = false;
  Timer? _poll;

  AppController get _app => widget.app;

  @override
  void initState() {
    super.initState();
    _app.people.addListener(_check);
    unawaited(_count());
  }

  @override
  void dispose() {
    _app.people.removeListener(_check);
    _poll?.cancel();
    _password.dispose();
    super.dispose();
  }

  /// 有几笔归我由服务器说了算。先把没传上去的传掉，不然会数少。
  Future<void> _count() async {
    setState(() => _error = null);
    try {
      if (_app.canSync) await _app.autoSync.syncNow();
      final next = await _app.people.source!.leaving(widget.bookId);
      if (mounted) setState(() => _preview = next);
    } catch (error) {
      if (mounted) setState(() => _error = peopleFailure(error));
    }
  }

  PeopleDeparture? get _running => _app.people
      .book(widget.bookId)
      ?.departures
      .where((gone) => gone.userId == widget.space.userId && !gone.done)
      .firstOrNull;

  /// 搬完以后，这本账就不在我的名单里了。
  void _check() {
    if (!mounted || _finished) return;
    if (_running != null) {
      _started = true;
      _poll ??= Timer.periodic(
        const Duration(seconds: 2),
        (_) => unawaited(_app.people.refresh()),
      );
      setState(() {});
      return;
    }
    final info = _app.people.info;
    if (_started && info != null && !info.books.containsKey(widget.bookId)) {
      unawaited(_done());
    }
  }

  Future<void> _done() async {
    _finished = true;
    _poll?.cancel();
    try {
      await _app.identity?.loadOverview();
    } catch (_) {
      // The next sync brings the list up to date.
    }
    unawaited(_app.autoSync.syncNow());
    if (!mounted) return;
    showFtToast(
      context,
      _wipe
          ? '勾销了，账户余额没变'
          : _into == null
          ? '退出了，你的账都带回来了'
          : '退出了，你的账都在「$_into」里',
    );
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _go(LedgerEntity book, List<LedgerEntity> homes) async {
    final target = homes.where((one) => one.id == _target).firstOrNull;
    final LeaveChoice choice = _wipe
        ? LeaveWipe(_password.text)
        : target != null
        ? LeaveReturn(target.id, name: target.name)
        : LeaveReturn(_fresh, name: book.name, create: true);
    _into = _wipe ? null : target?.name ?? book.name;
    await perform(() async {
      // What was written a moment ago has to go along too.
      if (_app.canSync) await _app.autoSync.syncNow();
      await _app.people.act((source) => source.leave(widget.bookId, choice));
      _password.clear();
      _started = true;
    });
    _check();
  }

  // ---------------------------------------------------------------- 页面

  @override
  Widget build(BuildContext context) =>
      PeopleReader(app: _app, space: widget.space, title: '退出', builder: _page);

  Widget _page(BuildContext context, PeopleSeen seen) {
    final (:view, :people, reading: _) = seen;
    final book = view.books.where((one) => one.id == widget.bookId).firstOrNull;
    final running = _started || _running != null;
    if (book == null || !people.shared(widget.bookId)) {
      return FtTopPage(
        title: '退出',
        children: [
          FtEmpty(
            title: running
                ? '正在收尾'
                : book == null
                ? '这本账已经不在这里了'
                : '不用退出',
            message: running
                ? '马上就好。'
                : book == null
                ? null
                : '只有你一个人的账本，不要了可以直接删掉。',
          ),
        ],
      );
    }
    final prefs = _app.preferences.value;
    final lens = LedgerLens.single(view, book);
    final today = todayIn(book, widget.clock());
    final all = [
      for (final bill in view.bills)
        if (bill.scopeId == book.id) bill,
    ];
    final out = [
      for (final bill in all)
        if (goesWithMe(people, bill)) bill,
    ]..sort(latestFirst);
    final going = {for (final bill in out) bill.id};
    final stay = [
      for (final bill in all)
        if (!going.contains(bill.id)) bill,
    ];
    BigInt spent(List<LedgerEntity> bills) => bills
        .where((bill) => bill.brief.billType == 'expense')
        .map((bill) => Money.fromJson(bill.payload['money']))
        .where((money) => money.currency == lens.currency)
        .fold(BigInt.zero, (sum, money) => sum + money.minor);
    final counted = _preview?.totals
        .where((one) => one.type == 'expense')
        .where((one) => one.money.currency == lens.currency)
        .fold(BigInt.zero, (sum, one) => sum + one.money.minor);
    final mine = counted ?? spent(out), theirs = spent(stay);
    final count = _preview?.count ?? out.length;
    final group = [
      for (final member in people.inside(book.id))
        if (member.userId != people.me) people.user(member.userId, book.id),
    ].join('、');
    String money(BigInt minor) =>
        MoneyFormat.plain(prefs, Money(lens.currency, lens.scale, minor));
    final hide = prefs.hideAmounts;
    double weight(BigInt minor) => hide ? 1 : minor.toDouble();

    final band = FtBand(
      selected: null,
      onSelected: null,
      parts: [
        if (count > 0)
          FtBandPart(
            'out',
            _wipe ? '勾销' : '跟你走',
            weight(mine > BigInt.zero ? mine : BigInt.one),
            fill: _wipe ? FtFill.hatched : FtFill.solid,
            says: '${_wipe ? '勾销' : '跟你走'} ${money(mine)}',
          ),
        if (stay.isNotEmpty)
          FtBandPart(
            'stay',
            '留给$group',
            weight(theirs > BigInt.zero ? theirs : BigInt.one),
            fill: FtFill.soft,
            says: '留给$group ${money(theirs)}',
          ),
      ],
    );
    if (running) {
      final n = _running?.count ?? count;
      return FtTopPage(
        title: '退出「${book.name}」',
        figure: FtTopFigure(
          lead: _wipe ? '正在勾销' : '正在搬',
          value: '$n',
          unit: '笔',
          text: '可以先去看别的，好了账本会自己收起来',
        ),
        picture: band,
        children: const [
          Padding(
            padding: EdgeInsets.symmetric(vertical: FlowSpace.x8),
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      );
    }

    final homes = [
      for (final one in view.books)
        if (one.id != book.id &&
            !people.shared(one.id) &&
            people.book(one.id) != null &&
            one.canEdit &&
            !one.effectiveArchived &&
            one.payload['currency'] == book.payload['currency'])
          one,
    ];
    final other = out.where((bill) {
      final payer = people.payer(bill);
      return BillPeople.pays(bill) && payer?.member == null;
    }).length;
    final kept = stay.where((bill) {
      final who = people.of(bill), member = who?.payer?.member;
      return who?.recordedBy == people.me &&
          member != null &&
          member != people.me;
    }).length;
    final refunds = stay
        .where(
          (bill) =>
              const {'refund', 'reimbursement'}.contains(bill.brief.billType) &&
              (bill.payload['allocations'] as List? ?? const []).any(
                (one) => one is Map && going.contains(one['source_bill_id']),
              ),
        )
        .length;
    final ready =
        _preview != null && !busy && (!_wipe || _password.text.isNotEmpty);
    return FtTopPage(
      title: '退出「${book.name}」',
      listKey: const Key('leave-page'),
      figure: FtTopFigure(
        valueKey: const Key('leave-total'),
        lead: '归你的',
        value: money(mine),
        text: '$count 笔，${_wipe ? '会从你这里删掉' : '会跟你走'}',
        turn: _wipe,
      ),
      picture: band,
      bottom: FtActionBar(
        button: Row(
          children: [
            Expanded(
              child: FtButton.quiet(
                '不退出',
                key: const Key('leave-stop'),
                expand: true,
                onPressed: busy ? null : () => Navigator.pop(context),
              ),
            ),
            const SizedBox(width: FlowSpace.x3),
            Expanded(
              child: FtButton(
                _wipe ? '勾销并退出' : '退出',
                key: const Key('leave-go'),
                kind: _wipe ? FtButtonKind.danger : FtButtonKind.primary,
                expand: true,
                busy: busy,
                onPressed: ready ? () => _go(book, homes) : null,
              ),
            ),
          ],
        ),
      ),
      children: [
        if (_error != null)
          FtBanner(
            danger: true,
            message: _error!,
            action: '再试一次',
            onAction: _count,
          ),
        FtSplit(
          columns: [
            [
              FtBlock(
                '你的账怎么办',
                children: [
                  FtWay(
                    key: const Key('leave-back'),
                    title: '回到我的账本',
                    note: '你的花销和账户余额都不变',
                    selected: !_wipe,
                    onTap: () => setState(() {
                      _wipe = false;
                      _password.clear();
                    }),
                    child: Wrap(
                      spacing: FlowSpace.x2,
                      runSpacing: FlowSpace.x2,
                      children: [
                        FtChoice(
                          '新建一本“${book.name}”',
                          key: const Key('leave-new'),
                          selected: _target == null,
                          onTap: () => setState(() => _target = null),
                        ),
                        for (final one in homes)
                          FtChoice(
                            one.name,
                            key: ValueKey('leave-to-${one.id}'),
                            selected: _target == one.id,
                            onTap: () => setState(() => _target = one.id),
                          ),
                      ],
                    ),
                  ),
                  FtWay(
                    key: const Key('leave-wipe'),
                    title: '一笔勾销',
                    note: '从你这里删掉，不能找回。账户余额不变',
                    selected: _wipe,
                    onTap: () => setState(() => _wipe = true),
                    child: FtInputCell(
                      label: '登录密码',
                      helper: '勾销前再确认一次',
                      controller: _password,
                      fieldKey: const Key('leave-password'),
                      obscure: true,
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
              if (other > 0)
                PeopleSay(
                  '里面有 $other 笔是人物付的，或者没写谁付的。是你记的，所以也归你'
                  '${_wipe ? '。' : '，搬过去后仍然不算你花的。'}',
                ),
              if (kept > 0) PeopleSay('你替别人记的 $kept 笔留在这里，照常算。'),
              if (refunds > 0) PeopleSay('有 $refunds 笔退款是别人收的，对应的那几笔按原价算。'),
            ],
            [
              FtBlock(
                '$group会看到',
                note: '一份快照，只能看，不算数',
                children: [
                  for (final bill in out.take(3))
                    FtBillLine(
                      title: BillLine.present(view, bill, prefs).title,
                      detail:
                          '${_app.people.profile?.name ?? '你'}的快照，'
                          '${dayWords(bill.brief.day!, today)}',
                      amount: MoneyFormat.listed(
                        prefs,
                        Money.fromJson(bill.payload['money']),
                        bill.brief.billType,
                        bookCurrency: lens.currency,
                      ),
                      hollow: true,
                    ),
                  PeopleSay(
                    out.isEmpty
                        ? '你没有归自己的账，不会留下快照。'
                        : '只留下现在这一刻的样子。以后你怎么改，$group都看不到。',
                  ),
                ],
              ),
            ],
          ],
        ),
      ],
    );
  }
}
