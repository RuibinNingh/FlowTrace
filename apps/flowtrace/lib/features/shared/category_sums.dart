import '../../core/money/money.dart';
import '../../data/ledger/ledger_models.dart';
import '../../domain/reporting/reporting.dart';

/// 分类归到顶层：流水的分类行和统计的去向用同一套。
extension CategorySums on LedgerView {
  /// 一笔支出算在哪个顶层分类下。
  String rootCategory(String? id) {
    if (id == null) return uncategorizedReportCategory;
    var at = id;
    for (var i = 0; i < 100; i++) {
      final parent = find('category', at)?.brief.parent;
      if (parent == null) return at;
      at = parent;
    }
    return at;
  }

  String categoryName(String id) => id == uncategorizedReportCategory
      ? '未分类'
      : find('category', id)?.name ?? '未分类';

  /// 每个顶层分类花了多少，多的在前；没有花钱的不在里面。
  List<(String, BigInt)> rootExpenses(ReportResult? report) =>
      report?.available != true
      ? const []
      : ([
          for (final MapEntry(:key, :value)
              in (report!.categoryExpenseRollupMinor ?? const {}).entries)
            if ((key == uncategorizedReportCategory ||
                    key == rootCategory(key)) &&
                parseMinor(value) > BigInt.zero)
              (key, parseMinor(value)),
        ]..sort((a, b) {
          final order = b.$2.compareTo(a.$2);
          return order != 0 ? order : a.$1.compareTo(b.$1);
        }));
}
