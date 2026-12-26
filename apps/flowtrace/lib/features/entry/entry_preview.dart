import 'package:flutter/foundation.dart';

import '../home/month_pulse.dart';

/// 正在写、还没记下的一笔。桌面上记一笔时，后面的流水页据此先把它画出来。
@immutable
final class EntryPreview {
  const EntryPreview({
    required this.book,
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
    this.says,
  });

  /// 不是我付的时，顶上那句话写会算到谁头上。
  final String? says;

  /// 记到哪一本。
  final String book;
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

  /// 记完这笔，[left] 还剩多少。
  BigInt after(BigInt left, String start, String end) {
    bool inside(String day) =>
        day.compareTo(start) >= 0 && day.compareTo(end) < 0;
    final old = before;
    return left -
        (inside(day) ? budget : BigInt.zero) +
        (old != null && inside(old.day) ? old.budget : BigInt.zero);
  }

  @override
  bool operator ==(Object other) =>
      other is EntryPreview &&
      other.book == book &&
      other.day == day &&
      other.spent == spent &&
      other.budget == budget &&
      other.type == type &&
      other.title == title &&
      other.amount == amount &&
      other.detail == detail &&
      other.replaces == replaces &&
      other.before == before &&
      other.says == says;
  @override
  int get hashCode =>
      Object.hash(book, day, spent, budget, type, title, amount);
}
