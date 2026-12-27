// A made-up server for the people pages: it answers like the real one is planned
// to, from memory. Used by the UI preview and the tests only.
import 'dart:async';
import 'dart:typed_data';

import 'package:flowtrace/core/config/data_space.dart';
import 'package:flowtrace/core/money/money.dart';
import 'package:flowtrace/core/network/api_failure.dart';
import 'package:flowtrace/data/ledger/ledger_repository.dart';
import 'package:flowtrace/data/people/bill_people.dart';
import 'package:flowtrace/data/people/people_models.dart';
import 'package:flowtrace/data/people/people_source.dart';
import 'package:flowtrace/domain/attribution/attribution.dart';

import 'made_up_world.dart';

const _all = {
  PeopleFeature.profiles,
  PeopleFeature.equal,
  PeopleFeature.people,
  PeopleFeature.attribution,
  PeopleFeature.leave,
  PeopleFeature.favors,
  PeopleFeature.close,
  PeopleFeature.activity,
};

final class _Member {
  _Member(this.id, {this.consent = 'none', this.inside = true});
  final String id;
  String consent;
  DateTime? until;
  bool open = false, inside;
}

final class _Book {
  _Book(this.id, this.members);
  final String id;
  final List<_Member> members;
  final requests = <PeopleRequest>[];
  final departures = <PeopleDeparture>[];
  final invites = <OpenInvite>[];
  _Member get mine => members.firstWhere((m) => m.id == MadeUp.me);
  int get count => members.where((m) => m.inside).length;
}

final class MadeUpPeople implements PeopleSource {
  MadeUpPeople(this.world, {this.features = _all, this.pause = Duration.zero});
  final MadeUpWorld world;
  @override
  final Set<String> features;
  @override
  void bind(DataSpace space) {}

  /// 搬账要多久，预览里看得见“正在搬”。
  final Duration pause;

  /// 断网。
  bool offline = false;
  static const password = 'preview-only-password';
  static const code = 'K7QM-3XRD-90PL-made-up';

  var _version = 1, _serial = 500;
  final _names = <String, String?>{
    MadeUp.me: '小满',
    MadeUp.ning: '阿宁',
    MadeUp.jie: '阿杰',
    MadeUp.zhou: '周舟',
  };
  static final _logins = {
    MadeUp.me: 'xiaoman',
    MadeUp.ning: 'aning',
    MadeUp.jie: 'ajie',
    MadeUp.zhou: 'zhouzhou',
  };
  final _photos = <String, (String, Uint8List)>{};
  var _aiKeys = 2;
  late final _persons = <MyPerson>[
    MyPerson(id: MadeUp.mom, name: '妈妈'),
    MyPerson(id: MadeUp.dad, name: '爸爸'),
    MyPerson(id: MadeUp.nn, name: '宁宁', linkedUserId: MadeUp.ning),
  ];
  late final _books = <String, _Book>{
    MadeUp.home: _Book(MadeUp.home, [_Member(MadeUp.me)]),
    MadeUp.deco: _Book(MadeUp.deco, [
      _Member(MadeUp.me, consent: 'on'),
      _Member(MadeUp.ning, consent: 'on'),
    ]),
    MadeUp.flat: _Book(MadeUp.flat, [
      _Member(MadeUp.me),
      _Member(MadeUp.jie),
      _Member(MadeUp.zhou, inside: false),
    ])..departures.add(_gone(MadeUp.flat, MadeUp.zhou)),
    MadeUp.trip:
        _Book(MadeUp.trip, [
            _Member(MadeUp.me),
            _Member(MadeUp.ning, consent: 'on'),
            _Member(MadeUp.jie),
          ])
          ..requests.add(
            PeopleRequest(
              id: madeId(451),
              kind: 'invite',
              by: MadeUp.jie,
              expiresAt: DateTime.now().add(const Duration(days: 5)),
            ),
          ),
    MadeUp.kyoto: _Book(MadeUp.kyoto, [_Member(MadeUp.me)]),
  };

  PeopleDeparture _gone(String book, String user) => PeopleDeparture(
    id: madeId(460),
    userId: user,
    count: MadeUpWorld.snapshots(book, user).length,
    finishedAt: DateTime.utc(2026, 12, 20, 4),
  );

  String _id() => madeId(_serial++);
  Never _no(String code, String message) =>
      throw ApiFailure(code, message, status: 409);
  Future<void> _call() async {
    await Future<void>.delayed(Duration.zero);
    if (offline) {
      throw const ApiFailure('offline', '现在没有网络，请稍后再试。', offline: true);
    }
  }

  _Book _book(String id) => _books[id] ?? _no('not_found', '该记录不存在或已不可访问。');

  @override
  Future<PeopleSnapshot?> people({String? after}) async {
    await _call();
    if (after == '$_version') return null;
    return PeopleSnapshot(
      version: '$_version',
      books: [
        for (final book in _books.values)
          BookPeople(
            bookId: book.id,
            members: [
              for (final member in book.members)
                PeopleMember(
                  userId: member.id,
                  name: _names[member.id] ?? _logins[member.id],
                  username: member.inside ? _logins[member.id] : null,
                  avatarVersion: _photos[member.id]?.$1,
                  state: member.inside ? MemberState.inside : MemberState.left,
                  openEdits: member.open,
                  consent: member.consent,
                  consentUntil: member.until,
                ),
            ],
            persons: [
              if (book.id == MadeUp.deco) ...[
                (id: MadeUp.mom, name: '妈妈', of: MadeUp.me),
                (id: MadeUp.ningDad, name: '爸爸', of: MadeUp.ning),
              ],
            ],
            requests: List.of(book.requests),
            departures: List.of(book.departures),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- 我

  MyProfile get _me => MyProfile(
    userId: MadeUp.me,
    username: 'xiaoman',
    displayName: _names[MadeUp.me],
    avatarVersion: _photos[MadeUp.me]?.$1,
  );
  @override
  Future<MyProfile> profile() async {
    await _call();
    return _me;
  }

  @override
  Future<MyProfile> rename(String? displayName) async {
    await _call();
    _names[MadeUp.me] = displayName;
    _version++;
    return _me;
  }

  @override
  Future<MyProfile> setAvatar(Uint8List image) async {
    await _call();
    if (image.length > 1024 * 1024) _no('avatar_too_large', '照片太大了，换一张小一点的。');
    _photos[MadeUp.me] = ('v${_serial++}', image);
    _version++;
    return _me;
  }

  @override
  Future<MyProfile> removeAvatar() async {
    await _call();
    _photos.remove(MadeUp.me);
    _version++;
    return _me;
  }

  @override
  Future<Uint8List?> avatar(String userId) async {
    await _call();
    return _photos[userId]?.$2;
  }

  @override
  Future<int> changePassword({
    required String now,
    required String next,
    bool stopAi = false,
  }) async {
    await _call();
    if (now != password) _no('password_incorrect', '密码不对，什么都没有动。');
    return stopAi ? _aiKeys = 0 : _aiKeys;
  }

  /// 注销了没有。
  bool closed = false;

  /// 只剩自己一个管理员时不能注销。
  String? blocked;

  @override
  Future<ClosePreview> closing() async {
    await _call();
    final view = await LedgerRepository(world.repository).read(world.space);
    return (
      books: [
        for (final MapEntry(key: id, value: book) in _books.entries)
          (
            id: id,
            name: view.books.firstWhere((one) => one.id == id).name,
            erased: book.count < 2,
            count: book.count < 2
                ? view.bills.where((bill) => bill.scopeId == id).length
                : (await _mine(id)).length,
          ),
      ],
      days: 30,
      accounts: view.accounts.length,
      persons: _persons.length,
      blocked: blocked,
    );
  }

  @override
  Future<DateTime> closeAccount({
    required String username,
    required String password,
  }) async {
    await _call();
    if (username != _logins[MadeUp.me]) {
      _no('close_name_mismatch', '登录名不对，什么都没有动。');
    }
    if (password != MadeUpPeople.password) {
      _no('password_incorrect', '密码不对，什么都没有动。');
    }
    closed = true;
    return DateTime.now().add(const Duration(days: 30));
  }

  // ---------------------------------------------------------------- 人物

  @override
  Future<List<MyPerson>> persons() async {
    await _call();
    return List.of(_persons);
  }

  @override
  Future<List<MyPerson>> addPerson(String id, String name) async {
    await _call();
    if (_persons.any((p) => !p.archived && p.name == name)) {
      _no('person_name_in_use', '已经有一个叫这个名字的了。');
    }
    _persons.add(MyPerson(id: id, name: name));
    return List.of(_persons);
  }

  @override
  Future<List<MyPerson>> editPerson(
    String id, {
    String? name,
    bool? archived,
    (String?,)? linked,
  }) async {
    await _call();
    final at = _persons.indexWhere((p) => p.id == id), was = _persons[at];
    _persons[at] = MyPerson(
      id: id,
      name: name ?? was.name,
      archived: archived ?? was.archived,
      linkedUserId: linked == null ? was.linkedUserId : linked.$1,
      askedUntil: was.askedUntil,
    );
    return List.of(_persons);
  }

  @override
  Future<List<MyPerson>> removePerson(String id) async {
    await _call();
    if (id == MadeUp.mom) _no('person_in_use', '还有账或来往写着这个人，不能删，可以收起来。');
    _persons.removeWhere((person) => person.id == id);
    return List.of(_persons);
  }

  // ---------------------------------------------------------------- 人情

  static const knowCode = 'Q4TV-8NLC-27HW-made-up';
  final _favors = <String, Favor>{
    for (final (n, person, they, what, day) in [
      (601, MadeUp.mom, true, '寄来一箱冬笋', '2026-12-16'),
      (602, MadeUp.mom, false, '陪着去医院做检查', '2026-11-08'),
      (603, MadeUp.mom, true, '帮忙照看猫三天', '2026-10-06'),
      (604, MadeUp.dad, true, '来装了书房的灯', '2026-12-12'),
      (605, MadeUp.nn, false, '帮忙搬家', '2026-11-21'),
    ])
      madeId(n): Favor(
        id: madeId(n),
        person: person,
        theyHelped: they,
        what: what,
        day: day,
      ),
  };
  final _known = <KnownBy>[];

  @override
  Future<FavorChanges> favors({String? after}) async {
    await _call();
    return (
      kept: [..._favors.values],
      gone: const <String>[],
      cursor: '$_version',
    );
  }

  @override
  Future<Favor> addFavor(Favor favor) async {
    await _call();
    _version++;
    return _favors[favor.id] = favor;
  }

  @override
  Future<Favor> editFavor(Favor favor) => addFavor(favor);

  @override
  Future<void> removeFavor(String id) async {
    await _call();
    _version++;
    _favors.remove(id);
  }

  void _askedUntil(String personId, DateTime? until) {
    final at = _persons.indexWhere((p) => p.id == personId);
    final was = _persons[at];
    _persons[at] = MyPerson(id: was.id, name: was.name, askedUntil: until);
    _version++;
  }

  @override
  Future<KnowLink> askToKnow(String personId) async {
    await _call();
    final until = DateTime.now().add(const Duration(days: 7));
    _askedUntil(personId, until);
    return (
      code: knowCode,
      link: 'https://flowtrace.example.test/#/know/$knowCode',
      expiresAt: until,
    );
  }

  @override
  Future<void> withdrawKnow(String personId) async {
    await _call();
    _askedUntil(personId, null);
  }

  @override
  Future<KnowPreview> previewKnow(String code) async {
    await _call();
    if (code != knowCode || _known.isNotEmpty) {
      _no('person_link_expired', '这个链接用不了：可能过期、收回了，或者已经用过。');
    }
    return (
      name: '周舟',
      photo: null,
      expiresAt: DateTime.now().add(const Duration(days: 6)),
    );
  }

  @override
  Future<void> acceptKnow(String code) async {
    await previewKnow(code);
    _known.add((id: _id(), name: '周舟', since: DateTime.now()));
  }

  @override
  Future<List<KnownBy>> knownBy() async {
    await _call();
    return List.of(_known);
  }

  @override
  Future<void> stopKnown(String id) async {
    await _call();
    _known.removeWhere((one) => one.id == id);
  }

  // ---------------------------------------------------------------- 一本账

  @override
  Future<void> setMine(String bookId, {bool? openEdits, bool? proxy}) async {
    await _call();
    final mine = _book(bookId).mine;
    if (openEdits != null) mine.open = openEdits;
    if (proxy != null) {
      if (!proxy && mine.consent == 'on') mine.until = DateTime.now().toUtc();
      mine.consent = proxy ? 'on' : 'off';
    }
    _version++;
  }

  @override
  Future<PeopleInvite> invite(String bookId) async {
    await _call();
    final book = _book(bookId), id = _id(), waiting = book.count > 1;
    final until = DateTime.now().add(const Duration(days: 7));
    book.invites.add((
      id: id,
      by: MadeUp.me,
      expiresAt: until,
      waiting: waiting,
    ));
    if (waiting) {
      book.requests.add(
        PeopleRequest(
          id: _id(),
          kind: 'invite',
          by: MadeUp.me,
          inviteId: id,
          expiresAt: until,
        ),
      );
    }
    _version++;
    return (
      id: id,
      code: code,
      link: 'https://flowtrace.example.test/#/join/$code',
      expiresAt: until,
      waiting: waiting,
    );
  }

  @override
  Future<List<OpenInvite>> invites(String bookId) async {
    await _call();
    return List.of(_book(bookId).invites);
  }

  @override
  Future<void> withdrawInvite(String bookId, String inviteId) async {
    await _call();
    final book = _book(bookId);
    book.invites.removeWhere((one) => one.id == inviteId);
    book.requests.removeWhere((one) => one.inviteId == inviteId);
    _version++;
  }

  @override
  Future<void> askToRemove(String bookId, String userId) async {
    await _call();
    final book = _book(bookId);
    if (book.count < 3) _no('book_removal_impossible', '只有两个人，谁也移不走谁。');
    book.requests.add(
      PeopleRequest(
        id: _id(),
        kind: 'remove',
        by: MadeUp.me,
        subject: userId,
        expiresAt: DateTime.now().add(const Duration(days: 7)),
      ),
    );
    _version++;
  }

  @override
  Future<void> answer(
    String bookId,
    String requestId, {
    required bool approve,
  }) async {
    await _call();
    final book = _book(bookId);
    final at = book.requests.indexWhere((one) => one.id == requestId);
    if (at < 0) _no('request_closed', '这件事已经有人处理过了。');
    final request = book.requests.removeAt(at);
    if (approve && request.removes) {
      book.members.firstWhere((m) => m.id == request.subject).inside = false;
    }
    _version++;
  }

  @override
  Future<void> withdraw(String bookId, String requestId) async {
    await _call();
    _book(bookId).requests.removeWhere((one) => one.id == requestId);
    _version++;
  }

  @override
  Future<void> letEdit(String bookId, String userId) => _call();

  @override
  Future<InvitePreview> preview(String code) async {
    await _call();
    if (code != MadeUpPeople.code) {
      _no('book_invite_invalid', '这个邀请用不了：可能过期、收回了，或者已经用过。');
    }
    return (
      bookName: '滑雪',
      bookId: MadeUp.ski,
      inviter: '阿杰',
      photo: null,
      expiresAt: DateTime.now().add(const Duration(days: 6)),
      waiting: false,
      already: _books.containsKey(MadeUp.ski),
    );
  }

  @override
  Future<String> join(String code) async {
    await preview(code);
    if (!_books.containsKey(MadeUp.ski)) {
      await world.join('ski');
      _books[MadeUp.ski] = _Book(MadeUp.ski, [
        _Member(MadeUp.jie),
        _Member(MadeUp.zhou),
        _Member(MadeUp.me),
      ]);
      _version++;
    }
    return MadeUp.ski;
  }

  Future<List<LedgerEntity>> _mine(String bookId) async {
    final view = await LedgerRepository(world.repository).read(world.space);
    final people = BillPeople(
      space: world.space,
      view: view,
      on: true,
      info: await this.people(),
      persons: _persons,
    );
    return [
      for (final bill in view.bills)
        if (bill.scopeId == bookId && goesWithMe(people, bill)) bill,
    ];
  }

  @override
  Future<LeavePreview> leaving(String bookId) async {
    final bills = await _mine(bookId);
    final totals = <String, Money>{};
    for (final bill in bills) {
      final money = Money.fromJson(bill.payload['money']);
      totals.update(
        bill.brief.billType!,
        (sum) => sum.plus(money),
        ifAbsent: () => money,
      );
    }
    return (
      count: bills.length,
      totals: [
        for (final MapEntry(:key, :value) in totals.entries)
          (type: key, money: value),
      ],
    );
  }

  @override
  Future<PeopleDeparture> leave(String bookId, LeaveChoice choice) async {
    await _call();
    final book = _book(bookId);
    if (book.count < 2) _no('book_last_member', '只剩你一个人了，直接删掉这本账就行。');
    if (choice case LeaveWipe(password: final typed) when typed != password) {
      _no('password_incorrect', '密码不对，什么都没有动。');
    }
    final goes = {for (final bill in await _mine(bookId)) bill.id};
    String? target;
    if (choice case LeaveReturn(:final bookId, :final name, :final create)) {
      target = bookId;
      if (create) {
        await world.ownBook(target, name, 'CNY');
        _books[target] = _Book(target, [_Member(MadeUp.me)]);
      }
    }
    final departure = PeopleDeparture(
      id: _id(),
      userId: MadeUp.me,
      count: goes.length,
      done: false,
    );
    book.departures.add(departure);
    _version++;
    Future<void> finish() async {
      await world.leave(bookId, goes, target: target);
      _books.remove(bookId);
      _version++;
    }

    if (pause == Duration.zero) {
      await finish();
    } else {
      unawaited(Future<void>.delayed(pause, finish));
    }
    return departure;
  }

  @override
  Future<Map<String, BillAttribution>> attributions(String bookId) async {
    await _call();
    return const {};
  }

  @override
  Future<List<DepartedBill>> departed(String bookId, String departureId) async {
    await _call();
    final gone = _book(
      bookId,
    ).departures.firstWhere((one) => one.id == departureId);
    return [
      for (final row in MadeUpWorld.snapshots(bookId, gone.userId))
        DepartedBill.fromJson(row),
    ];
  }

  /// 恢复过的那几笔。
  final restored = <String>{};

  static Map<String, Object?> _told(
    String note,
    int minor, {
    String day = '2026-12-25',
    String? category,
    String? payer,
    List<Map<String, Object?>>? changes,
  }) => {
    'type': 'expense',
    'money': _cny(minor),
    'date': day,
    'note': note,
    'category': ?category,
    if (payer != null) 'payer': {'kind': 'member', 'user_id': payer},
    'changes': ?changes,
  };
  static Map<String, Object?> _cny(int minor) => {
    'currency': 'CNY',
    'currency_scale': 2,
    'amount_minor': '$minor',
  };

  @override
  Future<BookNewsPage> news(String bookId, {int? before}) async {
    await _call();
    if (_book(bookId).count < 2) {
      return (
        items: const <BookNews>[],
        persons: <String, String>{},
        next: null,
      );
    }
    final me = MadeUp.me, ning = MadeUp.ning;
    var seq = 40;
    BookNews one(
      DateTime at,
      String? by,
      String kind, {
      String? subject,
      Map<String, Object?> data = const {},
    }) => BookNews(
      seq: seq--,
      at: at,
      by: by,
      kind: kind,
      subject: subject,
      data: data,
      canRestore:
          kind == 'bill.deleted' && by == me && !restored.contains(subject),
    );
    final all = [
      for (final id in restored)
        one(
          DateTime.utc(2026, 12, 26, 3, 50),
          me,
          'bill.restored',
          subject: id,
          data: _told('窗帘挂钩', 2600, category: '材料', payer: me),
        ),
      one(
        DateTime.utc(2026, 12, 26, 3, 20),
        me,
        'bill.deleted',
        subject: madeId(701),
        data: _told('窗帘挂钩', 2600, category: '材料', payer: me),
      ),
      one(
        DateTime.utc(2026, 12, 26, 1, 5),
        ning,
        'bill.changed',
        subject: MadeUpWorld.bill('餐桌'),
        data: _told(
          '餐桌',
          128000,
          day: '2026-12-20',
          category: '家具',
          payer: ning,
          changes: [
            {'part': 'money', 'from': _cny(118000), 'to': _cny(128000)},
            {'part': 'note', 'from': '桌子', 'to': '餐桌'},
          ],
        ),
      ),
      one(
        DateTime.utc(2026, 12, 25, 12, 40),
        ning,
        'bill.changed',
        subject: MadeUpWorld.bill('水管电线'),
        data: _told(
          '水管电线',
          74200,
          day: '2026-10-26',
          category: '材料',
          payer: ning,
          changes: [
            {'part': 'confirmed'},
          ],
        ),
      ),
      one(
        DateTime.utc(2026, 12, 25, 9),
        me,
        'bill.added',
        subject: MadeUpWorld.bill('五金件'),
        data: {
          ..._told('五金件', 13200, day: '2026-12-13', category: '材料', payer: me),
          'ai': true,
        },
      ),
      one(
        DateTime.utc(2026, 12, 25, 8),
        ning,
        'category.changed',
        subject: madeId(702),
        data: {'name': '材料', 'was': '装修材料'},
      ),
      one(
        DateTime.utc(2026, 12, 20, 6),
        ning,
        'import.added',
        data: {'count': 46},
      ),
      one(DateTime.utc(2026, 12, 18, 6), ning, 'bill.added', data: const {}),
      one(DateTime.utc(2026, 10, 2, 6), ning, 'member.joined', subject: ning),
    ];
    final rest = [
      for (final item in all)
        if (before == null || item.seq < before) item,
    ];
    final items = rest.take(6).toList();
    return (
      items: items,
      persons: <String, String>{},
      next: rest.length > items.length ? items.last.seq : null,
    );
  }

  @override
  Future<String> restoreBill(String bookId, String billId) async {
    await _call();
    if (!restored.add(billId)) {
      _no('bill_already_restored', '这笔已经恢复过一次了。');
    }
    return madeId(703);
  }
}
