import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../core/config/data_space.dart';
import '../local/local_repository.dart';
import '../people/people_controller.dart';
import 'ledger_lens.dart';
import 'ledger_models.dart';

/// 现在看哪几本账。只存在本机，换一台设备各选各的。
///
/// 存的是**没选上的**账本，所以新建的、刚加入的自动算进来。币种和“算谁付的”
/// 只在这次打开应用期间记住。
class LensController extends ChangeNotifier {
  LensController(this.repository, {this.people}) {
    people?.addListener(_changed);
  }
  final LocalRepository repository;

  /// 谁付的从这里问；没有时一律算所有人。
  final PeopleController? people;

  static String hiddenKey(DataSpace space) => 'ledger.hidden-books.${space.id}';

  /// 以前是“正在看哪一本”，现在是“上次记到哪一本”。
  static String lastKey(DataSpace space) => 'ledger.selected-book.${space.id}';

  DataSpace? _space;
  Set<String> _hidden = const {};
  String? _last, _currency;
  bool? _everyone;
  bool _ready = false, _failed = false, _disposed = false;

  bool get ready => _ready;

  /// 上次的选择没读出来，现在看到的是全部；这时不要替用户决定记到哪一本。
  bool get failed => _failed;

  /// 上次记到哪一本。
  String? get last => _last;

  /// 换过“我付的 / 所有人”才有值；没换过时由看的是哪几本决定。
  bool? get everyone => _everyone;

  Future<void> load(DataSpace space) async {
    if (_space?.id == space.id && _ready) return;
    _space = space;
    _ready = _failed = false;
    _hidden = const {};
    _last = _currency = _everyone = null;
    var hidden = const <String>{};
    String? last;
    try {
      last = await repository.readSetting(lastKey(space));
      final raw = await repository.readSetting(hiddenKey(space));
      if (raw != null) {
        hidden = (jsonDecode(raw) as List).cast<String>().toSet();
      }
    } catch (_) {
      // Everything is shown when the choice cannot be read.
      if (_space?.id == space.id) _failed = true;
    }
    if (_disposed || _space?.id != space.id) return;
    _hidden = hidden;
    _last = last;
    _ready = true;
    _changed();
  }

  bool shows(String book) => !_hidden.contains(book);

  /// [view] 里现在看的账本；全都没选上时当作全选。
  List<LedgerEntity> chosen(LedgerView view) {
    final shown = [
      for (final book in view.books)
        if (shows(book.id)) book,
    ];
    return shown.isEmpty ? view.books : shown;
  }

  var _made = Expando<LedgerLens>();

  /// 现在的看法；一本账都没有时为 null。没有变化时给出的是同一个。
  LedgerLens? of(LedgerView view) {
    if (view.books.isEmpty) return null;
    if (_made[view] case final made?) return made;
    final books = chosen(view), space = _space;
    final who = space == null ? null : people?.of(view, space);
    if (who == null || !who.on) {
      return _made[view] = LedgerLens(view, books: books, currency: _currency);
    }
    final ids = {for (final book in books) book.id};
    // The page that asks may itself look at one book only.
    final mixed = view.allBills.any(
      (bill) => ids.contains(bill.scopeId) && !who.counts(bill),
    );
    // One book kept together is about everyone; anything else is about me.
    final all = _everyone ?? (books.length == 1 && who.shared(books.single.id));
    return _made[view] = LedgerLens(
      view,
      books: books,
      currency: _currency,
      who: all ? null : who.me,
      counts: all || !mixed ? null : who.counts,
      basis: who,
      mixed: mixed,
    );
  }

  void _changed() {
    _made = Expando();
    if (!_disposed) notifyListeners();
  }

  /// 加上或去掉一本；最后一本去不掉，返回 false。
  Future<bool> toggle(LedgerView view, String book) async {
    final now = {for (final one in chosen(view)) one.id};
    if (now.contains(book) && now.length == 1) return false;
    now.contains(book) ? now.remove(book) : now.add(book);
    await _keep(view, now);
    return true;
  }

  Future<void> only(LedgerView view, String book) => _keep(view, {book});
  Future<void> all() => _save(const {});

  Future<void> _keep(LedgerView view, Set<String> shown) => _save({
    for (final book in view.books)
      if (!shown.contains(book.id)) book.id,
  });

  Future<void> _save(Set<String> hidden) async {
    final space = _space;
    if (space == null || setEquals(hidden, _hidden)) return;
    _hidden = hidden;
    _everyone = null;
    _changed();
    await repository.writeSetting(
      hiddenKey(space),
      jsonEncode(hidden.toList()..sort()),
    );
  }

  void see(String currency) {
    if (_currency == currency) return;
    _currency = currency;
    _changed();
  }

  void count({required bool everyone}) {
    if (_everyone == everyone) return;
    _everyone = everyone;
    _changed();
  }

  /// 记住这次记到了哪一本。它没勾上时也勾上，不然像是没记。
  Future<void> wrote(String book) async {
    final space = _space;
    if (space == null) return;
    if (_hidden.contains(book)) await _save(_hidden.difference({book}));
    if (_last == book || _disposed || _space?.id != space.id) return;
    _last = book;
    notifyListeners();
    await repository.writeSetting(lastKey(space), book);
  }

  @override
  void dispose() {
    _disposed = true;
    people?.removeListener(_changed);
    super.dispose();
  }
}
