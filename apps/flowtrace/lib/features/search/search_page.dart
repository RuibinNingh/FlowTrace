import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_query.dart';
import '../../data/people/bill_people.dart';
import '../../data/people/snapshot_search.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/search/bill_search.dart';
import '../../domain/search/note_text.dart';
import '../../ui/ui.dart';
import '../people/people_shell.dart' show dayWords;
import '../people/snapshots_page.dart';
import '../shared/bill_line.dart';
import '../shared/day_slots.dart';
import '../shared/month_list.dart';
import '../transactions/bill_detail_page.dart';
import '../transactions/bill_batch_page.dart';
import '../transactions/bill_image_export_page.dart';
import '../transactions/bill_book_move_page.dart';
import 'search_words.dart';

class SearchPage extends StatefulWidget {
  const SearchPage({
    required this.app,
    required this.space,
    this.initialBookId,
    this.initialFilter,
    this.initialWords = const [],
    this.withinIds,
    this.withinName,
    this.clock,
    super.key,
  });
  final AppController app;
  final DataSpace space;
  final String? initialBookId;
  final BillFilter? initialFilter;

  /// Whole words such as `#出差`, turned into conditions when they can be.
  final List<String> initialWords;

  /// A batch is a hard boundary: changing the keyword or resetting filters
  /// must never select unrelated bills, even from the same date.
  final Set<String>? withinIds;

  /// 这几笔是什么：“午饭”。为 null 时是刚导入的一批。
  final String? withinName;
  final DateTime Function()? clock;
  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  AppPreferences get _preferences => widget.app.preferences.value;
  late final _stream = widget.app.ledger.watch(
    widget.space,
    query: const LedgerQuery(includeArchived: true),
  );
  final _keyword = TextEditingController();
  late BillFilter _filter =
      widget.initialFilter ??
      BillFilter(
        bookIds: widget.initialBookId == null ? null : {widget.initialBookId!},
      );
  late List<String> _waiting = widget.initialWords;

  /// Words the user turned back into plain text; they stay plain while typed.
  final Set<String> _plain = {};
  final Set<String> _selected = {};
  (LedgerView, BillFilter, BillPeople)? _answered;
  late BillQueryResult _result;
  List<(LedgerEntity, int)> _elsewhere = const [];

  /// 没有条件时的那些账：图上的底，和「常记的」从这里来。
  (LedgerView, Set<String>?)? _based;
  _Base _base = _Base.none;

  /// 点了哪个提示，再改字就不算了。
  String? _tip;

  DateTime get _now => widget.clock?.call() ?? DateTime.now();
  bool get _current =>
      mounted &&
      widget.app.space?.id == widget.space.id &&
      !widget.app.switchingSpace;

  @override
  void initState() {
    super.initState();
    _keyword.text = _filter.keyword;
  }

  @override
  void dispose() {
    _keyword.dispose();
    super.dispose();
  }

  // ---------- 条件 ----------

  BillPeople _people(LedgerView view) =>
      widget.app.people.of(view, widget.space);

  SearchVocabulary _vocabulary(LedgerView view) =>
      searchVocabulary(view, _filter.bookIds, now: _now, people: _people(view));

  void _show(BillFilter filter) => setState(() {
    _filter = filter;
    _selected.clear();
  });

  void _setText(String text) => _keyword.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  /// Turns finished words into conditions. The last word is finished once a
  /// space or Enter follows it.
  void _typed(LedgerView view, {bool finished = false, String? tip}) {
    _tip = tip;
    final value = _keyword.value;
    if (!finished && value.composing.isValid && !value.composing.isCollapsed) {
      return _show(_filter.withSearch(keyword: value.text));
    }
    final words = splitSearchText(value.text);
    _plain.retainAll(words);
    final done =
        finished ||
        value.text.isNotEmpty &&
            splitSearchText('${value.text}x').length > words.length;
    final vocabulary = _vocabulary(view);
    var conditions = _filter.conditions;
    final kept = <String>[];
    for (var i = 0; i < words.length; i++) {
      final condition =
          (done || i < words.length - 1) && !_plain.contains(words[i])
          ? recognizeSearchWord(words[i], vocabulary)
          : null;
      if (condition == null) {
        kept.add(words[i]);
      } else {
        conditions = addSearchCondition(conditions, condition);
      }
    }
    if (kept.length != words.length) {
      // A space goes back only if one was typed: the last word may still grow.
      final space = done && !finished && kept.isNotEmpty ? ' ' : '';
      _setText('${kept.join(' ')}$space');
    }
    _show(_filter.withSearch(keyword: _keyword.text, conditions: conditions));
  }

  void _removeCondition(SearchCondition condition, {bool keepWord = false}) {
    _tip = null;
    if (keepWord) {
      _plain.addAll(splitSearchText(condition.word));
      _setText('${'${_keyword.text.trim()} ${condition.word}'.trim()} ');
    }
    _show(
      _filter.withSearch(
        keyword: _keyword.text,
        conditions: [
          for (final value in _filter.conditions)
            if (!identical(value, condition)) value,
        ],
      ),
    );
  }

  void _openBook(LedgerView view, String bookId) {
    final next = searchInBooks(
      _filter,
      view,
      {bookId},
      now: _now,
      people: _people(view),
    );
    _plain.clear();
    _tip = null;
    _setText(next.keyword);
    _show(next);
  }

  Future<void> _filters(LedgerView view) async {
    final value = await showFtSheet<BillFilter>(
      context,
      scrollable: false,
      maxWidth: 580,
      builder: (_) => _FilterEditor(
        app: widget.app,
        space: widget.space,
        view: view,
        initial: _filter,
      ),
    );
    if (value == null || !_current) return;
    // Names mean other categories and tags once the books change.
    final next =
        value.bookIds == null || setEquals(value.bookIds, _filter.bookIds)
        ? value
        : searchInBooks(
            value,
            view,
            value.bookIds!,
            now: _now,
            people: _people(view),
          );
    _setText(next.keyword);
    _show(next);
  }

  /// The filter-sheet part of the current search, without the typed words.
  String? _sheetLabel(String today) {
    final f = _filter;
    final parts = <String>[
      if (f.fromDate != null || f.endDateExclusive != null)
        searchDateLabel(f.fromDate, f.endDateExclusive, today),
    ];
    final others = [
      f.categoryIds,
      f.tagIds,
      f.types,
      f.sources,
      f.amountCurrency,
      f.hasAttachments,
      f.hasTags,
      f.hasAccount,
      f.excludeFromStatistics,
      f.excludeFromBudget,
      f.payerIds,
      f.recorderIds,
    ].nonNulls.length;
    if (others > 0) parts.add('${parts.isEmpty ? '' : '另有 '}$others 项筛选');
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// 点一个提示：换成它的字；再点一次就清空。
  void _use(LedgerView view, String tip) {
    _filter = _filter.withSearch(keyword: '', conditions: const []);
    _plain.clear();
    if (tip == _tip) return _clear(view);
    _setText(tip);
    _typed(view, finished: true, tip: tip);
  }

  void _clear(LedgerView view) {
    _setText('');
    _typed(view);
  }

  void _query(LedgerView view) {
    if (_based case (
      final v,
      final books,
    ) when identical(v, view) && setEquals(books, _filter.bookIds)) {
    } else {
      _based = (view, _filter.bookIds);
      _base = _Base.of(
        queryBills(
          view,
          filter: BillFilter(bookIds: _filter.bookIds),
          withinIds: widget.withinIds,
        ),
        today: _vocabulary(view).today,
      );
    }
    if (_waiting.isNotEmpty) {
      final vocabulary = _vocabulary(view);
      var conditions = _filter.conditions;
      final words = <String>[];
      for (final word in _waiting) {
        final condition = recognizeSearchWord(word, vocabulary);
        if (condition == null) {
          words.add(word);
        } else {
          conditions = addSearchCondition(conditions, condition);
        }
      }
      _waiting = const [];
      _filter = _filter.withSearch(
        keyword: words.join(' '),
        conditions: conditions,
      );
      if (words.isNotEmpty) _keyword.text = _filter.keyword;
    }
    final people = _people(view);
    if (_answered case (final v, final f, final p)
        when identical(v, view) &&
            identical(f, _filter) &&
            identical(p, people)) {
      return;
    }
    _answered = (view, _filter, people);
    _result = queryBills(
      view,
      filter: _filter,
      withinIds: widget.withinIds,
      people: people,
    );
    final searched = _filter.bookIds;
    _elsewhere = [
      if (widget.withinIds == null &&
          searched != null &&
          (_filter.conditions.isNotEmpty || _filter.keyword.trim().isNotEmpty))
        for (final book in view.books)
          if (!searched.contains(book.id))
            if (queryBills(
                  view,
                  filter: searchInBooks(
                    _filter,
                    view,
                    {book.id},
                    now: _now,
                    people: people,
                  ),
                  people: people,
                ).bills.length
                case final count when count > 0)
              (book, count),
    ];
  }

  // ---------- 界面 ----------

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: Listenable.merge([widget.app, widget.app.people]),
    builder: (context, _) => !_current
        ? const FtTopPage(
            title: '搜索账单',
            children: [FtEmpty(title: '账号已切换，请返回当前账本。')],
          )
        : StreamBuilder<LedgerView>(
            stream: _stream,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const FtTopPage(
                  title: '搜索账单',
                  children: [FtEmpty(title: '账单读取失败，请重试。')],
                );
              }
              final view = snapshot.data;
              if (view == null) return const FtTopPage(title: '搜索账单');
              _query(view);
              _selected.retainAll(_result.idSet);
              return _page(view);
            },
          ),
  );

  Widget _page(LedgerView view) {
    final searching =
        _filter.conditions.isNotEmpty || _filter.keyword.trim().isNotEmpty;
    final today = _vocabulary(view).today;
    final sheet = widget.withinIds == null ? _sheetLabel(today) : null;
    final idle = !searching && sheet == null && widget.withinIds == null;
    return FtTopPage(
      listKey: const Key('bill-search-results'),
      back: widget.withinIds != null,
      bar: Row(
        children: [
          Expanded(
            child: FtSearchField(
              fieldKey: const Key('bill-search-keyword'),
              controller: _keyword,
              hint: '搜账单',
              onChanged: (_) => _typed(view),
              onDone: () => _typed(view, finished: true),
              onClear: () => _clear(view),
            ),
          ),
          IconButton(
            tooltip: '组合筛选',
            onPressed: () => _filters(view),
            icon: const Icon(Icons.tune_rounded, size: 21),
          ),
          if (widget.withinIds == null)
            TextButton(
              key: const Key('close-search'),
              onPressed: () => Navigator.maybePop(context),
              style: TextButton.styleFrom(
                foregroundColor: context.ft.onTop,
                padding: const EdgeInsets.symmetric(horizontal: FlowSpace.x1),
                minimumSize: const Size(40, 40),
              ),
              child: const Text('取消'),
            ),
        ],
      ),
      figure: _figure(view, idle),
      picture: _stems(idle),
      options: widget.withinIds != null
          ? null
          : FtOptions<String>(
              options: [for (final tip in _tips(view)) FtOption(tip, tip)],
              selected: _tip,
              onSelected: (tip) => _use(view, tip),
            ),
      bottom: _selected.isEmpty ? null : _actions(),
      slivers: _slivers(view, idle, searching, today, sheet),
    );
  }

  List<String> _tips(LedgerView view) {
    final vocabulary = _vocabulary(view);
    String? first(Iterable<String> names) => names
        .where((name) => name.isNotEmpty && !name.contains(RegExp(r'[\s#]')))
        .firstOrNull;
    final category = first(vocabulary.categories.map((c) => c.name));
    final tag = first(vocabulary.tags.map((t) => t.name));
    return {
      for (final often
          in _base.often
              .where((o) => o.note.length <= 6 && !o.note.contains(' '))
              .take(2))
        often.note,
      if (vocabulary.currency != null) '大于200',
      if (tag != null) '#$tag',
      ?_paidTip(view),
      '上个月${category == null ? '' : ' $category'}',
      '本周 支出',
      '去年',
    }.toList();
  }

  /// 有人一起记时，举一个“阿宁付”的例子。
  String? _paidTip(LedgerView view) {
    final people = _people(view);
    final other = people
        .everyone(_filter.bookIds)
        .where((who) => who.id != people.me)
        .firstOrNull;
    return other == null || other.name.contains(' ') ? null : '${other.name}付';
  }

  Widget _figure(LedgerView view, bool idle) {
    if (idle) {
      return FtTopFigure(
        lead: '想找哪笔',
        text: _paidTip(view) == null
            ? '名字、标签、账户、月份都能搜，几个词用空格隔开'
            : '名字、标签、谁付的、月份都能搜，几个词用空格隔开',
      );
    }
    final count = _result.bills.length;
    if (count == 0) {
      final books = _filter.bookIds;
      final book = books?.length == 1
          ? view.find('book', books!.single)?.name
          : null;
      return FtTopFigure(
        lead: '没有找到',
        text: book == null ? '换个写法，或者少写一个词' : '「$book」里没有，换个写法试试',
      );
    }
    String sum(Money? money) =>
        money == null ? '算不出来' : _preferences.formatMoney(money);
    final totals = _result.totalsByCurrency;
    final words = [
      for (final MapEntry(key: currency, value: total) in totals.entries)
        for (final (type, label) in const [('expense', '支出'), ('income', '收入')])
          if (total.byType.containsKey(type))
            '$label ${totals.length > 1 ? '$currency ' : ''}${sum(total.byType[type])}',
    ];
    final one = totals.length == 1 ? totals.values.single.byType : null;
    final type = one == null
        ? null
        : one.containsKey('expense')
        ? 'expense'
        : one.containsKey('income')
        ? 'income'
        : null;
    final lead = widget.withinIds == null
        ? '$count 笔'
        : '${widget.withinName ?? '这次导入'} $count 笔';
    if (type == null) {
      return FtTopFigure(
        lead: lead,
        text: words.isEmpty ? '都不是收支' : words.join('，'),
      );
    }
    return FtTopFigure(
      lead: lead,
      value: sum(one![type]),
      text: words.length > 1
          ? words.skip(1).join('，')
          : _biggest(view, type) ?? (type == 'income' ? '都是收入' : '都是支出'),
    );
  }

  String? _biggest(LedgerView view, String type) {
    if (_preferences.hideAmounts || _result.bills.length < 2) return null;
    (LedgerEntity, BigInt)? most;
    for (final bill in _result.bills) {
      if (bill.brief.billType != type) continue;
      final minor = Money.fromJson(bill.payload['money']).minor;
      if (most == null || minor > most.$2) most = (bill, minor);
    }
    final day = most?.$1.brief.day;
    if (day == null || day == '9999-12-31') return null;
    final date = businessDate(day);
    final year = date.year == _now.year ? '' : '${date.year}年';
    return '最多的一笔是$year${date.month}月${date.day}日的'
        '${BillLine.present(view, most!.$1, _preferences).title}';
  }

  Widget _stems(bool idle) => FtStems(
    slots: _base.days.slots,
    ticks: _base.days.ticks,
    label: idle ? '每笔账落在哪些日子' : '找到的账落在哪些日子',
    stems: _base.stems(_result, strong: !idle, flat: _preferences.hideAmounts),
  );

  // ---------- 正文 ----------

  List<Widget> _slivers(
    LedgerView view,
    bool idle,
    bool searching,
    String today,
    String? sheet,
  ) {
    final words = splitSearchText(_filter.keyword);
    return [
      SliverList.list(
        children: [
          if (_filter.conditions.isNotEmpty || sheet != null)
            _conditions(today, sheet),
          if (_result.issues.isNotEmpty)
            const FtBanner(message: '部分账单信息不完整，未计入合计。'),
          if (idle && _base.often.isNotEmpty) _often(view),
          if (_result.bills.isEmpty) _empty(searching || sheet != null),
        ],
      ),
      ...monthSlivers(
        context,
        dates: _result.dates,
        today: today,
        line: (i, dense) => _line(view, _result.bills[i], words, dense: dense),
      ),
      if (!idle && widget.withinIds == null)
        if (findSnapshots(widget.app.people, view, _filter) case final kept
            when kept.isNotEmpty)
          SliverToBoxAdapter(child: _snapshots(view, kept, today)),
      if (_elsewhere.isNotEmpty)
        SliverToBoxAdapter(
          child: FtBlock(
            '别的账本里也有',
            children: [
              for (final (book, count) in _elsewhere)
                FtListItem(
                  key: ValueKey('search-elsewhere-${book.id}'),
                  title: book.name,
                  value: '$count 笔，去看看',
                  onTap: () => _openBook(view, book.id),
                ),
            ],
          ),
        ),
    ];
  }

  bool _allKept = false;

  /// 退出的人留下的快照，排在最后，不进上面的合计。
  Widget _snapshots(LedgerView view, List<FoundSnapshot> kept, String today) {
    final people = _people(view), few = _allKept ? kept : kept.take(20);
    return FtBlock(
      '退出的人留下的快照',
      note: '${kept.length} 笔，没算进上面',
      children: [
        for (final (:book, :gone, :bill) in few)
          SnapshotLine(
            key: ValueKey('search-snapshot-${bill.id}'),
            bill: bill,
            by: snapshotOwner(people, gone),
            when: dayWords(bill.day, today),
            preferences: _preferences,
            currency: book.payload['currency'] as String? ?? 'CNY',
            onTap: () => showSnapshot(
              context,
              preferences: _preferences,
              people: people,
              book: book.id,
              bill: bill,
              by: snapshotOwner(people, gone),
              today: today,
            ),
          ),
        if (few.length < kept.length)
          FtDoing(
            children: [
              FtButton.quiet(
                '看全部 ${kept.length} 笔',
                onPressed: () => setState(() => _allKept = true),
              ),
            ],
          ),
      ],
    );
  }

  Widget _often(LedgerView view) => FtBlock(
    '常记的',
    children: [
      for (final often in _base.often.take(8))
        FtLine(
          title: often.note,
          note: '${often.count} 次',
          amount: often.total == null
              ? ''
              : _preferences.formatMoney(often.total!),
          yuan: _preferences.hideAmounts || often.total == null
              ? 0
              : yuanOf(often.total!),
          onTap: () {
            _setText(often.note);
            _typed(view, finished: true);
          },
        ),
    ],
  );

  Widget _conditions(String today, String? sheet) => FtPad(
    top: FlowSpace.x1,
    bottom: FlowSpace.x2,
    child: Wrap(
      spacing: FlowSpace.x2,
      runSpacing: FlowSpace.x2,
      children: [
        for (final condition in _filter.conditions)
          if (searchConditionLabel(condition, today) case (
            final label,
            final hint,
          ))
            FtConditionChip(
              label,
              key: ValueKey('search-condition-${condition.word}'),
              hint: hint,
              onTap: () => _removeCondition(condition, keepWord: true),
              onRemove: () => _removeCondition(condition),
            ),
        if (sheet != null)
          FtConditionChip(
            sheet,
            key: const Key('search-condition-sheet'),
            onRemove: () => _show(
              BillFilter(
                bookIds: _filter.bookIds,
                keyword: _filter.keyword,
                conditions: _filter.conditions,
              ),
            ),
          ),
      ],
    ),
  );

  Widget _empty(bool filtered) => FtEmpty(
    title: !filtered ? '这里还没有账单' : '没有找到',
    message: !filtered
        ? null
        : _filter.conditions.isEmpty
        ? '换个词试试，或者调整筛选。'
        : '去掉一个条件再试试。',
  );

  Widget _actions() => FtSelectionBar(
    label: '已选 ${_selected.length} 笔',
    onClear: () => setState(_selected.clear),
    actions: [
      FtButton(
        '批量维护',
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute<bool>(
              builder: (_) => BillBatchPage(
                app: widget.app,
                space: widget.space,
                ids: Set.unmodifiable(_selected),
              ),
            ),
          );
          if (_current) setState(_selected.clear);
        },
      ),
      FtButton.quiet(
        '移动到账本',
        key: const Key('move-selected-bills'),
        onPressed: () async {
          final saved = await Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (_) => BillBookMovePage(
                app: widget.app,
                space: widget.space,
                ids: Set.unmodifiable(_selected),
              ),
            ),
          );
          if (_current && saved == true) setState(_selected.clear);
        },
        icon: Icons.drive_file_move_outlined,
      ),
      FtButton.quiet(
        '导出图片',
        key: const Key('export-selected-images'),
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => BillImageExportPage(
              app: widget.app,
              space: widget.space,
              ids: Set.unmodifiable(_selected),
            ),
          ),
        ),
        icon: Icons.download_outlined,
      ),
      if (_selected.length < _result.bills.length)
        FtButton.text(
          '选择全部匹配',
          onPressed: () => setState(() => _selected.addAll(_result.ids)),
        ),
    ],
  );

  Widget _line(
    LedgerView view,
    LedgerEntity bill,
    List<String> words, {
    required bool dense,
  }) {
    void toggle() => setState(() {
      if (!_selected.remove(bill.id)) _selected.add(bill.id);
    });
    return BillLine(
      key: ValueKey('search-bill-${bill.id}'),
      view: view,
      bill: bill,
      preferences: _preferences,
      currency:
          view.find('book', bill.scopeId)?.payload['currency'] as String? ??
          'CNY',
      words: words,
      people: widget.app.people.of(view, widget.space),
      full: true,
      dense: dense,
      fresh: widget.withinIds != null && widget.withinName == null,
      selected: _selected.isEmpty ? null : _selected.contains(bill.id),
      onLongPress: () => setState(() => _selected.add(bill.id)),
      onTap: _selected.isNotEmpty
          ? toggle
          : () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => BillDetailPage(
                  app: widget.app,
                  space: widget.space,
                  entityId: bill.id,
                ),
              ),
            ),
    );
  }
}

typedef _Often = ({String note, int count, Money? total});

/// All bills of the searched books: how long the time line is, and which notes
/// come back most.
final class _Base {
  const _Base._(this.days, this.often);
  static final none = _Base._(DaySlots.none, const []);

  factory _Base.of(BillQueryResult all, {required String today}) {
    final notes = <String, (int, Money?)>{};
    String? first;
    var last = today;
    for (final (i, bill) in all.bills.indexed) {
      final day = all.dates[i];
      if (day != '9999-12-31') {
        if (first == null || day.compareTo(first) < 0) first = day;
        if (day.compareTo(last) > 0) last = day;
      }
      final p = bill.payload, type = p['bill_type'];
      if (type != 'expense' && type != 'income') continue;
      final note = noteLine(p['note'] as String? ?? '');
      if (note.isEmpty) continue;
      final money = Money.fromJson(p['money']);
      final (count, total) = notes[note] ?? (0, null);
      notes[note] = (
        count + 1,
        count == 0
            ? money
            : total == null || total.currency != money.currency
            ? null
            : Money(
                money.currency,
                money.currencyScale,
                total.minor + money.minor,
              ),
      );
    }
    final often = [
      for (final MapEntry(key: note, value: (count, total)) in notes.entries)
        if (count > 1) (note: note, count: count, total: total),
    ]..sort((a, b) => b.count.compareTo(a.count));
    return _Base._(
      first == null ? DaySlots.none : DaySlots(first, last),
      often.take(20).toList(),
    );
  }

  final DaySlots days;
  final List<_Often> often;

  List<FtStem> stems(
    BillQueryResult result, {
    required bool strong,
    required bool flat,
  }) => [
    for (final (i, bill) in result.bills.indexed)
      if (result.dates[i] != '9999-12-31')
        (
          slot: days.of(result.dates[i]),
          size: DaySlots.sizeOf(
            yuanOf(Money.fromJson(bill.payload['money'])),
            flat: flat,
          ),
          strong: strong,
        ),
  ];
}

class _FilterEditor extends StatefulWidget {
  const _FilterEditor({
    required this.app,
    required this.space,
    required this.view,
    required this.initial,
  });
  final AppController app;
  final DataSpace space;
  final LedgerView view;
  final BillFilter initial;
  @override
  State<_FilterEditor> createState() => _FilterEditorState();
}

class _FilterEditorState extends State<_FilterEditor> {
  bool _revealAmounts = false;
  late bool _wasHidden;
  bool get _concealAmounts =>
      widget.app.preferences.value.hideAmounts && !_revealAmounts;

  void _privacyChanged() {
    final hidden = widget.app.preferences.value.hideAmounts;
    if (_wasHidden != hidden && mounted) {
      setState(() {
        _wasHidden = hidden;
        _revealAmounts = false;
      });
    }
  }

  late final TextEditingController _minimum, _maximum;
  late String? _from, _end, _currency;
  late Set<String> _books, _categories, _tags, _types, _sources;
  late Set<String> _payers, _recorders;
  late bool? _pictures, _hasTags, _hasAccount, _statistics, _budget;
  late bool _allTags, _descendants;
  String? _error;
  @override
  void initState() {
    super.initState();
    final f = widget.initial;
    _wasHidden = widget.app.preferences.value.hideAmounts;
    widget.app.preferences.addListener(_privacyChanged);
    _minimum = TextEditingController(text: f.minAmount?.display() ?? '');
    _maximum = TextEditingController(text: f.maxAmount?.display() ?? '');
    _from = f.fromDate;
    _end = f.endDateExclusive;
    _currency = f.currency ?? f.amountCurrency;
    _books = {...?f.bookIds};
    _categories = {...?f.categoryIds};
    _tags = {...?f.tagIds};
    _types = {...?f.types};
    _sources = {...?f.sources};
    _payers = {...?f.payerIds};
    _recorders = {...?f.recorderIds};
    _pictures = f.hasAttachments;
    _hasTags = f.hasTags;
    _hasAccount = f.hasAccount;
    _statistics = f.excludeFromStatistics;
    _budget = f.excludeFromBudget;
    _allTags = f.allTags;
    _descendants = f.includeDescendants;
  }

  @override
  void dispose() {
    widget.app.preferences.removeListener(_privacyChanged);
    _minimum.dispose();
    _maximum.dispose();
    super.dispose();
  }

  Widget _tri(String label, bool? value, void Function(bool?) changed) =>
      DropdownButtonFormField<String>(
        key: ValueKey('$label:$value'),
        initialValue: value == null
            ? 'any'
            : value
            ? 'yes'
            : 'no',
        decoration: InputDecoration(labelText: label),
        items: const [
          DropdownMenuItem(value: 'any', child: Text('不限')),
          DropdownMenuItem(value: 'yes', child: Text('是')),
          DropdownMenuItem(value: 'no', child: Text('否')),
        ],
        onChanged: (v) =>
            setState(() => changed(v == 'any' ? null : v == 'yes')),
      );
  Widget _chips(
    String title,
    Map<String, String> values,
    Set<String> selected,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: FlowText.bodyStrong),
      const SizedBox(height: 8),
      Wrap(
        spacing: FlowSpace.x2,
        runSpacing: FlowSpace.x2,
        children: [
          for (final e in values.entries)
            FtFilterChip(
              e.value,
              selected: selected.contains(e.key),
              onTap: () => setState(() {
                if (!selected.remove(e.key)) selected.add(e.key);
              }),
            ),
        ],
      ),
      const SizedBox(height: 16),
    ],
  );

  /// 谁付的、谁记的；没有别人时不出现。
  List<Widget> _whose() {
    final people = widget.app.people.of(widget.view, widget.space);
    final everyone = people.everyone(null);
    if (everyone.length < 2) return const [];
    final members = {
      for (final book in people.info!.books.values)
        for (final member in book.members) member.userId,
    };
    return [
      _chips('谁付的', {
        for (final who in everyone) who.id: who.name,
        '': '没写',
      }, _payers),
      _chips('谁记的', {
        for (final who in everyone)
          if (members.contains(who.id)) who.id: who.name,
      }, _recorders),
    ];
  }

  Future<void> _date(bool end) async {
    final current = end ? _end : _from;
    final picked = await showDatePicker(
      context: context,
      initialDate: current == null
          ? DateTime.now()
          : end
          ? businessDate(current).subtract(const Duration(days: 1))
          : businessDate(current),
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
    );
    if (picked != null && mounted) {
      setState(() {
        if (end) {
          _end = isoBusinessDate(picked.add(const Duration(days: 1)));
        } else {
          _from = isoBusinessDate(picked);
        }
      });
    }
  }

  void _apply() {
    try {
      Money? amount(TextEditingController c) {
        if (c.text.trim().isEmpty) return null;
        if (_currency == null) {
          throw const DomainError('query.currency_required');
        }
        return parseDisplay(
          c.text.trim(),
          _currency!,
          currencyScales[_currency]!,
        );
      }

      final filter = BillFilter(
        fromDate: _from,
        endDateExclusive: _end,
        keyword: widget.initial.keyword,
        conditions: widget.initial.conditions,
        bookIds: _books.isEmpty ? null : _books,
        categoryIds: _categories.isEmpty ? null : _categories,
        includeDescendants: _descendants,
        tagIds: _tags.isEmpty ? null : _tags,
        allTags: _allTags,
        currency: _currency,
        minAmount: amount(_minimum),
        maxAmount: amount(_maximum),
        hasAttachments: _pictures,
        hasTags: _hasTags,
        hasAccount: _hasAccount,
        sources: _sources.isEmpty ? null : _sources,
        types: _types.isEmpty ? null : _types,
        excludeFromStatistics: _statistics,
        excludeFromBudget: _budget,
        payerIds: _payers.isEmpty ? null : _payers,
        recorderIds: _recorders.isEmpty ? null : _recorders,
      );
      Navigator.pop(context, filter);
    } catch (_) {
      setState(() => _error = '请核对日期范围、金额上下限和币种精度。');
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) {
      if (widget.app.space?.id != widget.space.id ||
          widget.app.switchingSpace) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Text('账号已切换。'),
        );
      }
      return Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 20,
        ),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * .8,
          child: Column(
            children: [
              Row(
                children: [
                  Text('组合筛选', style: FlowText.title),
                  const Spacer(),
                  TextButton(
                    onPressed: () => Navigator.pop(context, BillFilter()),
                    child: const Text('重置'),
                  ),
                ],
              ),
              Expanded(
                child: ListView(
                  children: [
                    Wrap(
                      spacing: 8,
                      children: [
                        ActionChip(
                          label: Text(_from ?? '开始日期'),
                          onPressed: () => _date(false),
                        ),
                        ActionChip(
                          label: Text(
                            _end == null
                                ? '截止日期'
                                : isoBusinessDate(
                                    businessDate(
                                      _end!,
                                    ).subtract(const Duration(days: 1)),
                                  ),
                          ),
                          onPressed: () => _date(true),
                        ),
                        if (_from != null || _end != null)
                          ActionChip(
                            label: const Text('清除日期'),
                            onPressed: () => setState(() {
                              _from = _end = null;
                            }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _chips('账本', {
                      for (final b in widget.view.books) b.id: b.name,
                    }, _books),
                    _chips('类型', billTypeNames, _types),
                    ..._whose(),
                    _chips('分类', {
                      for (final c in widget.view.categories) c.id: c.name,
                    }, _categories),
                    FtSwitchItem(
                      title: '分类包含二级分类',
                      value: _descendants,
                      onChanged: (v) => setState(() => _descendants = v),
                    ),
                    _chips('标签', {
                      for (final t in widget.view.tags.where(
                        (t) => t.payload['kind'] != 'group',
                      ))
                        t.id: t.name,
                    }, _tags),
                    FtSwitchItem(
                      title: '必须同时具有所选标签',
                      value: _allTags,
                      onChanged: (v) => setState(() => _allTags = v),
                    ),
                    DropdownButtonFormField<String>(
                      initialValue: _currency ?? '',
                      decoration: const InputDecoration(labelText: '金额币种'),
                      items: [
                        const DropdownMenuItem(value: '', child: Text('不限币种')),
                        for (final c in currencyScales.keys)
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) =>
                          setState(() => _currency = v == '' ? null : v),
                    ),
                    const SizedBox(height: 12),
                    if (widget.app.preferences.value.hideAmounts)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          key: const Key('filter-reveal-amounts'),
                          onPressed: () =>
                              setState(() => _revealAmounts = !_revealAmounts),
                          icon: Icon(
                            _revealAmounts
                                ? Icons.visibility
                                : Icons.visibility_off,
                          ),
                          label: Text(_revealAmounts ? '隐藏本次筛选金额' : '显示本次筛选金额'),
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _minimum,
                            key: const Key('filter-minimum'),
                            obscureText: _concealAmounts,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: '最小金额',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _maximum,
                            key: const Key('filter-maximum'),
                            obscureText: _concealAmounts,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: '最大金额',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _tri('有图片', _pictures, (v) => _pictures = v),
                    const SizedBox(height: 12),
                    _tri('有标签', _hasTags, (v) => _hasTags = v),
                    const SizedBox(height: 12),
                    _tri('关联账户', _hasAccount, (v) => _hasAccount = v),
                    const SizedBox(height: 12),
                    _tri('不计入收支统计', _statistics, (v) => _statistics = v),
                    const SizedBox(height: 12),
                    _tri('不计入预算', _budget, (v) => _budget = v),
                    const SizedBox(height: 16),
                    _chips('来源', const {
                      'manual': '手动',
                      'import': '导入',
                      'recurring': '周期',
                      'installment': '分期',
                      'auto': '自动',
                    }, _sources),
                  ],
                ),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: FlowText.caption.copyWith(color: context.ft.danger),
                ),
              SizedBox(
                width: double.infinity,
                child: FtButton('应用筛选', onPressed: _apply),
              ),
            ],
          ),
        ),
      );
    },
  );
}
