import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../core/config/data_space.dart';
import '../../domain/attribution/attribution.dart';
import '../ledger/ledger_models.dart';
import '../local/local_repository.dart';
import 'bill_people.dart';
import 'people_models.dart';
import 'people_source.dart';

/// 一起记的人、我的人物和资料。取到的存在本机，断网时照样能用。
///
/// 没有 [source]，或者服务器没声明会什么，[has] 就是 false，页面没有对应的入口。
class PeopleController extends ChangeNotifier {
  PeopleController(this.repository, {this.source});
  final LocalRepository repository;
  final PeopleSource? source;

  static String _key(String what, DataSpace space, [String id = '']) =>
      'people.$what.v1.${space.id}${id.isEmpty ? '' : '.$id'}';

  DataSpace? _space;
  PeopleSnapshot? _info;
  List<MyPerson> _persons = const [];
  MyProfile? _profile;
  Map<String, Favor>? _favors;
  String? _cursor;
  final _older = <String, Map<String, BillAttribution>>{};
  final _gone = <String, List<DepartedBill>>{};
  final _faces = <String, (String, Uint8List)>{};
  final _asked = <String>{};
  bool _disposed = false;
  Future<void>? _refreshing;

  /// 上次连上时服务器说自己会的；断网打开应用时照它显示。
  Set<String> _features = const {};
  bool has(String feature) =>
      source != null && (source!.features ?? _features).contains(feature);

  PeopleSnapshot? get info => _info;
  List<MyPerson> get persons => _persons;
  MyProfile? get profile => _profile;

  /// 来往的事，按编号；还没取到时是空的。
  Map<String, Favor> get favors => _favors ?? const {};
  BookPeople? book(String id) => _info?.books[id];

  /// [departure] 留下的快照；还没取到时为 null。
  List<DepartedBill>? departed(String departure) => _gone[departure];

  /// [book] 里现在还看得到的快照，每笔账只留最近的一份。账又移回来的不算，
  /// [view] 里已经有真的那笔了。
  List<({PeopleDeparture gone, DepartedBill bill})> snapshots(
    String book,
    LedgerView view,
  ) {
    final seen = <String>{};
    final here = {
      for (final bill in view.bills)
        if (bill.scopeId == book) bill.id,
    };
    return [
      for (final gone
          in (this.book(book)?.departures ?? const <PeopleDeparture>[])
              .reversed)
        for (final bill in _gone[gone.id] ?? const <DepartedBill>[])
          if (!here.contains(bill.billId) && seen.add(bill.billId))
            (gone: gone, bill: bill),
    ];
  }

  /// 首页和记一笔各看各的 [LedgerView]，来回问也不重做。
  var _made = Expando<BillPeople>();

  /// 把账本和人放在一起；没有变化时给出的是同一个。
  BillPeople of(LedgerView view, DataSpace space) {
    final made = _made[view];
    if (made != null && made.space.id == space.id) return made;
    final mine = _space?.id == space.id;
    return _made[view] = BillPeople(
      space: space,
      view: view,
      on: mine && _info != null && has(PeopleFeature.attribution),
      info: mine ? _info : null,
      persons: mine ? _persons : const [],
      older: mine
          ? {for (final book in _older.values) ...book}
          : const <String, BillAttribution>{},
    );
  }

  void _changed() {
    _made = Expando();
    if (!_disposed) notifyListeners();
  }

  /// 先给出本机存着的，再去问服务器。
  Future<void> load(DataSpace space) async {
    final source = this.source;
    if (source == null) return;
    if (_space?.id != space.id) {
      source.bind(space);
      _space = space;
      _features = const {};
      _info = null;
      _persons = const [];
      _profile = null;
      _favors = _cursor = null;
      _older.clear();
      _gone.clear();
      _faces.clear();
      _asked.clear();
      // Called while a page is being built: tell the others afterwards.
      await Future<void>.value();
      if (_disposed || _space?.id != space.id) return;
      _changed();
      await _restore(space);
      if (_disposed || _space?.id != space.id) return;
      _changed();
    }
    await refresh();
  }

  Future<void> _restore(DataSpace space) async {
    Future<Object?> read(String key) async {
      try {
        final raw = await repository.readSetting(key);
        return raw == null || raw.isEmpty ? null : jsonDecode(raw);
      } on Object {
        return null; // What cannot be read is asked for again.
      }
    }

    Map<String, Object?> object(Object? raw) =>
        (raw! as Map).cast<String, Object?>();
    final features = await read(_key('features', space));
    final info = await read(_key('info', space));
    final persons = await read(_key('persons', space));
    final profile = await read(_key('profile', space));
    final favors = await read(_key('favors', space));
    if (_space?.id != space.id) return;
    if (features is List) _features = {...features.whereType<String>()};
    try {
      if (info != null) _info = PeopleSnapshot.fromJson(object(info));
      if (persons is List) {
        _persons = [for (final row in persons) MyPerson.fromJson(object(row))];
      }
      if (profile != null) _profile = MyProfile.fromJson(object(profile));
      if (favors is Map) {
        final kept = [
          for (final row in favors['favors']! as List)
            Favor.fromJson(object(row)),
        ];
        _cursor = favors['cursor']! as String;
        _favors = {for (final favor in kept) favor.id: favor};
      }
      for (final book in _info?.books.values ?? const <BookPeople>[]) {
        final older = await read(_key('older', space, book.bookId));
        if (older is Map) {
          _older[book.bookId] = {
            for (final MapEntry(:key, :value) in older.entries)
              key as String: ?BillAttribution.tryParse(value),
          };
        }
        for (final gone in book.departures) {
          final bills = await read(_key('departed', space, gone.id));
          if (bills is List) {
            _gone[gone.id] = [
              for (final row in bills) DepartedBill.fromJson(object(row)),
            ];
          }
        }
      }
    } on Object {
      _info = null;
    }
  }

  /// 每轮同步以后来问一次；问不到就继续用本机存着的。
  Future<void> refresh() =>
      _refreshing ??= _refresh().whenComplete(() => _refreshing = null);

  Future<void> _refresh() async {
    final source = this.source, space = _space;
    if (source == null || space == null || _disposed) return;
    bool current() => !_disposed && _space?.id == space.id;
    Future<void> keep(String what, Object value, [String id = '']) =>
        repository.writeSetting(_key(what, space, id), jsonEncode(value));
    try {
      if (source.features case final now? when !setEquals(now, _features)) {
        _features = {...now};
        _changed();
        await keep('features', [...now]);
      }
      if (has(PeopleFeature.people)) {
        final next = await source.people(after: _info?.version);
        if (!current()) return;
        if (next != null) {
          // The version covers persons and profiles too: ask for them first, so
          // a stored version never stands for something that did not arrive.
          final persons = await source.persons();
          if (!current()) return;
          await _putPersons(persons);
          if (has(PeopleFeature.favors)) {
            final changes = await source.favors(after: _cursor);
            if (!current()) return;
            await _putFavors(changes);
          }
          if (has(PeopleFeature.profiles)) {
            final profile = await source.profile();
            if (!current()) return;
            await _putProfile(profile);
          }
          final gone = {...?_info?.books.keys}.difference({...next.books.keys});
          _info = next;
          _changed();
          await keep('info', next.toJson());
          for (final book in gone) {
            _older.remove(book);
            await repository.writeSetting(_key('older', space, book), '');
          }
          final left = {
            for (final book in next.books.values)
              for (final gone in book.departures) gone.id,
          };
          for (final id in _gone.keys.toSet().difference(left)) {
            _gone.remove(id);
            await repository.writeSetting(_key('departed', space, id), '');
          }
        }
      }
      if (has(PeopleFeature.favors) && _favors == null) {
        // The server has just learned this: the people did not change with it.
        final changes = await source.favors();
        if (!current()) return;
        await _putFavors(changes);
      }
      if (has(PeopleFeature.profiles) && _profile == null) {
        final profile = await source.profile();
        if (!current()) return;
        await _putProfile(profile);
      }
      for (final book in _info?.books.values ?? const <BookPeople>[]) {
        if (has(PeopleFeature.attribution) &&
            book.inside.length > 1 &&
            !_older.containsKey(book.bookId)) {
          final older = await source.attributions(book.bookId);
          if (!current()) return;
          _older[book.bookId] = older;
          _changed();
          await keep('older', {
            for (final MapEntry(:key, :value) in older.entries)
              key: value.toJson(),
          }, book.bookId);
        }
        for (final gone in book.departures) {
          if (!gone.done || _gone.containsKey(gone.id)) continue;
          final bills = await source.departed(book.bookId, gone.id);
          if (!current()) return;
          _gone[gone.id] = bills;
          _changed();
          await keep('departed', [
            for (final bill in bills) bill.toJson(),
          ], gone.id);
        }
      }
    } on Object {
      // Offline or refused: what is on the device keeps being shown.
    }
  }

  Future<void> _putPersons(List<MyPerson> persons) async {
    final space = _space;
    final next = [for (final person in persons) person.toJson()];
    if (space == null ||
        jsonEncode(next) ==
            jsonEncode([for (final person in _persons) person.toJson()])) {
      return;
    }
    _persons = List.unmodifiable(persons);
    _changed();
    await repository.writeSetting(_key('persons', space), jsonEncode(next));
  }

  Future<void> _putFavors(FavorChanges changes) async {
    final space = _space;
    if (space == null) return;
    if (_favors != null && _cursor == changes.cursor) return;
    _cursor = changes.cursor;
    await _keepFavors(space, {
      for (final MapEntry(:key, :value) in favors.entries)
        if (!changes.gone.contains(key)) key: value,
      for (final favor in changes.kept) favor.id: favor,
    });
  }

  Future<void> _keepFavors(DataSpace space, Map<String, Favor> next) async {
    _favors = Map.unmodifiable(next);
    _changed();
    await repository.writeSetting(
      _key('favors', space),
      jsonEncode({
        'cursor': _cursor ?? '0',
        'favors': [for (final favor in next.values) favor.toJson()],
      }),
    );
  }

  Future<void> _putProfile(MyProfile profile) async {
    final space = _space, next = jsonEncode(profile.toJson());
    if (space == null ||
        _profile != null && next == jsonEncode(_profile!.toJson())) {
      return;
    }
    _profile = profile;
    _changed();
    await repository.writeSetting(_key('profile', space), next);
  }

  // ---------------------------------------------------------------- 头像

  String? _version(String userId) {
    if (_profile case final me? when me.userId == userId) {
      return me.avatarVersion;
    }
    return _info?.books.values
        .map((book) => book.member(userId)?.avatarVersion)
        .nonNulls
        .firstOrNull;
  }

  /// [userId] 的照片；没有，或者还没取到时为 null，那时画笔迹。
  Uint8List? face(String userId) {
    final version = _version(userId), kept = _faces[userId];
    if (version == null) return null;
    if (kept != null && kept.$1 == version) return kept.$2;
    if (_asked.add('$userId/$version')) unawaited(_fetch(userId, version));
    return kept?.$2;
  }

  Future<void> _fetch(String userId, String version) async {
    final space = _space;
    if (space == null) return;
    final key = _key('face', space, userId);
    try {
      final kept = await repository.readSetting(key);
      Uint8List? bytes;
      if (kept != null && kept.startsWith('$version ')) {
        bytes = base64Decode(kept.substring(version.length + 1));
      } else {
        bytes = await source?.avatar(userId);
        if (bytes != null && _space?.id == space.id) {
          await repository.writeSetting(key, '$version ${base64Encode(bytes)}');
        }
      }
      if (bytes == null || _disposed || _space?.id != space.id) return;
      _faces[userId] = (version, bytes);
      notifyListeners();
    } on Object {
      _asked.remove('$userId/$version'); // Ask again the next time it is drawn.
    }
  }

  // ---------------------------------------------------------------- 动作

  /// 做一件要联网的事，做完马上换成新的样子。失败时抛 `ApiFailure`。
  Future<T> act<T>(Future<T> Function(PeopleSource source) work) async {
    final result = await work(source!);
    await _refreshing;
    await refresh();
    return result;
  }

  Future<void> rename(String? name) async =>
      _putProfile(await source!.rename(name));
  Future<void> setAvatar(Uint8List image) async =>
      _putProfile(await source!.setAvatar(image));
  Future<void> removeAvatar() async =>
      _putProfile(await source!.removeAvatar());

  Future<String> addPerson(String name) async {
    final id = const Uuid().v4();
    await _putPersons(await source!.addPerson(id, name));
    return id;
  }

  Future<void> editPerson(
    String id, {
    String? name,
    bool? archived,
    (String?,)? linked,
  }) async => _putPersons(
    await source!.editPerson(
      id,
      name: name,
      archived: archived,
      linked: linked,
    ),
  );

  Future<void> removePerson(String id) async =>
      _putPersons(await source!.removePerson(id));

  /// 记一件或改一件来往的事。游标不动，下次照样从上次的地方问起。
  Future<void> saveFavor(Favor favor) async {
    final space = _space!;
    final saved = favors.containsKey(favor.id)
        ? await source!.editFavor(favor)
        : await source!.addFavor(favor);
    if (_space?.id == space.id) {
      await _keepFavors(space, {...favors, saved.id: saved});
    }
  }

  Future<void> removeFavor(String id) async {
    final space = _space!;
    await source!.removeFavor(id);
    if (_space?.id == space.id) {
      await _keepFavors(space, {...favors}..remove(id));
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 把一笔账写成 [payer] 付的，别的都不动。写成自己等于点“没错”，写成没写等于
/// 点“不是我付的”；断网时也能点，照常排队同步。
LedgerWrite payerWrite(LedgerEntity bill, Payer payer) => LedgerWrite(
  entityType: 'bill',
  scopeId: bill.scopeId,
  entityId: bill.id,
  baseRevision: bill.revision,
  payload: {
    ...bill.editablePayload ??
        {...bill.payload, 'preserve_hidden_financial_links': true},
    'payer': payer.toJson(),
  },
);
