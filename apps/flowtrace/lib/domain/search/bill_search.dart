/// Shared search rules, defined by contracts/search-v1.md. The server keeps an
/// equivalent implementation; both run contracts/fixtures/search/cases.json.
library;

import '../../core/money/money.dart';
import '../ledger/calendar_rules.dart';

/// Display names of bill types. They are searchable as ordinary text.
const billTypeNames = <String, String>{
  'income': '收入',
  'expense': '支出',
  'transfer': '转账',
  'credit_repayment': '信用卡还款',
  'loan_borrow': '借入',
  'loan_lend': '借出',
  'loan_collect': '收回',
  'loan_repay': '还款',
  'refund': '退款',
  'reimbursement': '报销',
  'balance_adjustment': '余额调整',
};

const _typeWords = <String, String>{
  '支出': 'expense',
  '收入': 'income',
  '转账': 'transfer',
  '退款': 'refund',
  '报销': 'reimbursement',
};

final _space = RegExp('[ \\t\\r\\n\\u00a0\\u3000]+');

List<String> splitSearchText(String text) =>
    text.split(_space).where((word) => word.isNotEmpty).toList();

/// Lowercases and narrows full-width ASCII one UTF-16 unit at a time, so an
/// offset in the result is also an offset in the original text.
String foldSearchText(String text) {
  final units = List<int>.of(text.codeUnits);
  for (var i = 0; i < units.length; i++) {
    var unit = units[i];
    if (unit >= 0xff01 && unit <= 0xff5e) unit -= 0xfee0;
    if (unit >= 0x41 && unit <= 0x5a) {
      unit += 0x20;
    } else if (unit >= 0x80 && unit < 0x2e80 && unit != 0x130) {
      final lower = String.fromCharCode(unit).toLowerCase();
      if (lower.length == 1) unit = lower.codeUnitAt(0);
    }
    units[i] = unit;
  }
  return String.fromCharCodes(units);
}

/// The form a plain word is matched in. A leading `#` is only a hint that the
/// user means a tag, so it does not have to be present in the text.
String searchNeedle(String word) {
  final folded = foldSearchText(word);
  return folded.length > 1 && folded.startsWith('#')
      ? folded.substring(1)
      : folded;
}

/// Merged, ordered [start, end) ranges of [text] that match any of [words].
List<(int, int)> searchHighlights(String text, Iterable<String> words) {
  final folded = foldSearchText(text), found = <(int, int)>[];
  for (final needle in words.map(searchNeedle).toSet()) {
    if (needle.isEmpty) continue;
    var at = folded.indexOf(needle);
    while (at >= 0) {
      found.add((at, at + needle.length));
      at = folded.indexOf(needle, at + needle.length);
    }
  }
  found.sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  final merged = <(int, int)>[];
  for (final range in found) {
    if (merged.isNotEmpty && range.$1 <= merged.last.$2) {
      final last = merged.removeLast();
      merged.add((last.$1, range.$2 > last.$2 ? range.$2 : last.$2));
    } else {
      merged.add(range);
    }
  }
  return merged;
}

typedef SearchName = ({String id, String name});

/// What the words may refer to. [today] is supplied by the caller; these rules
/// never read a clock. [monthStartDay] applies only when one book is searched.
final class SearchVocabulary {
  const SearchVocabulary({
    required this.today,
    this.monthStartDay = 1,
    this.currency,
    this.currencyScale,
    this.categories = const [],
    this.tags = const [],
    this.people = const [],
  });
  final String today;
  final int monthStartDay;
  final String? currency;
  final int? currencyScale;
  final List<SearchName> categories, tags;

  /// Who may have paid or written a bill down. Empty where nobody is recorded.
  final List<SearchName> people;
}

enum SearchConditionKind { date, amount, tag, category, type, payer, recorder }

/// A recognized word. [word] is kept so the user can turn it back into text.
final class SearchCondition {
  SearchCondition._(
    this.kind,
    this.word, {
    Set<String> ids = const {},
    this.fromDate,
    this.endDateExclusive,
    this.minAmount,
    this.maxAmount,
  }) : ids = Set.unmodifiable(ids);
  final SearchConditionKind kind;
  final String word;

  /// Tag, category or bill type identifiers. Same-named entries of several
  /// books belong to one condition.
  final Set<String> ids;
  final String? fromDate, endDateExclusive;
  final Money? minAmount, maxAmount;
}

SearchCondition? recognizeSearchWord(String word, SearchVocabulary vocabulary) {
  final folded = foldSearchText(word);
  final dates = _dates(folded, vocabulary);
  if (dates != null) {
    return SearchCondition._(
      SearchConditionKind.date,
      word,
      fromDate: dates.$1,
      endDateExclusive: dates.$2,
    );
  }
  final amounts = _amounts(folded, vocabulary);
  if (amounts != null) {
    return SearchCondition._(
      SearchConditionKind.amount,
      word,
      minAmount: amounts.$1,
      maxAmount: amounts.$2,
    );
  }
  Set<String> named(List<SearchName> values, String name) => {
    for (final value in values)
      if (foldSearchText(value.name.trim()) == name) value.id,
  };
  if (folded.startsWith('#')) {
    final ids = named(vocabulary.tags, folded.substring(1));
    return ids.isEmpty
        ? null
        : SearchCondition._(SearchConditionKind.tag, word, ids: ids);
  }
  final categories = named(vocabulary.categories, folded);
  if (categories.isNotEmpty) {
    return SearchCondition._(
      SearchConditionKind.category,
      word,
      ids: categories,
    );
  }
  final type = _typeWords[folded];
  if (type != null) {
    return SearchCondition._(SearchConditionKind.type, word, ids: {type});
  }
  final by = _byPattern.firstMatch(folded);
  final who = by == null
      ? const <String>{}
      : named(vocabulary.people, by.group(1)!);
  return who.isEmpty
      ? null
      : SearchCondition._(
          by!.group(2) == '记'
              ? SearchConditionKind.recorder
              : SearchConditionKind.payer,
          word,
          ids: who,
        );
}

/// Adds a condition. A later date, amount or type replaces the earlier one;
/// categories and tags accumulate without duplicates.
List<SearchCondition> addSearchCondition(
  List<SearchCondition> current,
  SearchCondition added,
) => [
  for (final value in current)
    if (value.kind != added.kind ||
        {
              SearchConditionKind.tag,
              SearchConditionKind.category,
            }.contains(added.kind) &&
            !(value.ids.length == added.ids.length &&
                value.ids.containsAll(added.ids)))
      value,
  added,
];

/// “阿宁付”“阿宁收的”“阿宁记”。
final _byPattern = RegExp(r'^(.+?)([付收记])的?$');

final _datePattern = RegExp(
  r'^(?:([0-9]{4})年)?(?:([0-9]{1,2})月份?)?(?:([0-9]{1,2})[日号])?$',
);

(String, String)? _dates(String word, SearchVocabulary vocabulary) {
  final today = businessDate(vocabulary.today);
  DateTime day(int offset) =>
      DateTime.utc(today.year, today.month, today.day + offset);
  (String, String) span(DateTime from, int days) => (
    isoBusinessDate(from),
    isoBusinessDate(DateTime.utc(from.year, from.month, from.day + days)),
  );
  (String, String) year(int value) => (
    isoBusinessDate(DateTime.utc(value)),
    isoBusinessDate(DateTime.utc(value + 1)),
  );
  // The month named N starts on that month's start day.
  (String, String) month(int year, int month) {
    final last = DateTime.utc(year, month + 1, 0).day;
    final start = vocabulary.monthStartDay;
    return periodBounds(
      isoBusinessDate(DateTime.utc(year, month, start > last ? last : start)),
      start,
    );
  }

  (String, String) current() =>
      periodBounds(vocabulary.today, vocabulary.monthStartDay);
  final weekday = today.weekday - 1;
  switch (word) {
    case '今天':
      return span(today, 1);
    case '昨天':
      return span(day(-1), 1);
    case '前天':
      return span(day(-2), 1);
    case '本周' || '这周':
      return span(day(-weekday), 7);
    case '上周':
      return span(day(-weekday - 7), 7);
    case '本月' || '这个月':
      return current();
    case '上月' || '上个月':
      final start = businessDate(current().$1);
      return periodBounds(
        isoBusinessDate(DateTime.utc(start.year, start.month, start.day - 1)),
        vocabulary.monthStartDay,
      );
    case '今年':
      return year(today.year);
    case '去年':
      return year(today.year - 1);
  }
  final match = _datePattern.firstMatch(word);
  if (match == null) return null;
  final y = match.group(1) == null ? null : int.parse(match.group(1)!);
  final m = match.group(2) == null ? null : int.parse(match.group(2)!);
  final d = match.group(3) == null ? null : int.parse(match.group(3)!);
  if (y != null && (y < 1900 || y > 2100)) return null;
  if (m == null) return y == null || d != null ? null : year(y);
  if (m < 1 || m > 12) return null;
  if (d == null) {
    if (y != null) return month(y, m);
    final latest = month(today.year, m);
    return latest.$1.compareTo(vocabulary.today) > 0
        ? month(today.year - 1, m)
        : latest;
  }
  if (d < 1) return null;
  // Without a year, 29 February may lie up to eight years back.
  for (var back = 0; back <= (y == null ? 8 : 0); back++) {
    final value = DateTime.utc((y ?? today.year) - back, m, d);
    if (value.month != m) continue;
    if (y == null && value.isAfter(today)) continue;
    return span(value, 1);
  }
  return null;
}

const _number = r'((?:0|[1-9][0-9]*)(?:\.[0-9]+)?)[元块]?';
final _above = RegExp('^(大于|超过|>=?)$_number\$');
final _below = RegExp('^(小于|低于|<=?)$_number\$');
final _atLeast = RegExp('^$_number以上\$');
final _atMost = RegExp('^$_number(?:以下|以内)\$');
final _between = RegExp('^$_number[-~到至]$_number\$');

(Money?, Money?)? _amounts(String word, SearchVocabulary vocabulary) {
  final currency = vocabulary.currency, scale = vocabulary.currencyScale;
  if (currency == null || scale == null) return null;
  Money value(String text, [int offset = 0]) {
    final parsed = parseDisplay(text, currency, scale);
    return Money(currency, scale, parsed.minor + BigInt.from(offset));
  }

  try {
    var match = _above.firstMatch(word);
    if (match != null) {
      return (value(match.group(2)!, match.group(1) == '>=' ? 0 : 1), null);
    }
    match = _below.firstMatch(word);
    if (match != null) {
      final max = value(match.group(2)!, match.group(1) == '<=' ? 0 : -1);
      return max.minor.isNegative ? null : (null, max);
    }
    match = _atLeast.firstMatch(word);
    if (match != null) return (value(match.group(1)!), null);
    match = _atMost.firstMatch(word);
    if (match != null) return (null, value(match.group(1)!));
    match = _between.firstMatch(word);
    if (match != null) {
      final min = value(match.group(1)!), max = value(match.group(2)!);
      return min.minor > max.minor ? null : (min, max);
    }
  } on DomainError {
    return null; // More precision than the currency has, or out of range.
  }
  return null;
}

/// The searchable part of one bill. Callers include only what the current user
/// may see; an account they cannot see is simply absent.
final class SearchDocument {
  SearchDocument({
    required this.businessDate,
    required this.billType,
    required this.money,
    required String note,
    required Iterable<String> categoryNames,
    required Iterable<String> tagNames,
    required Iterable<String> accountNames,
    required this.categoryPath,
    required this.tagIds,
  }) : _text = foldSearchText(
         [
           note,
           ...categoryNames,
           ...tagNames,
           ...accountNames,
           money.display(),
           money.currency,
           billTypeNames[billType] ?? '',
         ].join('\n'),
       );
  final String businessDate, billType;
  final Money money;

  /// The bill's category followed by its ancestors.
  final Set<String> categoryPath, tagIds;

  // Words never contain a line break, so one cannot match across two fields.
  final String _text;

  /// [needles] come from [searchNeedle]. Every one of them must be present.
  bool containsAll(Iterable<String> needles) => needles.every(_text.contains);

  bool satisfies(Iterable<SearchCondition> conditions) {
    bool? category;
    for (final condition in conditions) {
      switch (condition.kind) {
        case SearchConditionKind.date:
          if (businessDate.compareTo(condition.fromDate!) < 0 ||
              businessDate.compareTo(condition.endDateExclusive!) >= 0) {
            return false;
          }
        case SearchConditionKind.amount:
          final min = condition.minAmount, max = condition.maxAmount;
          if (money.currency != (min ?? max)!.currency ||
              min != null && money.minor < min.minor ||
              max != null && money.minor > max.minor) {
            return false;
          }
        case SearchConditionKind.type:
          if (!condition.ids.contains(billType)) return false;
        case SearchConditionKind.tag:
          if (!condition.ids.any(tagIds.contains)) return false;
        case SearchConditionKind.category:
          category =
              (category ?? false) || condition.ids.any(categoryPath.contains);
        case SearchConditionKind.payer || SearchConditionKind.recorder:
          break; // Not part of the document; `queryBills` asks the people.
      }
    }
    return category ?? true;
  }
}
