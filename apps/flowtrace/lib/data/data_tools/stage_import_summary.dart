import 'data_tools_models.dart';
import 'stage_import_models.dart';

/// A batch may exceed the per-transaction int64 bound. Never convert via double.
final class StageCurrencySum {
  StageCurrencySum._(this.currency, this.scale, this.amounts);
  final String currency;
  final int scale;
  final Map<String, BigInt> amounts;
  static const kinds = {'expense', 'income', 'refund', 'reimbursement'};

  String display(String kind) {
    final digits = amounts[kind]!.toString().padLeft(scale + 1, '0');
    if (scale == 0) return digits;
    return '${digits.substring(0, digits.length - scale)}.${digits.substring(digits.length - scale)}';
  }

  static List<StageCurrencySum> parseList(
    Object? raw, {
    bool reference = false,
  }) {
    if (raw is! List || raw.length > 1000) {
      throw const FormatException('币种合计无效');
    }
    final seen = <String>{};
    final result = <StageCurrencySum>[];
    final expected = reference ? const {'amount'} : kinds;
    for (final value in raw) {
      final data = dataToolsObject(value);
      dataToolsKeys(data, {
        'currency',
        'currency_scale',
        for (final kind in expected) '${kind}_minor',
      });
      final code = data['currency'];
      final scale = stageInteger(data['currency_scale'], 0, 6);
      if (code is! String ||
          !RegExp(r'^[A-Z]{3}$').hasMatch(code) ||
          !seen.add('$code/$scale')) {
        throw const FormatException('币种合计重复或无效');
      }
      final sums = <String, BigInt>{};
      for (final kind in expected) {
        final text = data['${kind}_minor'];
        if (text is! String ||
            !RegExp(r'^(0|[1-9][0-9]{0,24})$').hasMatch(text)) {
          throw const FormatException('合计金额无效');
        }
        sums[kind] = BigInt.parse(text);
      }
      result.add(StageCurrencySum._(code, scale, Map.unmodifiable(sums)));
    }
    return List.unmodifiable(result);
  }
}

final class StageBatchSummary {
  const StageBatchSummary._(
    this.counts,
    this.types,
    this.totals,
    this.firstDate,
    this.lastDate,
    this.linkedRefunds,
    this.categories,
  );
  final Map<String, int> counts, types;
  final List<StageCurrencySum> totals;
  final String? firstDate, lastDate;
  final int linkedRefunds;
  final List<String> categories;

  factory StageBatchSummary.parse(
    Map<String, Object?> value, {
    required String stageId,
    required int version,
    required String previewHash,
    required int rowCount,
  }) {
    dataToolsKeys(value, {
      'stage_id',
      'stage_version',
      'preview_hash',
      'row_count',
      'by_status',
      'by_bill_type',
      'totals',
      'date_range',
      'linked_refunds',
      'categories_to_create',
    });
    if (dataToolsUuid(value['stage_id']) != stageId ||
        stageInteger(value['stage_version'], 1, 2147483647) != version ||
        stageDigest(value['preview_hash']) != previewHash ||
        stageInteger(value['row_count'], 0, 200000) != rowCount) {
      throw const FormatException('合计与当前预览不一致');
    }
    final status = dataToolsObject(value['by_status']);
    dataToolsKeys(status, {'new', 'duplicate', 'invalid'});
    final counts = status.map(
      (k, v) => MapEntry(k, stageInteger(v, 0, rowCount)),
    );
    final byType = dataToolsObject(value['by_bill_type']);
    dataToolsKeys(
      byType,
      {...StageCurrencySum.kinds, 'transfer'},
      {
        'credit_repayment',
        'loan_borrow',
        'loan_lend',
        'loan_collect',
        'loan_repay',
        'balance_adjustment',
      },
    );
    final types = byType.map(
      (k, v) => MapEntry(k, stageInteger(v, 0, rowCount)),
    );
    final linked = stageInteger(value['linked_refunds'], 0, types['refund']!);
    final billCount = types.values.fold(0, (a, b) => a + b);
    if (counts.values.fold(0, (a, b) => a + b) != rowCount ||
        counts['invalid'] != 0 ||
        billCount > counts['new']!) {
      throw const FormatException('合计笔数与文件不一致');
    }
    String day(Object? v) {
      if (v is! String ||
          !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v) ||
          DateTime.tryParse(v)?.toIso8601String().split('T').first != v) {
        throw const FormatException('日期范围无效');
      }
      return v;
    }

    String? first, last;
    if (value['date_range'] != null) {
      final range = dataToolsObject(value['date_range']);
      dataToolsKeys(range, {'first', 'last'});
      first = day(range['first']);
      last = day(range['last']);
      if (first.compareTo(last) > 0) throw const FormatException('日期范围不一致');
    }
    final totals = StageCurrencySum.parseList(value['totals']);
    final names = value['categories_to_create'];
    if ((billCount > 0) != (first != null) ||
        (billCount > 0) != totals.isNotEmpty ||
        names is! List ||
        names.length > 200000 ||
        names.any((n) => n is! String || n.isEmpty || n.runes.length > 2000)) {
      throw const FormatException('预览合计不完整');
    }
    return StageBatchSummary._(
      Map.unmodifiable(counts),
      Map.unmodifiable(types),
      totals,
      first,
      last,
      linked,
      List.unmodifiable(names.cast<String>()),
    );
  }
}
