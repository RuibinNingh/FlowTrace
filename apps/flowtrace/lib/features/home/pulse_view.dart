import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../data/preferences/app_preferences.dart';
import '../../domain/ledger/calendar_rules.dart';
import '../../ui/ui.dart';
import '../entry/entry_preview.dart';
import '../shared/money_format.dart';
import 'month_pulse.dart';
import 'pulse_builder.dart';

/// 顶部那句话里的数怎么写。流水页和记一笔用同一套。
final class PulseWords {
  const PulseWords(this.preferences, this.currency, this.scale);
  final AppPreferences preferences;
  final String currency;
  final int scale;

  String money(BigInt minor) =>
      MoneyFormat.plain(preferences, Money(currency, scale, minor));

  /// 四舍五入到整数，放在分类、预算线这些小地方。
  String short(BigInt minor) {
    final unit = BigInt.from(10).pow(scale);
    return MoneyFormat.whole((minor + unit ~/ BigInt.two) ~/ unit);
  }

  double yuan(BigInt minor) =>
      minor.toDouble() / BigInt.from(10).pow(scale).toDouble();

  String remains(BigInt left) =>
      left >= BigInt.zero ? '预算还剩 ${money(left)}' : '超出预算 ${money(-left)}';

  /// 正在记的这笔会让这个月变成什么样。[pulse] 已经把它算进去了。
  ///
  /// 看几本账时用 [rooms] 里那一本的预算，并写出是哪一本。
  String draft(
    MonthPulse pulse,
    EntryPreview draft, {
    List<PulseRoom> rooms = const [],
  }) {
    if (draft.says case final says?) return says;
    final room = rooms.where((room) => room.book.id == draft.book).firstOrNull;
    final left = !preferences.showHomeBudget
        ? null
        : room == null
        ? pulse.left
        : draft.after(room.left, room.start, room.end);
    final of = rooms.length > 1 && room != null ? room.book.name : '';
    return switch (draft.type) {
      'income' => '收入不算在花销里',
      'expense' =>
        left == null
            ? ''
            : draft.spent > BigInt.zero
            ? '记完这笔，$of${remains(left)}'
            : '$of${remains(left)}',
      _ => '转账不算在花销里',
    };
  }
}

/// 一段时间的走势线：这个月、上个月、预算和按现在的花法会走到哪儿。
class PulseTrace extends StatelessWidget {
  const PulseTrace({
    required this.id,
    required this.pulse,
    required this.words,
    required this.height,
    required this.before,
    required this.semanticLabel,
    this.budget = true,
    this.yearly = false,
    this.labels = true,
    this.hover = false,
    this.mark,
    this.describe,
    this.onPick,
    super.key,
  });
  final Object id;
  final MonthPulse pulse;
  final PulseWords words;
  final double height;

  /// 上一段时间的名字：“11月”。
  final String before;
  final String semanticLabel;
  final String Function(int? slot)? describe;
  final bool budget, yearly, labels, hover;
  final int? mark;
  final void Function(int? slot, bool done)? onPick;

  /// 第 [slot] 格怎么称呼。
  static String slotName(MonthPulse pulse, int slot, {bool yearly = false}) {
    final day = businessDate(pulse.starts[slot - 1]);
    return yearly ? '${day.month}月' : '${day.day}日';
  }

  @override
  Widget build(BuildContext context) {
    final limit = budget ? pulse.limit : null;
    final total = pulse.total;
    return FtTrace(
      data: FtTraceData(
        id: id,
        slots: pulse.slots,
        upto: pulse.upto,
        values: [for (final sum in total) words.yuan(sum)],
        before: pulse.before == null
            ? null
            : [for (final sum in pulse.before!) words.yuan(sum)],
        beforeText: before,
        limit: limit == null ? null : words.yuan(limit),
        limitText: limit == null ? '' : '预算 ${words.short(limit)}',
        firstText:
            '${slotName(pulse, 1, yearly: yearly)} ${words.short(total[1])}',
        pace:
            limit != null &&
            pulse.running &&
            pulse.upto < pulse.slots &&
            pulse.left! > BigInt.zero,
      ),
      height: height,
      mark: mark,
      hover: hover,
      labels: labels,
      semanticLabel: semanticLabel,
      describe: describe,
      onPick: onPick,
    );
  }
}
