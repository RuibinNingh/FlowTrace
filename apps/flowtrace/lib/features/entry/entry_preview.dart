import 'package:flutter/foundation.dart';

import '../home/month_pulse.dart';

/// 正在写、还没记下的一笔。桌面上记一笔时，后面的流水页据此先把它画出来。
@immutable
final class EntryPreview {
  const EntryPreview({
    required this.day,
    required this.spent,
    required this.budget,
    required this.type,
    required this.title,
    required this.amount,
    required this.yuan,
    this.detail,
    this.replaces,
    this.before,
  });
  final String day;

  /// 会让这段时间多花多少、多用多少预算（账本币种的最小单位）。
  final BigInt spent, budget;
  final String type, title, amount;
  final String? detail;
  final double yuan;

  /// 正在修改的那笔；画新的时先不画旧的。
  final String? replaces;

  /// 旧的那笔原来算在哪天、多少钱，先从线上拿掉。
  final ({String day, BigInt spent, BigInt budget})? before;

  /// 把这笔算进 [pulse]。
  MonthPulse on(MonthPulse pulse) {
    final old = before;
    return (old == null
            ? pulse
            : pulse.withDraft(old.day, -old.spent, budget: -old.budget))
        .withDraft(day, spent, budget: budget);
  }

  @override
  bool operator ==(Object other) =>
      other is EntryPreview &&
      other.day == day &&
      other.spent == spent &&
      other.budget == budget &&
      other.type == type &&
      other.title == title &&
      other.amount == amount &&
      other.detail == detail &&
      other.replaces == replaces &&
      other.before == before;
  @override
  int get hashCode => Object.hash(day, spent, budget, type, title, amount);
}
