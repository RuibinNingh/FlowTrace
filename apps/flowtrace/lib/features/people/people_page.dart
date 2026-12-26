import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_lens.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_query.dart';
import '../../data/people/bill_people.dart';
import '../../data/people/book_shares.dart';
import '../../data/people/people_controller.dart';
import '../../data/people/people_models.dart';
import '../../data/people/people_source.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/attribution/attribution.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import '../home/pulse_view.dart';
import '../members/members_page.dart';
import '../search/search_page.dart';
import '../shared/account_guard.dart';
import '../shared/bill_line.dart';
import '../shared/category_sums.dart';
import '../shared/money_format.dart';
import 'join_page.dart';
import 'leave_page.dart';
import 'news_page.dart';
import 'people_shell.dart';
import 'snapshots_page.dart';

/// 打开「一起记的人」。服务器还没升级时仍是以前那一页。
Future<void> openPeople(BuildContext context, AppController app, String book) =>
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => app.people.has(PeopleFeature.people)
            ? PeoplePage(app: app, bookId: book)
            : MembersPage(app: app, bookId: book),
      ),
    );

/// 「一起记的人」：谁付了多少、等谁点头、邀请和退出。一次看一本账。
class PeoplePage extends StatelessWidget {
  const PeoplePage({
    required this.app,
    required this.bookId,
    this.clock,
    super.key,
  });
  final AppController app;
  final String bookId;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) => AccountGuard(
    app: app,
    title: '一起记的人',
    builder: (_) => _People(
      app: app,
      space: app.identity!.accountSpace!,
      bookId: bookId,
      clock: clock ?? DateTime.now,
    ),
  );
}

/// 不经过登录检查的那一页，供测试直接打开。
@visibleForTesting
Widget peopleView({
  required AppController app,
  required DataSpace space,
  required String bookId,
  required DateTime Function() clock,
}) => _People(app: app, space: space, bookId: bookId, clock: clock);

class _People extends StatefulWidget {
  const _People({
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
  State<_People> createState() => _PeopleState();
}

class _PeopleState extends State<_People> with PeopleDoing {
  static const _unsaid = 'unsaid';
  late String _book = widget.bookId;
  bool _month = false, _asking = false;

  /// 选中的人、[_unsaid]，或者 `gone:` 加退出记录的编号。
  String? _who;
  PeopleInvite? _made;
  List<OpenInvite> _open = const [];
  String? _askedFor;

  AppController get _app => widget.app;
  PeopleController get _source => _app.people;
  AppPreferences get _prefs => _app.preferences.value;
  bool get _equal => _source.has(PeopleFeature.equal);

  @override
  void initState() {
    super.initState();
    _source.addListener(_changed);
    unawaited(_loadInvites());
  }

  @override
  void dispose() {
    _source.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (_askedFor != '$_book ${_source.info?.version}') {
      unawaited(_loadInvites());
    }
  }

  /// 还没用掉的邀请要问服务器；问不到就不列，不影响别的。
  Future<void> _loadInvites() async {
    if (!_equal) return;
    final book = _book;
    _askedFor = '$book ${_source.info?.version}';
    List<OpenInvite> next;
    try {
      next = await _source.source!.invites(book);
    } catch (_) {
      next = const [];
    }
    if (mounted && book == _book) setState(() => _open = next);
  }

  Future<bool> _ask(
    Future<void> Function(PeopleSource source) work, {
    String? done,
  }) => perform(() => _source.act(work), done: done);

  void _look(String book) {
    if (book == _book) return;
    setState(() {
      _book = book;
      _who = null;
      _asking = false;
      _made = null;
      _open = const [];
    });
    unawaited(_loadInvites());
  }

  void _pick(Object? who) => setState(() => _who = who as String?);

  // ---------------------------------------------------------------- 动作

  Future<void> _startInvite() async {
    setState(() {
      _asking = true;
      _who = null;
    });
    if (_made != null) return;
    final book = _book;
    PeopleInvite? made;
    final ok = await _ask((source) async => made = await source.invite(book));
    if (!mounted || book != _book) return;
    setState(() {
      _made = made;
      if (!ok) _asking = false;
    });
    unawaited(_loadInvites());
  }

  Future<void> _kick(BillPeople people, PeopleMember member) async {
    final name = people.user(member.userId, _book);
    final rest = [
      for (final one in people.inside(_book))
        if (one.userId != people.me && one.userId != member.userId)
          people.user(one.userId, _book),
    ].join('或');
    final sure = await showFtConfirm(
      context,
      title: '请$name离开这本账？',
      message:
          '要$rest点头才算数，$name也看得到这个申请。'
          '离开时，归$name的账跟着$name走，这里留一份只能看的快照。',
      confirm: '提出来',
    );
    if (!sure || !mounted) return;
    final book = _book;
    if (await _ask(
          (source) => source.askToRemove(book, member.userId),
          done: '提出来了，等$rest点头',
        ) &&
        mounted) {
      setState(() => _who = null);
    }
  }

  Future<void> _answer(
    BillPeople people,
    PeopleRequest request, {
    required bool approve,
  }) async {
    final by = people.user(request.by, _book), book = _book;
    if (approve && request.removes) {
      final who = people.user(request.subject, _book);
      final sure = await showFtConfirm(
        context,
        title: '同意请$who离开？',
        message: '同意以后马上生效。归$who的账跟着$who走，这里留一份只能看的快照。',
        confirm: '同意',
      );
      if (!sure || !mounted) return;
    }
    final done = await _ask(
      (source) => source.answer(book, request.id, approve: approve),
      done: !approve
          ? '没同意，$by会看到'
          : request.removes
          ? '${people.user(request.subject, _book)}离开了'
          : '点头了，$by的邀请可以用了',
    );
    if (done && approve && request.removes) {
      unawaited(_app.autoSync.syncNow());
    }
  }

  Future<void> _claimAll(BillPeople people, List<LedgerEntity> bills) =>
      perform(() async {
        await _app.ledger.saveBatch(widget.space, [
          for (final bill in bills) payerWrite(bill, Payer.member(people.me)),
        ]);
        if (mounted) setState(() => _who = null);
      }, done: '${bills.length} 笔都记成你付的了');

  void _search(BookShare share, String today, LedgerEntity book) {
    final (from, end) = _span(book, today);
    Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SearchPage(
          app: _app,
          space: widget.space,
          clock: widget.clock,
          initialFilter: BillFilter(
            bookIds: {_book},
            types: const {'expense'},
            payerIds: {share.id!},
            fromDate: from,
            endDateExclusive: end,
          ),
        ),
      ),
    );
  }

  (String?, String?) _span(LedgerEntity book, String today) {
    if (!_month) return (null, null);
    return periodBounds(today, book.payload['month_start_day'] as int? ?? 1);
  }

  // ---------------------------------------------------------------- 一个人

  String _money(BigInt minor, LedgerLens lens) =>
      MoneyFormat.plain(_prefs, Money(lens.currency, lens.scale, minor));
  double _yuan(BigInt minor, LedgerLens lens) => _prefs.hideAmounts
      ? 0
      : minor.toDouble() / BigInt.from(10).pow(lens.scale).toDouble();

  String _name(BillPeople people, BookShare share) => share.id == null
      ? '没写谁付的'
      : people.payerName(
              share.person ? Payer.person(share.id!) : Payer.member(share.id!),
              _book,
            ) ??
            '没写谁付的';

  /// 选中一个人，下面只讲这个人。
  Widget _about(
    BillPeople people,
    LedgerLens lens,
    BookShare share,
    String today,
  ) {
    final view = lens.view, id = share.id;
    final member = share.person ? null : people.book(_book)?.member(id);
    final name = _name(people, share);
    Widget kinds() => Column(
      children: [
        for (final (category, minor) in share.top.take(4))
          FtLine(
            title: view.categoryName(category),
            amount: _money(minor, lens),
            yuan: _yuan(minor, lens),
          ),
      ],
    );
    final see = share.bills.isEmpty || id == null
        ? null
        : FtButton.quiet(
            '看这些账',
            key: ValueKey('people-see-$id'),
            onPressed: () => _search(share, today, lens.first),
          );
    if (id == null) {
      final own = [
        for (final bill in share.bills)
          if (BillPeople.pays(bill) &&
              people.of(bill)?.recordedBy == people.me &&
              people.reach(bill) == BillReach.all)
            bill,
      ];
      final latest = [...share.bills]..sort(latestFirst);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final bill in latest.take(6))
            FtLine(
              title: BillLine.present(view, bill, _prefs).title,
              note:
                  '${dayWords(bill.brief.day!, today)}，'
                  '${switch (people.of(bill)?.recordedBy) {
                    null => '不知道是谁记的',
                    final by when by == people.me => '我记的',
                    final by => '${people.user(by, _book)}记的',
                  }}',
              amount: MoneyFormat.plain(
                _prefs,
                Money.fromJson(bill.payload['money']),
              ),
            ),
          if (latest.length > 6)
            PeopleSay('还有 ${latest.length - 6} 笔，在流水里点开哪笔都能补上谁付的。'),
          if (own.isNotEmpty)
            FtDoing(
              children: [
                FtButton.quiet(
                  '我记的 ${own.length} 笔都是我付的',
                  key: const Key('people-claim-unsaid'),
                  onPressed: busy ? null : () => _claimAll(people, own),
                ),
              ],
            ),
        ],
      );
    }
    final waiting = share.person || id == people.me
        ? 0
        : share.bills.where(people.waits).length;
    final others = people.inside(_book).length;
    final here = member != null && member.inside && id != people.me;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        kinds(),
        if (share.person)
          PeopleSay(
            people.persons.any((person) => person.id == id)
                ? '$name是你建的人物，付的钱不算你花的。'
                      '别人看到的是“$name（${_source.profile?.name ?? '你'}的）”。'
                : '别人建的人物，不算到谁名下。',
          ),
        if (waiting > 0)
          PeopleSay('$name还没同意别人替记。这 $waiting 笔先算进这本账，不算到$name名下。'),
        if (here && !member.canEdit) PeopleSay('$name现在只能看，不能记。'),
        if (here && others < 3) PeopleSay('只有两个人，谁也移不走谁。不想一起记了，可以自己退出。'),
        FtDoing(
          children: [
            ?see,
            if (here && _equal && !member.canEdit)
              FtButton.quiet(
                '让$name一起记',
                key: ValueKey('people-let-$id'),
                onPressed: busy
                    ? null
                    : () => _ask(
                        (source) => source.letEdit(_book, id),
                        done: '$name现在也能记了',
                      ),
              ),
            if (here && _equal && others > 2)
              FtButton.danger(
                '请$name离开',
                key: ValueKey('people-kick-$id'),
                onPressed: busy ? null : () => _kick(people, member),
              ),
          ],
        ),
      ],
    );
  }

  Widget _row(
    BillPeople people,
    LedgerLens lens,
    BookShare share,
    String today,
    bool wide,
  ) {
    final id = share.id, open = _who == (id ?? _unsaid);
    final member = share.person ? null : people.book(_book)?.member(id);
    final waiting = share.person || id == null || id == people.me
        ? 0
        : share.bills.where(people.waits).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FtLine(
          key: ValueKey('people-${id ?? _unsaid}'),
          leading: faceOf(_app, id, person: share.person),
          title: _name(people, share),
          note: waiting > 0
              ? '$waiting 笔等同意'
              : id == null
              ? '${share.bills.length} 笔'
              : share.person
              ? '人物'
              : member != null && member.inside && !member.canEdit
              ? '只能看'
              : '',
          amount: _money(share.minor, lens),
          yuan: _yuan(share.minor, lens),
          expanded: open,
          onTap: () => _pick(open ? null : id ?? _unsaid),
        ),
        if (!wide)
          FtMore(
            open: open,
            // Under the name, not under the face.
            child: Padding(
              padding: const EdgeInsets.only(
                left: 28 + FlowSpace.x3,
                bottom: FlowSpace.x3,
              ),
              child: _about(people, lens, share, today),
            ),
          ),
      ],
    );
  }

  Widget _gone(
    BillPeople people,
    LedgerView view,
    PeopleDeparture gone,
    String today,
  ) {
    final open = _who == 'gone:${gone.id}';
    final name = people.user(gone.userId, _book).replaceFirst('（已退出）', '');
    final when = gone.finishedAt == null
        ? ''
        : '在${momentWords(gone.finishedAt!, today)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FtLine(
          key: ValueKey('people-gone-${gone.id}'),
          leading: faceOf(_app, gone.userId),
          title: name,
          note: gone.done ? '已退出，留下快照 ${gone.count} 笔' : '正在退出',
          amount: '',
          expanded: open,
          onTap: () => _pick(open ? null : 'gone:${gone.id}'),
        ),
        FtMore(
          open: open,
          child: Padding(
            padding: const EdgeInsets.only(
              left: 28 + FlowSpace.x3,
              bottom: FlowSpace.x3,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PeopleSay(
                  gone.done
                      ? '$name$when退出，归$name的账都带走了。快照只能看，不算进上面的合计。'
                      : '归$name的账正在搬走，搬完这里会留一份快照。',
                ),
                if (gone.done && gone.count > 0)
                  FtDoing(
                    children: [
                      FtButton.quiet(
                        '看这些快照',
                        key: ValueKey('people-snapshots-${gone.id}'),
                        onPressed: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SnapshotsPage(
                              app: _app,
                              space: widget.space,
                              bookId: _book,
                              departure: gone,
                              clock: widget.clock,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- 等点头

  Widget _request(BillPeople people, PeopleRequest request) {
    String name(String? id) => people.user(id, _book);
    final who = name(request.subject);
    final able = [
      for (final member in people.inside(_book))
        if (member.userId != request.by && member.userId != request.subject)
          member.userId,
    ];
    final mine = request.by == people.me, about = request.subject == people.me;
    final others = able.where((id) => id != people.me).map(name).join('或');
    return FtNotice(
      key: ValueKey('people-request-${request.id}'),
      leading: faceOf(_app, request.by),
      title: mine
          ? request.removes
                ? '你想请$who离开'
                : '你想请一个人加入'
          : request.removes
          ? '${name(request.by)}想请${about ? '你' : who}离开'
          : '${name(request.by)}想请一个人加入',
      detail: mine || about
          ? '等$others点头'
          : request.removes
          ? '$who也看得到这个申请'
          : '你点头后，邀请才能用',
      answers: [
        if (mine)
          FtAnswer(
            '收回',
            key: ValueKey('people-back-${request.id}'),
            onPressed: busy
                ? null
                : () async {
                    final done = await _ask(
                      (source) => source.withdraw(_book, request.id),
                      done: '收回了',
                    );
                    if (done && mounted && request.inviteId == _made?.id) {
                      setState(() {
                        _made = null;
                        _asking = false;
                      });
                    }
                  },
          )
        else if (!about) ...[
          FtAnswer(
            '同意',
            key: ValueKey('people-yes-${request.id}'),
            onPressed: busy
                ? null
                : () => _answer(people, request, approve: true),
          ),
          FtAnswer(
            '不同意',
            key: ValueKey('people-no-${request.id}'),
            onPressed: busy
                ? null
                : () => _answer(people, request, approve: false),
          ),
        ],
      ],
    );
  }

  /// 点过头、还没人用的邀请。
  Widget _unused(BillPeople people, OpenInvite invite, String today) =>
      FtNotice(
        key: ValueKey('people-invite-${invite.id}'),
        leading: faceOf(_app, invite.by),
        title: invite.by == people.me
            ? '你发的邀请还没人用'
            : '${people.user(invite.by, _book)}发的邀请还没人用',
        detail: '${momentWords(invite.expiresAt, today)}前有效',
        answers: [
          FtAnswer(
            '收回',
            key: ValueKey('people-revoke-${invite.id}'),
            onPressed: busy
                ? null
                : () async {
                    final done = await _ask(
                      (source) => source.withdrawInvite(_book, invite.id),
                      done: '收回了，这个邀请不能再用',
                    );
                    if (!done || !mounted) return;
                    setState(() {
                      if (_made?.id == invite.id) {
                        _made = null;
                        _asking = false;
                      }
                    });
                    await _loadInvites();
                  },
          ),
        ],
      );

  // ---------------------------------------------------------------- 邀请

  Widget _invite(BillPeople people) {
    final made = _made,
        others = [
          for (final member in people.inside(_book))
            if (member.userId != people.me) people.user(member.userId, _book),
        ];
    final after = others.isEmpty
        ? '对方要先有这个服务器的账号。加入后，这本账就是你们一起的。'
        : '对方要先有这个服务器的账号。等${others.join('或')}点头后，邀请才能用。';
    return FtBlock(
      '邀请一个人',
      note: made == null ? null : '只能用一次，7 天内有效',
      children: [
        if (made == null)
          PeopleSay('正在准备邀请…')
        else ...[
          FtSecret(
            label: '邀请链接',
            value: made.link,
            copied: '邀请链接已复制',
            valueKey: const Key('people-invite-link'),
            copyKey: const Key('people-invite-copy'),
          ),
          FtSecret(
            label: '也可以只发邀请码',
            value: made.code,
            copied: '邀请码已复制',
            valueKey: const Key('people-invite-code'),
          ),
          const SizedBox(height: FlowSpace.x4),
          Center(child: FtQr(made.link, says: '邀请链接的二维码')),
          const SizedBox(height: FlowSpace.x2),
          PeopleSay('$after关掉这一页就看不到这个链接了，可以再发一个。'),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------- 页面

  Widget _settings(BillPeople people) {
    final mine = people.book(_book)?.member(people.me);
    if (mine == null) return const SizedBox.shrink();
    return FtBlock(
      '我付的账',
      children: [
        FtSwitchItem(
          key: const Key('people-proxy'),
          title: '别人可以替我记账',
          subtitle: '记成我付的，直接算进我的花销',
          value: mine.consent == 'on',
          onChanged: busy
              ? null
              : (on) => _ask(
                  (source) => source.setMine(_book, proxy: on),
                  done: on ? '以后记成你付的，直接算进你的花销' : '以后记成你付的，要你看过才算',
                ),
        ),
        FtSwitchItem(
          key: const Key('people-open'),
          title: '大家都能改归我管的账',
          subtitle: '关着时，金额只有我能改',
          value: mine.openEdits,
          onChanged: busy
              ? null
              : (on) => _ask(
                  (source) => source.setMine(_book, openEdits: on),
                  done: on ? '大家都能改归你管的账了' : '归你管的账，金额只有你能改',
                ),
        ),
      ],
    );
  }

  Widget _history() => FtBlock(
    '这本账',
    children: [
      FtListItem(
        key: const Key('people-news'),
        title: '最近变动',
        subtitle: '谁记了、改了、删了什么，误删的也能找回来',
        onTap: () => Navigator.push<void>(
          context,
          MaterialPageRoute(
            builder: (_) => NewsPage(
              app: _app,
              space: widget.space,
              bookId: _book,
              clock: widget.clock,
            ),
          ),
        ),
      ),
    ],
  );

  Widget _alone() => FtBlock(
    '请人一起记之后',
    children: [
      const SizedBox(height: FlowSpace.x2),
      for (final text in const [
        '每个人都能记、能看，也都能改分类和预算，谁也不比谁多管一点。',
        '一笔账归付钱的那个人管，金额只有那个人能改。',
        '对方看不到你的账户、余额和别的账本。',
      ])
        PeopleSay(text),
    ],
  );

  Widget _bar(BillPeople people, LedgerEntity book, bool alone) {
    final leaving = people
        .book(_book)
        ?.departures
        .where((gone) => gone.userId == people.me && !gone.done)
        .firstOrNull;
    final canLeave = !alone && _source.has(PeopleFeature.leave);
    final made = _made;
    return FtActionBar(
      button: Row(
        children: [
          if (_asking || canLeave) ...[
            Expanded(
              child: FtButton.quiet(
                _asking
                    ? '收起'
                    : leaving == null
                    ? '退出这本账'
                    : '正在退出',
                key: const Key('people-leave'),
                expand: true,
                onPressed: _asking
                    ? () => setState(() => _asking = false)
                    : () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => LeavePage(
                            app: _app,
                            bookId: _book,
                            clock: widget.clock,
                          ),
                        ),
                      ),
              ),
            ),
            const SizedBox(width: FlowSpace.x3),
          ],
          Expanded(
            child: FtButton(
              _asking && made != null ? '再发一个' : '邀请一个人',
              key: const Key('people-invite'),
              expand: true,
              busy: busy && _asking,
              onPressed: busy || !_equal || leaving != null
                  ? null
                  : () {
                      if (_asking) _made = null;
                      _startInvite();
                    },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PeopleReader(
    app: _app,
    space: widget.space,
    title: '一起记的人',
    builder: _page,
  );

  Widget _page(BuildContext context, PeopleSeen seen) {
    final (:view, :people, :reading) = seen;
    final book = view.books.where((one) => one.id == _book).firstOrNull;
    final paste = IconButton(
      key: const Key('people-paste'),
      tooltip: '打开别人发来的链接',
      onPressed: () => openInvite(context, _app),
      icon: const Icon(Icons.mail_outline_rounded),
    );
    if (book == null || people.book(_book) == null) {
      return FtTopPage(
        title: '一起记的人',
        actions: [paste],
        children: [
          FtEmpty(
            title: book == null ? '这本账已经不在这里了' : '还没取到有谁在记',
            message: book == null ? '可能已经退出，或者被删掉了。' : '联网同步一次就有了。',
            action: book == null ? null : '再试一次',
            onAction: () => perform(() async {
              await _app.autoSync.syncNow();
              await _source.refresh();
            }),
          ),
        ],
      );
    }
    final wide = FlowLayout.isWide(context);
    final today = todayIn(book, widget.clock());
    final lens = LedgerLens.single(view, book);
    final inside = people.inside(_book), alone = inside.length < 2;
    final (from, end) = _span(book, today);
    final shares = reading == null
        ? null
        : bookShares(
            LensReading(reading, lens),
            people,
            lens.query(from ?? '0001-01-01', end ?? '9999-12-31'),
          );
    final total =
        shares?.fold(BigInt.zero, (sum, one) => sum + one.minor) ?? BigInt.zero;
    final count = shares?.fold(0, (sum, one) => sum + one.bills.length) ?? 0;
    final who = shares?.where((one) => (one.id ?? _unsaid) == _who).firstOrNull;
    final departures = [
      for (final gone in people.book(_book)!.departures.reversed)
        if (gone.userId != people.me && (gone.count > 0 || !gone.done)) gone,
    ];
    final mixed = people.mixed(_book);

    final String lead, value, text;
    if (shares == null) {
      lead = '一共花了';
      value = '';
      text = reading == null ? '正在汇总…' : '汇总还在核对，同步完成后会自动更新。';
    } else if (who != null) {
      lead = who.id == null ? '没写谁付的' : '${_name(people, who)}付了';
      value = _money(who.minor, lens);
      text = who.bills.isEmpty
          ? '还没付过'
          : _prefs.hideAmounts || total <= BigInt.zero
          ? '${who.bills.length} 笔'
          : '${who.bills.length} 笔，占 '
                '${(who.minor.toDouble() / total.toDouble() * 100).round()}%';
    } else {
      final first = [
        for (final one in shares)
          for (final bill in one.bills) bill.brief.day!,
      ].fold<String?>(null, (a, b) => a == null || b.compareTo(a) < 0 ? b : a);
      lead = '一共花了';
      value = _money(total, lens);
      text = alone && !mixed
          ? '现在只有你在记'
          : '${inside.length} 个人，'
                '${count == 0
                    ? '还没花过'
                    : _month
                    ? '这个月 $count 笔'
                    : '从${dayWords(first!, today)}起 $count 笔'}';
    }

    final most = shares?.fold(
      BigInt.one,
      (most, one) => one.minor > most ? one.minor : most,
    );
    final words = PulseWords(_prefs, lens.currency, lens.scale);
    final columns = shares == null || !mixed && shares.length < 2
        ? null
        : FtColumns(
            key: const Key('people-columns'),
            selected: who == null ? null : _who,
            onSelected: _pick,
            columns: [
              for (final one in shares)
                FtColumn(
                  one.id ?? _unsaid,
                  one.id == null
                      ? '没写'
                      : _name(people, one).replaceFirst(RegExp('（.*'), ''),
                  _prefs.hideAmounts
                      ? .4
                      : (one.minor < BigInt.zero ? BigInt.zero : one.minor)
                                .toDouble() /
                            most!.toDouble(),
                  text: _prefs.hideAmounts || one.minor == BigInt.zero
                      ? ''
                      : words.short(one.minor),
                  says: '${_name(people, one)} ${_money(one.minor, lens)}',
                  fill: one.id == null
                      ? FtFill.hatched
                      : one.person
                      ? FtFill.outline
                      : FtFill.solid,
                ),
            ],
          );

    final requests = people.book(_book)!.requests;
    final unused = [
      for (final invite in _open)
        if (!invite.waiting && !(_asking && invite.id == _made?.id)) invite,
    ];
    final asks = requests.isEmpty && unused.isEmpty
        ? null
        : FtBlock(
            requests.isEmpty ? '发出去的邀请' : '等点头的',
            children: [
              for (final request in requests) _request(people, request),
              for (final invite in unused) _unused(people, invite, today),
            ],
          );
    final rows = !mixed && departures.isEmpty
        ? null
        : FtBlock(
            '谁付的',
            children: [
              for (final one in shares ?? const <BookShare>[])
                _row(people, lens, one, today, wide),
              for (final gone in departures) _gone(people, view, gone, today),
            ],
          );
    final invite = _asking ? _invite(people) : null;
    return FtTopPage(
      title: '一起记的人',
      listKey: const Key('people-list'),
      id: _book,
      actions: [paste],
      figure: FtTopFigure(
        valueKey: const Key('people-total'),
        lead: lead,
        value: value,
        text: text,
        turn: '$_book$_month$_who',
      ),
      picture: columns,
      options: view.books.length < 2
          ? null
          : FtOptions<String>(
              options: [
                for (final one in view.books)
                  FtOption(
                    one.id,
                    one.name,
                    key: ValueKey('people-book-${one.id}'),
                  ),
              ],
              selected: _book,
              onSelected: _look,
            ),
      more: FtOptions<bool>(
        options: const [
          FtOption(false, '全部', key: Key('people-all')),
          FtOption(true, '本月', key: Key('people-month')),
        ],
        selected: _month,
        onSelected: (month) => setState(() => _month = month),
      ),
      bottom: _bar(people, book, alone),
      onRefresh: () async {
        await _app.autoSync.syncNow();
        await _source.refresh();
      },
      children: [
        FtSplit(
          columns: [
            [
              if (!wide) ?invite,
              ?asks,
              ?rows,
              if (alone && (wide || invite == null)) _alone(),
            ],
            [
              if (wide) ?invite,
              if (wide && who != null)
                FtBlock(
                  _name(people, who),
                  note: '${who.bills.length} 笔',
                  children: [_about(people, lens, who, today)],
                ),
              if (!alone && _source.has(PeopleFeature.attribution))
                _settings(people),
              if (_source.has(PeopleFeature.activity) &&
                  (!alone || mixed || departures.isNotEmpty))
                _history(),
            ],
          ],
        ),
      ],
    );
  }
}
