import 'dart:convert';
import 'dart:io';

import 'package:flowtrace/core/money/money.dart';
import 'package:flowtrace/domain/search/bill_search.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Json = Map<String, dynamic>;

/// Runs the search cases shared with the Python server.
void main() {
  final cases =
      jsonDecode(
            File(
              '../../contracts/fixtures/search/cases.json',
            ).readAsStringSync(),
          )
          as _Json;
  final words = cases['vocabulary'] as _Json;
  List<_Json> list(Object? value) => (value as List).cast<_Json>();
  List<SearchName> names(String key) => [
    for (final item in list(words[key]))
      (id: item['id'] as String, name: item['name'] as String),
  ];
  SearchVocabulary vocabulary(_Json value) => SearchVocabulary(
    today: value['today'] as String? ?? '2026-12-23',
    monthStartDay: value['month_start_day'] as int? ?? 1,
    currency: value.containsKey('currency')
        ? value['currency'] as String?
        : 'CNY',
    currencyScale: value['currency_scale'] as int? ?? 2,
    categories: names('categories'),
    tags: names('tags'),
  );
  Object? described(SearchCondition? value) => switch (value?.kind) {
    null => null,
    SearchConditionKind.date => {
      'kind': 'date',
      'from': value!.fromDate,
      'end': value.endDateExclusive,
    },
    SearchConditionKind.amount => {
      'kind': 'amount',
      'currency': (value!.minAmount ?? value.maxAmount)!.currency,
      'min': value.minAmount?.minor.toString(),
      'max': value.maxAmount?.minor.toString(),
    },
    final kind => {'kind': kind.name, 'ids': value!.ids.toList()..sort()},
  };
  List<SearchCondition> combined(List<dynamic> values) {
    var result = <SearchCondition>[];
    for (final word in values.cast<String>()) {
      result = addSearchCondition(
        result,
        recognizeSearchWord(word, vocabulary({}))!,
      );
    }
    return result;
  }

  SearchDocument document(_Json bill) {
    final categories = {
      for (final item in list(words['categories'])) item['id']: item,
    };
    final accounts = names('accounts'), tags = names('tags');
    final path = <String>[];
    var cursor = bill['category_id'] as String?;
    while (cursor != null) {
      path.add(cursor);
      cursor = categories[cursor]!['parent_id'] as String?;
    }
    final tagIds = (bill['tag_ids'] as List).cast<String>();
    final accountIds = bill['account_ids'] as List;
    return SearchDocument(
      businessDate: bill['business_date'] as String,
      billType: bill['bill_type'] as String,
      money: Money(
        bill['currency'] as String,
        bill['currency_scale'] as int,
        BigInt.parse(bill['amount_minor'] as String),
      ),
      note: bill['note'] as String,
      categoryNames: path.map((id) => categories[id]!['name'] as String),
      tagNames: tags.where((tag) => tagIds.contains(tag.id)).map((t) => t.name),
      accountNames: accounts
          .where((account) => accountIds.contains(account.id))
          .map((account) => account.name),
      categoryPath: path.toSet(),
      tagIds: tagIds.toSet(),
    );
  }

  test('shared split and fold cases', () {
    for (final value in list(cases['split'])) {
      expect(splitSearchText(value['text'] as String), value['words']);
    }
    for (final value in list(cases['fold'])) {
      final text = value['text'] as String;
      expect(foldSearchText(text), value['folded']);
      expect(foldSearchText(text).length, text.length);
    }
  });
  test('shared recognition cases', () {
    for (final value in list(cases['recognize'])) {
      expect(
        described(
          recognizeSearchWord(value['word'] as String, vocabulary(value)),
        ),
        value['expect'],
        reason: jsonEncode(value),
      );
    }
  });
  test('shared combination cases', () {
    for (final value in list(cases['combine'])) {
      expect(
        combined(value['words'] as List).map((item) => item.word),
        value['expect'],
      );
    }
  });
  test('shared match cases', () {
    final bills = {
      for (final bill in list(cases['bills'])) bill['id']: document(bill),
    };
    for (final value in list(cases['match'])) {
      final conditions = combined(value['conditions'] as List);
      final needles = splitSearchText(
        value['text'] as String,
      ).map(searchNeedle).toList();
      expect(
        [
          for (final entry in bills.entries)
            if (entry.value.satisfies(conditions) &&
                entry.value.containsAll(needles))
              entry.key,
        ],
        value['expect'],
        reason: jsonEncode(value),
      );
    }
  });
  test('highlight ranges point into the original text and merge', () {
    expect(searchHighlights('ＬunCh 午饭 lunch', ['LUNCH']), [(0, 5), (9, 14)]);
    expect(searchHighlights('出差 #出差午饭', ['#出差', '差午']), [(0, 2), (4, 7)]);
    expect(searchHighlights('午饭', ['晚饭']), isEmpty);
  });
}
