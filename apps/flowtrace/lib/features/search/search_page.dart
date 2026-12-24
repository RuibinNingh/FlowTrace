import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/config/data_space.dart';
import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_query.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/search/bill_search.dart';
import '../../ui/ui.dart';
import '../shared/money_format.dart';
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
  (LedgerView, BillFilter)? _answered;
  late BillQueryResult _result;
  List<(LedgerEntity, int)> _elsewhere = const [];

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
  void _typed(LedgerView view, {bool finished = false}) {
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
    final vocabulary = searchVocabulary(view, _filter.bookIds, now: _now);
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
    final next = searchInBooks(_filter, view, {bookId}, now: _now);
    _plain.clear();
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
        : searchInBooks(value, view, value.bookIds!, now: _now);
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
    ].nonNulls.length;
    if (others > 0) parts.add('${parts.isEmpty ? '' : '另有 '}$others 项筛选');
    return parts.isEmpty ? null : parts.join(' · ');
  }

  void _query(LedgerView view) {
    if (_waiting.isNotEmpty) {
      final vocabulary = searchVocabulary(view, _filter.bookIds, now: _now);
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
    if (_answered case (
      final v,
      final f,
    ) when identical(v, view) && identical(f, _filter)) {
      return;
    }
    _answered = (view, _filter);
    _result = queryBills(view, filter: _filter, withinIds: widget.withinIds);
    final searched = _filter.bookIds;
    _elsewhere = [
      if (widget.withinIds == null &&
          searched != null &&
          (_filter.conditions.isNotEmpty || _filter.keyword.trim().isNotEmpty))
        for (final book in view.books)
          if (!searched.contains(book.id))
            if (queryBills(
                  view,
                  filter: searchInBooks(_filter, view, {book.id}, now: _now),
                ).bills.length
                case final count when count > 0)
              (book, count),
    ];
  }

  // ---------- 界面 ----------

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.app,
    builder: (context, _) => Scaffold(
      appBar: FtTopBar(title: widget.withinIds == null ? '搜索账单' : '这次导入的账单'),
      body: !_current
          ? const Center(child: Text('账号已切换，请返回当前账本。'))
          : StreamBuilder<LedgerView>(
              stream: _stream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(child: Text('账单读取失败，请重试。'));
                }
                final view = snapshot.data;
                if (view == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                _query(view);
                _selected.retainAll(_result.idSet);
                final rows = _rows(view);
                return FtReadable(
                  child: Column(
                    children: [
                      _field(view),
                      if (_selected.isNotEmpty) _actions(),
                      Expanded(
                        child: ListView.builder(
                          key: const Key('bill-search-results'),
                          padding: const EdgeInsets.only(bottom: FlowSpace.x8),
                          itemCount: rows.length,
                          itemBuilder: (context, index) => rows[index](),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    ),
  );

  Widget _field(LedgerView view) => Padding(
    padding: ftPagePadding(context, top: FlowSpace.x3, bottom: FlowSpace.x2),
    child: Row(
      children: [
        Expanded(
          child: TextField(
            key: const Key('bill-search-keyword'),
            controller: _keyword,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: '备注、分类、标签、账户或金额',
            ),
            onChanged: (_) => _typed(view),
            onEditingComplete: () => _typed(view, finished: true),
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          tooltip: '组合筛选',
          onPressed: () => _filters(view),
          icon: const Icon(Icons.filter_alt_outlined),
        ),
      ],
    ),
  );

  /// Everything below the search box, one builder per line, so that long
  /// results are only built as they scroll into view.
  List<Widget Function()> _rows(LedgerView view) {
    final searching =
        _filter.conditions.isNotEmpty || _filter.keyword.trim().isNotEmpty;
    final today = searchVocabulary(view, _filter.bookIds, now: _now).today;
    final sheet = widget.withinIds == null ? _sheetLabel(today) : null;
    final words = splitSearchText(_filter.keyword);
    final rows = <Widget Function()>[
      if (_filter.conditions.isNotEmpty || sheet != null)
        () => _conditions(today, sheet),
      if (!searching && sheet == null && widget.withinIds == null)
        () => _examples(view),
      () => _summary(),
      if (_result.issues.isNotEmpty)
        () => const FtBanner(message: '部分账单信息不完整，未计入合计。'),
      if (_result.bills.isEmpty) () => _empty(view, searching || sheet != null),
    ];
    String? day;
    for (final (index, bill) in _result.bills.indexed) {
      final date = _result.dates[index];
      if (date != day) {
        day = date;
        rows.add(
          () => FtDayHeader(
            title: date == '9999-12-31'
                ? '未定日期'
                : searchDateLabel(
                    date,
                    isoBusinessDate(
                      businessDate(date).add(const Duration(days: 1)),
                    ),
                    today,
                  ),
            caption: date == '9999-12-31'
                ? null
                : '周${'一二三四五六日'[businessDate(date).weekday - 1]}',
          ),
        );
      }
      rows.add(() => _billRow(view, bill, words));
    }
    for (final (book, count) in _elsewhere) {
      rows.add(
        () => FtGroup(
          padding: ftPagePadding(context, top: FlowSpace.x4),
          children: [
            FtListItem(
              key: ValueKey('search-elsewhere-${book.id}'),
              title: '「${book.name}」里有 $count 笔',
              value: '去看看',
              onTap: () => _openBook(view, book.id),
            ),
          ],
        ),
      );
    }
    return rows;
  }

  Widget _conditions(String today, String? sheet) => Padding(
    padding: ftPagePadding(context, top: FlowSpace.x1, bottom: FlowSpace.x2),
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

  Widget _examples(LedgerView view) {
    final vocabulary = searchVocabulary(view, _filter.bookIds, now: _now);
    final category = vocabulary.categories
        .where((c) => c.name.isNotEmpty && !c.name.contains(' '))
        .firstOrNull;
    final tag = vocabulary.tags
        .where((t) => t.name.isNotEmpty && !t.name.contains(' '))
        .firstOrNull;
    final examples = [
      '上个月${category == null ? '' : ' ${category.name}'}${vocabulary.currency == null ? '' : ' 大于100'}',
      if (tag != null) '#${tag.name}',
      '本周 支出',
      '去年',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FtSectionHeader(
          '可以这样搜',
          padding: ftPagePadding(
            context,
            top: FlowSpace.x3,
            bottom: FlowSpace.x2,
          ),
        ),
        FtChipRow(
          children: [
            for (final example in examples)
              FtPillButton(
                example,
                onTap: () {
                  _setText(example);
                  _typed(view, finished: true);
                },
              ),
          ],
        ),
        Padding(
          padding: ftPagePadding(context, top: FlowSpace.x3),
          child: Text(
            '用空格隔开，会同时满足。日期、金额、分类和标签会自动变成条件。',
            style: FlowText.captionSmall.copyWith(color: context.ft.ink2),
          ),
        ),
      ],
    );
  }

  Widget _summary() {
    final t = context.ft;
    final small = FlowText.caption.copyWith(color: t.ink2);
    final strong = FlowText.section.copyWith(
      color: t.ink,
      fontFeatures: FlowText.tabular,
    );
    String sum(Money? money) =>
        money == null ? '不可用' : _preferences.formatMoney(money);
    final many = _result.totalsByCurrency.length > 1;
    return Padding(
      padding: ftPagePadding(context, top: FlowSpace.x3, bottom: FlowSpace.x1),
      child: Wrap(
        spacing: FlowSpace.x4,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text.rich(
            TextSpan(
              text: '共 ',
              children: [
                TextSpan(text: '${_result.bills.length}', style: strong),
                const TextSpan(text: ' 笔'),
              ],
            ),
            style: small,
          ),
          for (final MapEntry(key: currency, value: totals)
              in _result.totalsByCurrency.entries)
            for (final (type, label) in const [
              ('expense', '支出'),
              ('income', '收入'),
            ])
              if (totals.byType.containsKey(type))
                Text.rich(
                  TextSpan(
                    text: many ? '$label $currency ' : '$label ',
                    children: [
                      TextSpan(text: sum(totals.byType[type]), style: strong),
                    ],
                  ),
                  style: small,
                ),
          if (_result.bills.isNotEmpty)
            Text(
              _selected.isEmpty ? '长按选择多笔' : '已选 ${_selected.length} 笔',
              style: small,
            ),
        ],
      ),
    );
  }

  Widget _empty(LedgerView view, bool filtered) {
    final books = _filter.bookIds;
    final book = books?.length == 1
        ? view.find('book', books!.single)?.name
        : null;
    return FtEmpty(
      title: book == null ? '没有找到' : '「$book」里没有找到',
      message: !filtered
          ? '这里还没有账单。'
          : _filter.conditions.isEmpty
          ? '换个词试试，或者调整筛选。'
          : '去掉一个条件再试试。',
    );
  }

  Widget _actions() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: ftPagePadding(context, bottom: FlowSpace.x2),
    child: Row(
      children: [
        FtTextAction(
          '选择全部匹配',
          onPressed: () => setState(() => _selected.addAll(_result.ids)),
        ),
        FtButton.text('取消选择', onPressed: () => setState(_selected.clear)),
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
        const SizedBox(width: FlowSpace.x2),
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
        const SizedBox(width: FlowSpace.x2),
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
      ],
    ),
  );

  Widget _billRow(LedgerView view, LedgerEntity bill, List<String> words) {
    final payload = bill.payload, type = payload['bill_type'];
    final money = Money.fromJson(payload['money']);
    final category = payload['category_id'] == null
        ? null
        : view.find('category', payload['category_id'] as String);
    final name = category?.name ?? billTypeNames[type] ?? '未分类';
    final parent = category?.payload['parent_id'];
    final presentation = BillPresentation.create(
      preferences: _preferences,
      category: name,
      note: payload['note'] as String? ?? '',
      searchWords: words,
      parentCategory: parent is String
          ? view.find('category', parent)?.name
          : null,
    );
    final accountId = payload['account_id'] ?? payload['from_account_id'];
    final subtitle = [
      ?presentation.subtitle,
      if (accountId is String) ?view.find('account', accountId)?.name,
    ].where((part) => part.isNotEmpty).join(' · ');
    final tone = MoneyFormat.tone(type);
    final selected = _selected.contains(bill.id);
    void toggle() => setState(() {
      if (!_selected.remove(bill.id)) _selected.add(bill.id);
    });
    return FtLedgerRow(
      key: ValueKey('search-bill-${bill.id}'),
      leading: _selected.isNotEmpty
          ? Checkbox(value: selected, onChanged: (_) => toggle())
          : !_preferences.showCategoryIcons
          ? null
          : FtGlyph.of(
              name,
              glyph: category?.payload['glyph'] as String?,
              tone: type == 'income' ? FtGlyphTone.income : FtGlyphTone.neutral,
            ),
      title: presentation.title,
      titleMarks: searchHighlights(presentation.title, words),
      subtitle: subtitle.isEmpty ? null : subtitle,
      subtitleMarks: searchHighlights(subtitle, words),
      tags: [
        for (final id in payload['tag_ids'] as List? ?? const [])
          ?view.find('tag', id as String)?.name,
      ],
      trailing: FtAmount(
        MoneyFormat.signed(
          _preferences,
          money,
          type,
          bookCurrency:
              view.find('book', bill.scopeId)?.payload['currency'] as String?,
        ),
        tone: tone,
        color: MoneyFormat.colorOverride(context, _preferences, tone),
      ),
      highlight: widget.withinIds != null,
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
