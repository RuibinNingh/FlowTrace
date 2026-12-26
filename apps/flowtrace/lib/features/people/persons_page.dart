import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/people/bill_people.dart';
import '../../data/people/people_controller.dart';
import '../../data/people/people_models.dart';
import '../../ui/ui.dart';
import '../shared/account_guard.dart';
import '../shared/bill_line.dart';
import '../shared/money_format.dart';
import '../transactions/bill_detail_page.dart';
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

  PeopleController get _source => widget.app.people;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _pick(Object? who) => setState(() {
    _who = who as String?;
    _board = null;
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
              ],
            ],
          ),
        ],
      );
    }
    return _about(context, view, people, one, faces);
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
    final spent = <String, Money>{};
    for (final bill in bills) {
      if (bill.brief.billType != 'expense') continue;
      final money = Money.fromJson(bill.payload['money']);
      spent.update(
        money.currency,
        (sum) => sum.plus(money),
        ifAbsent: () => money,
      );
    }
    final pals = <String, String>{
      for (final book in people.info?.books.values ?? const <BookPeople>[])
        for (final member in book.inside)
          if (member.userId != people.me)
            member.userId: people.user(member.userId, book.bookId),
    };
    final linked = one.linkedUserId;
    final linkedName = linked == null
        ? null
        : pals[linked] ??
              people.info?.books.values
                  .map((book) => book.member(linked)?.name)
                  .nonNulls
                  .firstOrNull ??
              '一个已经不在的人';
    final sole = spent.length == 1 ? spent.values.single : null;
    return FtTopPage(
      title: '人物',
      listKey: const Key('persons'),
      id: one.id,
      figure: FtTopFigure(
        lead: '${one.name}替你付了',
        value: sole == null ? '' : MoneyFormat.plain(prefs, sole),
        text: bills.isEmpty
            ? '还没有记过'
            : sole == null && spent.isNotEmpty
            ? '${bills.length} 笔，有几种钱，没有加在一起'
            : '${bills.length} 笔，不算你花的',
        turn: one.id,
      ),
      picture: faces,
      children: [
        FtSplit(
          columns: [
            [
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
                        onTap: () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => BillDetailPage(
                              app: widget.app,
                              space: widget.space,
                              entityId: bill.id,
                            ),
                          ),
                        ),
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
                        label: '是一起记的人吗',
                        value: linkedName == null ? '没标' : '这是$linkedName',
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
                      if (bills.isEmpty)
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
