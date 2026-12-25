import '../../data/ledger/ledger_models.dart';
import '../../domain/search/bill_search.dart';

/// A tag that will be created together with the bill.
typedef NewTag = ({String name, String color});

/// Tags of one book that a bill can use; groups are not selectable.
List<LedgerEntity> entryTags(LedgerView view, String bookId) => [
  for (final tag in view.allTags)
    if (tag.scopeId == bookId && tag.payload['kind'] != 'group') tag,
];

/// The existing tag with this name, ignoring case and surrounding spaces.
LedgerEntity? tagNamed(LedgerView view, String bookId, String name) {
  final wanted = foldSearchText(name.trim());
  final same = [
    for (final tag in entryTags(view, bookId))
      if (foldSearchText(tag.name.trim()) == wanted) tag,
  ];
  return same.where((tag) => !tag.effectiveArchived).firstOrNull ??
      same.firstOrNull;
}

/// How often each tag was used in the latest 300 tagged bills.
Map<String, int> tagUses(LedgerView view) {
  final tagged = <(String, List<Object?>)>[
    for (final bill in view.bills)
      if (bill.payload['tag_ids'] case final List<Object?> tags
          when tags.isNotEmpty)
        (bill.payload['business_date'] as String? ?? '', tags),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  final uses = <String, int>{};
  for (final (_, tags) in tagged.take(300)) {
    for (final id in tags.cast<String>()) {
      uses.update(id, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  return uses;
}
