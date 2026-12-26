import '../../core/money/currency_catalog.dart';
import '../../data/ledger/ledger_models.dart';
import '../../data/ledger/ledger_query.dart';
import '../../data/people/bill_people.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/ledger/timezone_rules.dart';
import '../../domain/search/bill_search.dart';

/// What typed words may refer to in [bookIds] (every book when null).
SearchVocabulary searchVocabulary(
  LedgerView view,
  Set<String>? bookIds, {
  required DateTime now,
  BillPeople? people,
}) {
  final books = [
    for (final book in view.books)
      if (bookIds == null || bookIds.contains(book.id)) book.payload,
  ];
  final single = books.length == 1 ? books.single : null;
  String today;
  try {
    today = instantBusinessDate(
      now.toUtc().toIso8601String(),
      single?['timezone'] as String? ?? 'Asia/Shanghai',
    );
  } on Object {
    today = isoBusinessDate(DateTime.utc(now.year, now.month, now.day));
  }
  final currencies = {for (final book in books) book['currency'] as String};
  final currency = currencies.length == 1 ? currencies.single : null;
  bool inside(LedgerEntity entity) =>
      bookIds == null || bookIds.contains(entity.scopeId);
  return SearchVocabulary(
    today: today,
    monthStartDay: single?['month_start_day'] as int? ?? 1,
    currency: currency,
    currencyScale: currency == null ? null : currencyScales[currency],
    categories: [
      for (final category in view.categories)
        if (inside(category)) (id: category.id, name: category.name),
    ],
    tags: [
      for (final tag in view.allTags)
        if (inside(tag) && tag.payload['kind'] != 'group')
          (id: tag.id, name: tag.name),
    ],
    people: people == null || !people.on
        ? const []
        : [...people.everyone(bookIds), (id: '', name: '没写谁')],
  );
}

/// The same search in other books: names there have other identifiers, so
/// every recognized word is looked up again.
BillFilter searchInBooks(
  BillFilter filter,
  LedgerView view,
  Set<String> bookIds, {
  required DateTime now,
  BillPeople? people,
}) {
  final vocabulary = searchVocabulary(view, bookIds, now: now, people: people);
  var conditions = const <SearchCondition>[];
  final words = <String>[];
  for (final condition in filter.conditions) {
    final found = recognizeSearchWord(condition.word, vocabulary);
    if (found == null) {
      words.add(condition.word);
    } else {
      conditions = addSearchCondition(conditions, found);
    }
  }
  if (filter.keyword.trim().isNotEmpty) words.add(filter.keyword.trim());
  return filter.withSearch(
    keyword: words.join(' '),
    conditions: conditions,
    bookIds: bookIds,
  );
}

String _day(DateTime day, int year) =>
    '${day.year == year ? '' : '${day.year}年'}${day.month}月${day.day}日';

/// “11月1日 – 11月30日”；[end] 不包含在内。
String searchDateLabel(String? start, String? end, String today) {
  final year = businessDate(today).year;
  final from = start == null ? null : businessDate(start);
  final last = end == null
      ? null
      : businessDate(end).subtract(const Duration(days: 1));
  if (from != null && last != null) {
    return from == last
        ? _day(from, year)
        : '${_day(from, year)} – ${_day(last, from.year == last.year ? year : 0)}';
  }
  return from != null ? '${_day(from, year)} 起' : '到 ${_day(last!, year)}';
}

/// What a recognized condition says, and the original word when that differs.
(String, String?) searchConditionLabel(
  SearchCondition condition,
  String today,
) {
  final word = foldSearchText(condition.word);
  switch (condition.kind) {
    case SearchConditionKind.date:
      final label = searchDateLabel(
        condition.fromDate,
        condition.endDateExclusive,
        today,
      );
      return (label, label == condition.word ? null : condition.word);
    case SearchConditionKind.amount:
      for (final (prefix, text) in const [
        ('>=', '至少'),
        ('<=', '最多'),
        ('>', '大于'),
        ('<', '小于'),
        ('超过', '大于'),
        ('低于', '小于'),
        ('大于', '大于'),
        ('小于', '小于'),
      ]) {
        if (word.startsWith(prefix)) {
          return ('$text ${word.substring(prefix.length)}', null);
        }
      }
      return (
        word.replaceFirstMapped(
          RegExp(r'[-~到至]|以上|以下|以内'),
          (match) => match[0]!.length == 2 ? ' ${match[0]}' : ' 到 ',
        ),
        null,
      );
    case SearchConditionKind.tag:
      return ('#${condition.word.substring(1)}', null);
    case SearchConditionKind.category ||
        SearchConditionKind.type ||
        SearchConditionKind.payer ||
        SearchConditionKind.recorder:
      return (condition.word, null);
  }
}
