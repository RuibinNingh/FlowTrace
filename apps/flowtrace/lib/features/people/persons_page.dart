import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/people/bill_people.dart';
import '../../data/people/people_controller.dart';
import '../../data/people/people_models.dart';
import '../../data/people/people_source.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import '../shared/account_guard.dart';
import '../shared/bill_line.dart';
import '../transactions/bill_detail_page.dart';
import 'favor_board.dart';
import 'join_page.dart';
import 'people_shell.dart';

Future<void> openPersons(BuildContext context, AppController app) =>
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => PersonsPage(app: app)),
    );

/// 「人物」：自己建的家里人和朋友，不用对方有账号。只有自己看得到。
class PersonsPage extends StatelessWidget {
  const PersonsPage({required this.app, this.clock, super.key});
  final AppController app;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) => AccountGuard(
    app: app,
    title: '人物',
    builder: (_) => personsView(
      app: app,
      space: app.identity!.accountSpace!,
      clock: clock ?? DateTime.now,
    ),
  );
}

@visibleForTesting
Widget personsView({
  required AppController app,
  required DataSpace space,
  required DateTime Function() clock,
}) => _Persons(app: app, space: space, clock: clock);

enum _Board { name, link }

class _Persons extends StatefulWidget {
  const _Persons({required this.app, required this.space, required this.clock});
  final AppController app;
  final DataSpace space;
  final DateTime Function() clock;
  @override
  State<_Persons> createState() => _PersonsState();
}

class _PersonsState extends State<_Persons> with PeopleDoing {
  static const _new = 'new';
  final _name = TextEditingController();
  String? _who;
  _Board? _board;

  /// 正在记的一件（[_new]），或正在改的那件的编号。
  String? _writing;
  int _shown = _step;
  static const _step = 60;

  /// 刚发出去的链接；离开这一页就看不到了。
  KnowLink? _made;
  List<KnownBy> _knownBy = const [];

  PeopleController get _source => widget.app.people;
  bool get _favors => _source.has(PeopleFeature.favors);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askKnown());
  }

  /// 我同意过谁；问不到就不写。
  Future<void> _askKnown() async {
    final source = _source.source;
    if (!mounted || !_favors || source == null) return;
    try {
      source.bind(widget.space);
      final known = await source.knownBy();
      if (mounted) setState(() => _knownBy = known);
    } on Object {
      // Offline: asked again the next time the page opens.
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _pick(Object? who) => setState(() {
    _who = who as String?;
    _board = null;
    _writing = _made = null;
    _shown = _step;
    _name.clear();
  });

  Future<void> _add() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    String? made;
    if (await perform(() async => made = await _source.addPerson(name)) &&
        mounted) {
      _pick(made);
    }
  }

  Future<void> _rename(MyPerson person) async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    if (await perform(
          () => _source.editPerson(person.id, name: name),
          done: '改好了',
        ) &&
        mounted) {
      setState(() => _board = null);
    }
  }

  Future<void> _link(MyPerson person, String? user) async {
    if (await perform(
          () => _source.editPerson(person.id, linked: (user,)),
          done: user == null ? '去掉了标记' : '标好了，只有你知道',
        ) &&
        mounted) {
      setState(() => _board = null);
    }
  }

  Future<void> _shut(MyPerson person, bool shut) async {
    final done = await perform(
      () => _source.editPerson(person.id, archived: shut),
      done: shut ? '${person.name}收起来了，记过的账不变' : '${person.name}放回来了',
    );
    if (done && mounted && shut) _pick(null);
  }

  Future<void> _remove(MyPerson person) async {
    final sure = await showFtConfirm(
      context,
      title: '删掉「${person.name}」？',
      message: '没有账写着是其付的，删掉不影响别的。',
      confirm: '删掉',
    );
    if (!sure || !mounted) return;
    if (await perform(() => _source.removePerson(person.id), done: '删掉了') &&
        mounted) {
      _pick(null);
    }
  }

  Future<void> _saveFavor(Favor favor) async {
    if (await perform(() => _source.saveFavor(favor)) && mounted) {
      setState(() => _writing = null);
    }
  }

  Future<void> _removeFavor(Favor favor) async {
    final sure = await showFtConfirm(
      context,
      title: '删掉「${favor.what}」？',
      message: favor.bill == null ? '删掉以后找不回来。' : '挂着的那笔账不会动。',
      confirm: '删掉',
    );
    if (!sure || !mounted) return;
    if (await perform(() => _source.removeFavor(favor.id), done: '删掉了') &&
        mounted) {
      setState(() => _writing = null);
    }
  }

  Future<void> _ask(MyPerson person) async {
    KnowLink? made;
    if (await perform(
          () async =>
              made = await _source.act((source) => source.askToKnow(person.id)),
        ) &&
        mounted) {
      setState(() => _made = made);
    }
  }

  Future<void> _unask(MyPerson person) async {
    if (await perform(
          () => _source.act((source) => source.withdrawKnow(person.id)),
          done: '收回了，那个链接不能用了',
        ) &&
        mounted) {
      setState(() => _made = null);
    }
  }

  Future<void> _stopKnown(KnownBy known) async {
    final done = await perform(
      () => _source.source!.stopKnown(known.id),
      done: '去掉了',
    );
    if (done && mounted) {
      setState(() => _knownBy = [..._knownBy]..remove(known));
    }
  }

  void _open(LedgerEntity bill) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => BillDetailPage(
        app: widget.app,
        space: widget.space,
        entityId: bill.id,
      ),
    ),
  );

  /// 一格名字加一个按钮。
  Widget _naming(String action, Key key, VoidCallback done) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: FlowSpace.x3),
      FtInputCell(
        label: '名字',
        hint: '例如：外婆',
        controller: _name,
        fieldKey: const Key('person-name'),
        maxLength: 20,
        autofocus: true,
        onChanged: (_) => setState(() {}),
        onSubmit: done,
      ),
      FtDoing(
        children: [
          FtButton.quiet(
            action,
            key: key,
            busy: busy,
            onPressed: busy || _name.text.trim().isEmpty ? null : done,
          ),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => PeopleReader(
    app: widget.app,
    space: widget.space,
    title: '人物',
    builder: _page,
  );

  Widget _page(BuildContext context, PeopleSeen seen) {
    final (:view, :people, reading: _) = seen;
    final here = [
      for (final person in _source.persons)
        if (!person.archived) person,
    ];
    final shut = [
      for (final person in _source.persons)
        if (person.archived) person,
    ];
    final one = here.where((person) => person.id == _who).firstOrNull;
    final faces = FtFaces(
      key: const Key('persons-faces'),
      selected: one == null && _who != _new ? null : _who,
      onSelected: _pick,
      people: [
        for (final person in here)
          FtFacing(person.id, person.name, FtFace.person(person.id, size: 56)),
        FtFacing(
          _new,
          '加一个',
          Stack(
            alignment: Alignment.center,
            children: [
              const FtFace.blank(size: 56),
              Icon(Icons.add_rounded, color: context.ft.onTop2),
            ],
          ),
          faint: true,
        ),
      ],
    );
    if (one == null) {
      return FtTopPage(
        title: '人物',
        listKey: const Key('persons'),
        actions: [?_paste],
        figure: FtTopFigure(
          lead: here.isEmpty ? '还没建过' : '建了',
          value: here.isEmpty ? '' : '${here.length}',
          unit: here.isEmpty ? null : '个',
          text: '自己建的，只有你看得到',
          turn: _who,
        ),
        picture: faces,
        children: [
          FtSplit(
            columns: [
              [
                if (_who == _new)
                  FtBlock(
                    '加一个人',
                    children: [_naming('加上', const Key('person-add'), _add)],
                  ),
                FtBlock(
                  '什么时候用得上',
                  children: [
                    PeopleSay('家里人替你付了钱，付款人选这个人，就不会算成你花的。'),
                    PeopleSay('没有账号的人也能写进来，不用对方注册。'),
                    if (_favors) PeopleSay('帮过忙、搬过家这些没有钱的事，也可以记一件。'),
                  ],
                ),
              ],
              [
                if (shut.isNotEmpty)
                  FtBlock(
                    '收起来的',
                    children: [
                      for (final person in shut)
                        FtNotice(
                          leading: FtFace.person(person.id),
                          title: person.name,
                          answers: [
                            FtAnswer(
                              '放回来',
                              key: ValueKey('person-back-${person.id}'),
                              onPressed: busy
                                  ? null
                                  : () => _shut(person, false),
                            ),
                          ],
                        ),
                    ],
                  ),
                if (_knownBy.isNotEmpty)
                  FtBlock(
                    '标上了你的人',
                    note: '你同意过的',
                    children: [
                      for (final known in _knownBy)
                        FtNotice(
                          title: known.name,
                          detail:
                              '${momentWords(known.since, isoBusinessDate(widget.clock()))}起',
                          answers: [
                            FtAnswer(
                              '去掉',
                              key: ValueKey('known-stop-${known.id}'),
                              onPressed: busy ? null : () => _stopKnown(known),
                            ),
                          ],
                        ),
                    ],
                  ),
              ],
            ],
          ),
        ],
      );
    }
    return _about(context, view, people, one, faces);
  }

  /// 别人发来的链接，在这里也能粘贴。
  Widget? get _paste => !_favors
      ? null
      : IconButton(
          key: const Key('persons-paste'),
          icon: const Icon(Icons.mail_outline_rounded),
          tooltip: '打开别人发来的链接',
          onPressed: () async {
            await openInvite(context, widget.app);
            await _askKnown();
          },
        );

  /// 来往的事和替我付的账排在一起，新的在前。都不加起来。
  Widget _between(
    LedgerView view,
    BillPeople people,
    MyPerson one,
    List<LedgerEntity> bills,
    List<Favor> favors,
    String today,
  ) {
    final prefs = widget.app.preferences.value;
    final seen = {for (final bill in view.bills) bill.id: bill};
    final hung = {for (final favor in favors) favor.bill};
    final all =
        <({String day, Favor? favor, LedgerEntity? bill})>[
          for (final favor in favors)
            (day: favor.day, favor: favor, bill: seen[favor.bill]),
          for (final bill in bills)
            if (!hung.contains(bill.id))
              (day: bill.brief.day!, favor: null, bill: bill),
        ]..sort((a, b) {
          final day = b.day.compareTo(a.day);
          return day != 0
              ? day
              : (b.favor?.id ?? b.bill!.id).compareTo(
                  a.favor?.id ?? a.bill!.id,
                );
        });
    final currency = view.books.firstOrNull?.payload['currency'];
    FavorBoard board([Favor? favor]) => FavorBoard(
      key: ValueKey('favor-board-${favor?.id}'),
      person: one,
      view: view,
      preferences: prefs,
      today: today,
      currency: currency is String ? currency : 'CNY',
      busy: busy,
      favor: favor,
      onSave: _saveFavor,
      onOpen: _open,
      onRemove: favor == null ? null : () => _removeFavor(favor),
    );
    final rows = <Widget>[];
    for (var i = 0; i < all.length && i < _shown;) {
      final day = all[i].day, lines = <Widget>[];
      Favor? editing;
      for (; i < all.length && i < _shown && all[i].day == day; i++) {
        final (day: _, :favor, :bill) = all[i];
        if (favor == null) {
          lines.add(
            BillLine(
              key: ValueKey('person-bill-${bill!.id}'),
              view: view,
              bill: bill,
              people: people,
              preferences: prefs,
              currency: 'CNY',
              place: view.books.length > 1
                  ? view.find('book', bill.scopeId)?.name
                  : null,
              onTap: () => _open(bill),
            ),
          );
          continue;
        }
        if (_writing == favor.id) editing = favor;
        lines.add(
          FtBillLine(
            key: ValueKey('favor-${favor.id}'),
            title: favor.what,
            detail: favor.theyHelped ? '${one.name}帮我' : '我帮${one.name}',
            amount: favorAmount(favor, bill, prefs),
            tone: FtTone.muted,
            onTap: () => setState(
              () => _writing = _writing == favor.id ? null : favor.id,
            ),
          ),
        );
      }
      rows.add(
        BillDays.block(day, lines, today: today, divider: i < all.length),
      );
      rows.add(
        FtMore(
          open: editing != null,
          child: editing == null ? const SizedBox.shrink() : board(editing),
        ),
      );
    }
    return FtBlock(
      '来往',
      action: FtTextAction(
        _writing == _new ? '收起' : '记一件',
        key: const Key('favor-new'),
        onPressed: () =>
            setState(() => _writing = _writing == _new ? null : _new),
      ),
      children: [
        FtMore(
          open: _writing == _new,
          child: _writing == _new ? board() : const SizedBox.shrink(),
        ),
        if (all.isEmpty) PeopleSay('替你付的钱、帮过的忙，都会排在这里。'),
        ...rows,
        if (all.length > _shown)
          FtDoing(
            children: [
              FtButton.text(
                '再看 ${math.min(_step, all.length - _shown)} 件',
                key: const Key('favor-more'),
                onPressed: () => setState(() => _shown += _step),
              ),
            ],
          ),
      ],
    );
  }

  /// 不在一本账里的人，要对方点了链接同意才标得上。
  List<Widget> _asking(MyPerson one, String today) {
    if (!_favors || one.linkedUserId != null) return const [];
    final made = _made, until = one.askedUntil;
    const gap = SizedBox(height: FlowSpace.x2);
    final note = FlowText.caption.copyWith(color: context.ft.ink2);
    if (made == null && until == null) {
      return [
        const SizedBox(height: FlowSpace.x3),
        Text('没有一起记账的人，要对方同意才能标。', style: note),
        FtDoing(
          children: [
            FtButton.quiet(
              '发个链接给对方',
              key: const Key('person-ask'),
              busy: busy,
              onPressed: busy ? null : () => _ask(one),
            ),
          ],
        ),
      ];
    }
    return [
      const SizedBox(height: FlowSpace.x3),
      if (made != null) ...[
        FtSecret(
          label: '发给${one.name}',
          value: made.link,
          valueKey: const Key('person-ask-link'),
        ),
        gap,
      ],
      Text(
        '等对方同意，链接到${momentWords(made?.expiresAt ?? until!, today)}有效。'
        '${made == null ? '链接只显示一次，没发出去的话收回后重新发。' : ''}',
        style: note,
      ),
      FtDoing(
        children: [
          FtButton.quiet(
            '收回',
            key: const Key('person-unask'),
            busy: busy,
            onPressed: busy ? null : () => _unask(one),
          ),
        ],
      ),
    ];
  }

  Widget _about(
    BuildContext context,
    LedgerView view,
    BillPeople people,
    MyPerson one,
    Widget faces,
  ) {
    final prefs = widget.app.preferences.value;
    final bills = [
      for (final bill in view.bills)
        if (people.payer(bill)?.person == one.id) bill,
    ]..sort(latestFirst);
    final today = view.books.isEmpty
        ? widget.clock().toIso8601String().substring(0, 10)
        : todayIn(view.books.first, widget.clock());
    final favors = [
      for (final favor in _source.favors.values)
        if (favor.person == one.id) favor,
    ];
    final hung = {for (final favor in favors) favor.bill};
    final days = [
      for (final favor in favors) favor.day,
      for (final bill in bills)
        if (!hung.contains(bill.id)) bill.brief.day!,
    ]..sort();
    final pals = <String, String>{
      for (final book in people.info?.books.values ?? const <BookPeople>[])
        for (final member in book.inside)
          if (member.userId != people.me)
            member.userId: people.user(member.userId, book.bookId),
    };
    final linked = one.linkedUserId;
    final linkedName = linked == null
        ? null
        : one.linkedName ??
              pals[linked] ??
              people.info?.books.values
                  .map((book) => book.member(linked)?.name)
                  .nonNulls
                  .firstOrNull ??
              '一个已经不在的人';
    return FtTopPage(
      title: '人物',
      listKey: const Key('persons'),
      id: one.id,
      figure: FtTopFigure(
        // Nothing here is added up: favours are not money.
        lead: days.isEmpty
            ? one.name
            : _favors
            ? '和${one.name}'
            : '${one.name}替你付过',
        value: days.isEmpty ? '' : '${days.length}',
        unit: days.isEmpty
            ? null
            : _favors
            ? '件'
            : '笔',
        text: days.isEmpty
            ? '还没有记过'
            : _favors
            ? '从${dayWords(days.first, today)}起'
            : '从${dayWords(days.first, today)}起，不算你花的',
        turn: one.id,
      ),
      picture: faces,
      children: [
        FtSplit(
          columns: [
            [
              if (_favors)
                _between(view, people, one, bills, favors, today)
              else
                FtBlock(
                  '付过的账',
                  children: [
                    if (bills.isEmpty)
                      PeopleSay('记账时把“谁付的”选成${one.name}，就会排在这里。'),
                    if (bills.isNotEmpty)
                      BillDays(
                        bills: bills,
                        today: today,
                        line: (bill) => BillLine(
                          key: ValueKey('person-bill-${bill.id}'),
                          view: view,
                          bill: bill,
                          preferences: prefs,
                          currency: 'CNY',
                          place: view.books.length > 1
                              ? view.find('book', bill.scopeId)?.name
                              : null,
                          onTap: () => _open(bill),
                        ),
                      ),
                  ],
                ),
            ],
            [
              FtBlock(
                '这个人',
                note: '只有你看得到',
                children: [
                  FtTiles(
                    children: [
                      FtTile(
                        key: const Key('person-rename'),
                        label: '名字',
                        value: one.name,
                        expanded: _board == _Board.name,
                        onTap: () => setState(() {
                          _name.text = one.name;
                          _board = _board == _Board.name ? null : _Board.name;
                        }),
                      ),
                      FtTile(
                        key: const Key('person-link'),
                        label: '这是谁',
                        value: linkedName != null
                            ? '这是$linkedName'
                            : one.askedUntil != null
                            ? '等对方同意'
                            : '没标',
                        expanded: _board == _Board.link,
                        onTap: () => setState(
                          () => _board = _board == _Board.link
                              ? null
                              : _Board.link,
                        ),
                      ),
                    ],
                  ),
                  FtMore(
                    open: _board != null,
                    child: FtBoard(
                      child: _board == _Board.name
                          ? _naming(
                              '改好',
                              const Key('person-rename-done'),
                              () => _rename(one),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                const SizedBox(height: FlowSpace.x2),
                                Wrap(
                                  spacing: FlowSpace.x2,
                                  runSpacing: FlowSpace.x2,
                                  children: [
                                    for (final MapEntry(:key, :value)
                                        in pals.entries)
                                      FtChoice(
                                        value,
                                        key: ValueKey('person-is-$key'),
                                        selected: linked == key,
                                        onTap: busy
                                            ? null
                                            : () => _link(one, key),
                                      ),
                                    FtChoice(
                                      '都不是',
                                      key: const Key('person-is-none'),
                                      selected: linked == null,
                                      onTap: busy
                                          ? null
                                          : () => _link(one, null),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: FlowSpace.x2),
                                Text(
                                  '只是给你自己看的标记，对方不会知道，也不会改动对方的账。',
                                  style: FlowText.caption.copyWith(
                                    color: context.ft.ink2,
                                  ),
                                ),
                                ..._asking(one, today),
                              ],
                            ),
                    ),
                  ),
                  FtDoing(
                    children: [
                      FtButton.quiet(
                        '收起来',
                        key: const Key('person-shut'),
                        onPressed: busy ? null : () => _shut(one, true),
                      ),
                      if (days.isEmpty)
                        FtButton.danger(
                          '删掉',
                          key: const Key('person-remove'),
                          onPressed: busy ? null : () => _remove(one),
                        ),
                    ],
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
