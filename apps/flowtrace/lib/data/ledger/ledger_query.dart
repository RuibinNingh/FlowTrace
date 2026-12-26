import '../../core/money/currency_catalog.dart';
import '../../core/money/money.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../domain/ledger/postings.dart';
import '../../domain/ledger/timezone_rules.dart';
import '../../domain/search/bill_search.dart';
import '../people/bill_people.dart';
import 'ledger_models.dart';

/// An immutable local query. Dates are business-date half-open bounds, and
/// monetary bounds always name one currency through Money or [currency].
final class BillFilter {
  BillFilter({
    this.fromDate,
    this.endDateExclusive,
    Set<String>? bookIds,
    this.keyword = '',
    List<SearchCondition> conditions = const [],
    Set<String>? categoryIds,
    this.includeDescendants = true,
    Set<String>? tagIds,
    this.allTags = false,
    this.currency,
    this.minAmount,
    this.maxAmount,
    this.hasAttachments,
    this.hasTags,
    this.hasAccount,
    Set<String>? sources,
    Set<String>? types,
    this.excludeFromStatistics,
    this.excludeFromBudget,
    Set<String>? payerIds,
    Set<String>? recorderIds,
  }) : payerIds = payerIds == null ? null : Set.unmodifiable(payerIds),
       recorderIds = recorderIds == null ? null : Set.unmodifiable(recorderIds),
       bookIds = bookIds == null ? null : Set.unmodifiable(bookIds),
       conditions = List.unmodifiable(conditions),
       categoryIds = categoryIds == null ? null : Set.unmodifiable(categoryIds),
       tagIds = tagIds == null ? null : Set.unmodifiable(tagIds),
       sources = sources == null ? null : Set.unmodifiable(sources),
       types = types == null ? null : Set.unmodifiable(types) {
    final start = fromDate == null ? null : businessDate(fromDate);
    final end = endDateExclusive == null
        ? null
        : businessDate(endDateExclusive);
    if (start != null && end != null && !start.isBefore(end)) {
      throw const DomainError('query.invalid_dates');
    }
    final currencies = <String?>{
      currency,
      minAmount?.currency,
      maxAmount?.currency,
    }..remove(null);
    if (currencies.length > 1) {
      throw const DomainError('query.mixed_amount_currencies');
    }
    for (final value in [minAmount, maxAmount]) {
      if (value != null &&
          (value.minor < BigInt.zero ||
              currencyScales[value.currency] != value.currencyScale)) {
        throw const DomainError('query.invalid_amount');
      }
    }
    if (currency != null && !currencyScales.containsKey(currency)) {
      throw const DomainError('currency.unsupported');
    }
    if (minAmount != null &&
        maxAmount != null &&
        minAmount!.minor > maxAmount!.minor) {
      throw const DomainError('query.invalid_amount_range');
    }
    if (sources != null &&
        sources.any(
          (value) => !{
            'manual',
            'import',
            'recurring',
            'installment',
            'auto',
          }.contains(value),
        )) {
      throw const DomainError('query.invalid_source');
    }
    if (types != null &&
        types.any(
          (value) =>
              !singleAccountBillTypes.contains(value) &&
              !twoAccountBillTypes.contains(value),
        )) {
      throw const DomainError('query.invalid_type');
    }
  }
  final String? fromDate, endDateExclusive, currency;

  /// Free text. Every word must match, each possibly in a different field.
  final String keyword;

  /// Conditions recognized from typed words, applied on top of the rest.
  final List<SearchCondition> conditions;
  final Set<String>? bookIds, categoryIds, tagIds, sources, types;

  /// 谁付的、谁记的；空字符串是“没写谁付”。只有给了人员信息才查得到。
  final Set<String>? payerIds, recorderIds;
  final bool includeDescendants, allTags;
  final Money? minAmount, maxAmount;
  final bool? hasAttachments,
      hasTags,
      hasAccount,
      excludeFromStatistics,
      excludeFromBudget;
  String? get amountCurrency =>
      currency ?? minAmount?.currency ?? maxAmount?.currency;

  /// The same filter with another search text, conditions or set of books.
  BillFilter withSearch({
    String? keyword,
    List<SearchCondition>? conditions,
    Set<String>? bookIds,
  }) => BillFilter(
    fromDate: fromDate,
    endDateExclusive: endDateExclusive,
    bookIds: bookIds ?? this.bookIds,
    keyword: keyword ?? this.keyword,
    conditions: conditions ?? this.conditions,
    categoryIds: categoryIds,
    includeDescendants: includeDescendants,
    tagIds: tagIds,
    allTags: allTags,
    currency: currency,
    minAmount: minAmount,
    maxAmount: maxAmount,
    hasAttachments: hasAttachments,
    hasTags: hasTags,
    hasAccount: hasAccount,
    sources: sources,
    types: types,
    excludeFromStatistics: excludeFromStatistics,
    excludeFromBudget: excludeFromBudget,
    payerIds: payerIds,
    recorderIds: recorderIds,
  );
}

/// Nominal selected amounts, including transfers and receipts. This is
/// intentionally distinct from net spending, budget use or account cashflow.
final class BillQueryCurrencyTotals {
  BillQueryCurrencyTotals({
    required this.count,
    required this.nominalAmount,
    required Map<String, Money?> byType,
    this.issue,
  }) : byType = Map.unmodifiable(byType);
  final int count;
  final Money? nominalAmount;
  final Map<String, Money?> byType;
  final String? issue;
}

final class BillQueryResult {
  BillQueryResult({
    required List<LedgerEntity> bills,
    required List<String> dates,
    required Map<String, BillQueryCurrencyTotals> totalsByCurrency,
    required Map<String, String> issues,
  }) : bills = List.unmodifiable(bills),
       dates = List.unmodifiable(dates),
       ids = List.unmodifiable(bills.map((bill) => bill.id)),
       totalsByCurrency = Map.unmodifiable(totalsByCurrency),
       issues = Map.unmodifiable(issues);
  final List<LedgerEntity> bills;

  /// The business date of each bill, already decoded for grouping by day.
  final List<String> dates;
  final List<String> ids;
  Set<String> get idSet => Set.unmodifiable(ids);
  final Map<String, BillQueryCurrencyTotals> totalsByCurrency;
  final Map<String, String> issues;
  Set<String> get unavailableIds => Set.unmodifiable(issues.keys);
}

typedef _Definition = ({String name, String? parentId});

/// Decoded once per immutable view, so typing does not re-read every bill.
final class _BillIndex {
  _BillIndex(this._view)
    : bills = [
        for (final bill in _view.bills)
          if (!bill.deleted) _IndexedBill(bill),
      ];
  static final _byView = Expando<_BillIndex>();
  static _BillIndex of(LedgerView view) => _byView[view] ??= _BillIndex(view);

  final LedgerView _view;
  final List<_IndexedBill> bills;
  final _definitions = <(String, String), _Definition?>{};
  late final _accountNames = {
    for (final account in _view.accounts) account.id: account.name,
  };

  _Definition? definition(String type, String id) =>
      _definitions.putIfAbsent((type, id), () {
        final entity = _view.find(type, id);
        if (entity == null) return null;
        final payload = entity.payload;
        return (
          name: payload['name'] is String ? payload['name'] as String : '',
          parentId: type == 'category' ? payload['parent_id'] as String? : null,
        );
      });

  /// [complete] is false when a category or tag name is not available here, so
  /// a missing word cannot be reported as a definite mismatch.
  ({SearchDocument document, bool complete}) search(_IndexedBill bill) =>
      bill._search ??= _document(bill);

  ({SearchDocument document, bool complete}) _document(_IndexedBill bill) {
    final data = bill.data, path = <String>{};
    final categoryNames = <String>[], tagNames = <String>[];
    var complete = true;
    var category = data['category_id'] as String?;
    while (category != null && path.add(category)) {
      final found = definition('category', category);
      if (found == null) {
        complete = false;
        break;
      }
      categoryNames.add(found.name);
      category = found.parentId;
    }
    for (final id in bill.tags) {
      final found = definition('tag', id);
      if (found == null) {
        complete = false;
      } else {
        tagNames.add(found.name);
      }
    }
    // The editable payload carries the user's own private account links. A link
    // to an account this user cannot see is ignored, not reported.
    final accounts = <String>{};
    for (final source in [data, bill.entity.editablePayload]) {
      for (final field in ['account_id', 'from_account_id', 'to_account_id']) {
        if (source?[field] case final String id) accounts.add(id);
      }
    }
    return (
      document: SearchDocument(
        businessDate: data['business_date'] as String,
        billType: data['bill_type'] as String,
        money: bill.amount,
        note: data['note'] as String? ?? '',
        categoryNames: categoryNames,
        tagNames: tagNames,
        accountNames: accounts.map((id) => _accountNames[id]).nonNulls,
        categoryPath: path,
        tagIds: bill.tags.toSet(),
      ),
      complete: complete,
    );
  }
}

/// A getter that throws keeps throwing, so each query reports the same issue.
final class _IndexedBill {
  _IndexedBill(this.entity);
  final LedgerEntity entity;
  ({SearchDocument document, bool complete})? _search;
  late final Map<String, Object?> data = entity.payload;
  late final Money amount = () {
    final value = Money.fromJson(data['money'], positive: true);
    if (currencyScales[value.currency] != value.currencyScale) {
      throw const DomainError('currency.unsupported');
    }
    return value;
  }();
  late final String date = () {
    businessDate(data['business_date']);
    return data['business_date'] as String;
  }();
  late final List<String> tags = (data['tag_ids'] as List).cast<String>();
  late final DateTime? instant = data['occurred_at'] == null
      ? null
      : DateTime.parse(data['occurred_at'] as String);
  late final bool timeMatchesDate =
      data['occurred_at'] == null ||
      instantBusinessDate(
            data['occurred_at'] as String,
            data['business_timezone'] as String,
          ) ==
          date;
}

BillQueryResult queryBills(
  LedgerView view, {
  BillFilter? filter,
  Set<String>? withinIds,
  BillPeople? people,
}) {
  final query = filter ?? BillFilter();
  final index = _BillIndex.of(view);
  final needles = splitSearchText(query.keyword).map(searchNeedle).toSet();
  // Only these can be undecided when a category or tag has not been loaded.
  final byCategory = [
    for (final condition in query.conditions)
      if (condition.kind == SearchConditionKind.category) condition,
  ];
  final byValue = [
    for (final condition in query.conditions)
      if (condition.kind != SearchConditionKind.category) condition,
  ];
  final payers = [
    ?query.payerIds,
    for (final condition in query.conditions)
      if (condition.kind == SearchConditionKind.payer) condition.ids,
  ];
  final recorders = [
    ?query.recorderIds,
    for (final condition in query.conditions)
      if (condition.kind == SearchConditionKind.recorder) condition.ids,
  ];
  bool by(LedgerEntity bill) {
    if (payers.isEmpty && recorders.isEmpty) return true;
    if (people == null || !people.on) return false;
    if (payers.isNotEmpty) {
      if (!BillPeople.pays(bill)) return false;
      final payer = people.payer(bill)?.id ?? '';
      if (!payers.every((ids) => ids.contains(payer))) return false;
    }
    final recorder = people.of(bill)?.recordedBy;
    return recorders.every((ids) => ids.contains(recorder));
  }

  final matches = <_IndexedBill>[], issues = <String, String>{};
  bool selected(_IndexedBill indexed) {
    final bill = indexed.entity, data = indexed.data, amount = indexed.amount;
    final date = indexed.date;
    if (query.bookIds != null && !query.bookIds!.contains(bill.scopeId)) {
      return false;
    }
    if (query.fromDate != null && date.compareTo(query.fromDate!) < 0 ||
        query.endDateExclusive != null &&
            date.compareTo(query.endDateExclusive!) >= 0) {
      return false;
    }
    if (!by(bill)) return false;
    if (query.types != null && !query.types!.contains(data['bill_type'])) {
      return false;
    }
    if (query.sources != null && !query.sources!.contains(data['source'])) {
      return false;
    }
    if (!singleAccountBillTypes.contains(data['bill_type']) &&
        !twoAccountBillTypes.contains(data['bill_type'])) {
      throw const DomainError('query.invalid_type');
    }
    if (!indexed.timeMatchesDate) {
      throw const DomainError('query.invalid_time');
    }
    if (query.amountCurrency != null &&
        amount.currency != query.amountCurrency) {
      return false;
    }
    if (query.minAmount != null && amount.minor < query.minAmount!.minor ||
        query.maxAmount != null && amount.minor > query.maxAmount!.minor) {
      return false;
    }
    final tags = indexed.tags;
    if (query.hasTags != null && tags.isNotEmpty != query.hasTags) return false;
    if (query.tagIds != null &&
        (query.tagIds!.isEmpty ||
            (query.allTags
                ? !query.tagIds!.every(tags.contains)
                : !tags.any(query.tagIds!.contains)))) {
      return false;
    }
    final pictures = (data['attachment_ids'] as List).isNotEmpty;
    if (query.hasAttachments != null && pictures != query.hasAttachments) {
      return false;
    }
    final hasAccount =
        [
          'account_id',
          'from_account_id',
          'to_account_id',
        ].any((field) => data[field] != null) ||
        (bill.projection['hidden_account_fields'] as List? ?? []).isNotEmpty;
    if (query.hasAccount != null && hasAccount != query.hasAccount) {
      return false;
    }
    final flags = ledgerObject(data['flags']);
    if (flags['exclude_from_statistics'] is! bool ||
        flags['exclude_from_budget'] is! bool) {
      throw const DomainError('query.invalid_flags');
    }
    if (query.excludeFromStatistics != null &&
            flags['exclude_from_statistics'] != query.excludeFromStatistics ||
        query.excludeFromBudget != null &&
            flags['exclude_from_budget'] != query.excludeFromBudget) {
      return false;
    }
    if (query.categoryIds != null) {
      String? cursor = data['category_id'] as String?;
      var found = false;
      final seen = <String>{};
      while (cursor != null && seen.add(cursor)) {
        if (query.categoryIds!.contains(cursor)) {
          found = true;
          break;
        }
        if (!query.includeDescendants) break;
        final definition = index.definition('category', cursor);
        if (definition == null) {
          throw const DomainError('query.category_unavailable');
        }
        cursor = definition.parentId;
      }
      if (!found) return false;
    }
    if (needles.isNotEmpty || query.conditions.isNotEmpty) {
      final search = index.search(indexed);
      if (!search.document.satisfies(byValue)) return false;
      if (!search.document.satisfies(byCategory) ||
          !search.document.containsAll(needles)) {
        if (!search.complete) {
          throw const DomainError('query.search_metadata_unavailable');
        }
        return false;
      }
    }
    return true;
  }

  for (final bill in index.bills) {
    final id = bill.entity.id;
    if (withinIds != null && !withinIds.contains(id)) continue;
    try {
      if (selected(bill)) matches.add(bill);
    } on DomainError catch (error) {
      issues[id] = error.code;
    } on Object {
      issues[id] = 'query.invalid_bill';
    }
  }
  matches.sort((a, b) {
    var order = b.date.compareTo(a.date);
    if (order != 0) return order;
    final left = a.instant, right = b.instant;
    if (left != null && right != null) {
      order = right.compareTo(left);
    } else if (left != null || right != null) {
      order = left == null ? 1 : -1;
    }
    return order != 0 ? order : a.entity.id.compareTo(b.entity.id);
  });
  final sums = <String, BigInt>{},
      counts = <String, int>{},
      kinds = <String, Map<String, BigInt>>{};
  for (final bill in matches) {
    final amount = bill.amount;
    sums.update(
      amount.currency,
      (sum) => sum + amount.minor,
      ifAbsent: () => amount.minor,
    );
    counts.update(amount.currency, (count) => count + 1, ifAbsent: () => 1);
    kinds
        .putIfAbsent(amount.currency, () => {})
        .update(
          bill.data['bill_type'] as String,
          (sum) => sum + amount.minor,
          ifAbsent: () => amount.minor,
        );
  }
  final totals = <String, BillQueryCurrencyTotals>{};
  for (final currency in sums.keys.toList()..sort()) {
    Money? exact(BigInt sum) {
      try {
        return Money(currency, currencyScales[currency]!, sum);
      } on DomainError {
        return null;
      }
    }

    final total = exact(sums[currency]!);
    totals[currency] = BillQueryCurrencyTotals(
      count: counts[currency]!,
      nominalAmount: total,
      byType: {
        for (final entry in kinds[currency]!.entries)
          entry.key: exact(entry.value),
      },
      issue: total == null ? 'query.total_overflow' : null,
    );
  }
  return BillQueryResult(
    bills: [for (final bill in matches) bill.entity],
    dates: [for (final bill in matches) bill.date],
    totalsByCurrency: totals,
    issues: issues,
  );
}
