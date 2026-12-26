import '../../domain/search/bill_search.dart';
import '../ledger/ledger_models.dart';
import '../ledger/ledger_query.dart';
import 'people_controller.dart';
import 'people_models.dart';

typedef FoundSnapshot = ({
  LedgerEntity book,
  PeopleDeparture gone,
  DepartedBill bill,
});

/// 退出的人留下的快照里，符合 [filter] 的那些，新的在前。它们不是账单，页面上
/// 单独列，不进任何合计。快照里没有的东西（账户、附件……）没法筛，筛了就不列。
List<FoundSnapshot> findSnapshots(
  PeopleController people,
  LedgerView view,
  BillFilter filter,
) {
  if (filter.categoryIds != null ||
      filter.tagIds != null ||
      filter.sources != null ||
      filter.amountCurrency != null ||
      filter.hasAttachments != null ||
      filter.hasTags != null ||
      filter.hasAccount != null ||
      filter.excludeFromStatistics != null ||
      filter.excludeFromBudget != null) {
    return const [];
  }
  final needles = splitSearchText(filter.keyword).map(searchNeedle).toSet();
  Iterable<Set<String>> ids(SearchConditionKind kind, Set<String>? more) => [
    ?more,
    for (final condition in filter.conditions)
      if (condition.kind == kind) condition.ids,
  ];
  final payers = ids(SearchConditionKind.payer, filter.payerIds);
  final recorders = ids(SearchConditionKind.recorder, filter.recorderIds);
  final found = <FoundSnapshot>[];
  for (final book in view.books) {
    if (filter.bookIds?.contains(book.id) == false) continue;
    final kept = people.snapshots(book.id, view);
    if (kept.isEmpty) continue;
    Set<String> named(Iterable<LedgerEntity> all, Iterable<String> names) => {
      for (final one in all)
        if (one.scopeId == book.id && names.contains(one.name)) one.id,
    };
    for (final (:gone, :bill) in kept) {
      if (filter.fromDate != null && bill.day.compareTo(filter.fromDate!) < 0 ||
          filter.endDateExclusive != null &&
              bill.day.compareTo(filter.endDateExclusive!) >= 0 ||
          filter.types?.contains(bill.type) == false ||
          !payers.every((some) => some.contains(bill.payer?.id)) ||
          !recorders.every((some) => some.contains(bill.recordedBy))) {
        continue;
      }
      final path = named(view.categories, [?bill.category]);
      for (final id in [...path]) {
        for (
          var at = view.find('category', id)?.brief.parent;
          at != null && path.add(at);
          at = view.find('category', at)?.brief.parent
        ) {}
      }
      final document = SearchDocument(
        businessDate: bill.day,
        billType: bill.type,
        money: bill.money,
        note: bill.note,
        categoryNames: [?bill.category],
        tagNames: bill.tags,
        accountNames: const [],
        categoryPath: path,
        tagIds: named(view.tags, bill.tags),
      );
      if (document.satisfies(filter.conditions) &&
          document.containsAll(needles)) {
        found.add((book: book, gone: gone, bill: bill));
      }
    }
  }
  return found..sort((a, b) {
    final day = b.bill.day.compareTo(a.bill.day);
    return day != 0 ? day : a.bill.id.compareTo(b.bill.id);
  });
}
