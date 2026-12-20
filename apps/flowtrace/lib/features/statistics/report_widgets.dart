import 'package:flutter/material.dart';

import '../../core/money/money.dart';
import '../../ui/ui.dart';

String reportAmount(String currency, int scale, Object? minor) =>
    Money(currency, scale, parseMinor(minor)).display();

/// Only the bounded drawing ratio becomes a double. Money remains BigInt.
double reportRatio(BigInt value, BigInt limit) {
  if (limit <= BigInt.zero || value <= BigInt.zero) return 0;
  final units = (value * BigInt.from(10000) ~/ limit);
  return (units > BigInt.from(10000) ? 10000 : units.toInt()) / 10000;
}

String reportPercent(BigInt value, BigInt total) {
  if (total == BigInt.zero) return '—';
  final units = roundHalfUp(value * BigInt.from(1000), total.abs());
  final sign = units.isNegative ? '-' : '';
  final n = units.abs();
  return '$sign${n ~/ BigInt.from(10)}.${n % BigInt.from(10)}%';
}

/// Whole-number percentage of [value] / [total] for the small budget hero.
String reportWholePercent(BigInt value, BigInt total) {
  if (total <= BigInt.zero) return '—';
  return roundHalfUp(value * BigInt.from(100), total).toString();
}

/// 小节标题：左侧标题与说明，右侧任意控件（分段、图标按钮）。
///
/// 与 [FtSectionHeader] 一致的字号与边距，但右侧可以放非文字操作。
class ReportHeader extends StatelessWidget {
  const ReportHeader(
    this.title, {
    this.caption,
    this.trailing,
    this.padding,
    super.key,
  });
  final String title;
  final String? caption;
  final Widget? trailing;
  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Padding(
      padding: padding ?? ftPagePadding(context, top: 28, bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(title, style: FlowText.section.copyWith(color: t.ink)),
          if (caption != null) ...[
            const SizedBox(width: FlowSpace.x2),
            Flexible(
              child: Text(
                caption!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: FlowText.captionSmall.copyWith(color: t.ink2),
              ),
            ),
          ],
          const Spacer(),
          ?trailing,
        ],
      ),
    );
  }
}

/// 一句浅色说明（空状态、隐私、提示），带页面左右边距。
class ReportNote extends StatelessWidget {
  const ReportNote(this.text, {this.danger = false, this.padding, super.key});
  final String text;
  final bool danger;
  final EdgeInsets? padding;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Padding(
      padding: padding ?? ftPagePadding(context, top: 4, bottom: 4),
      child: Text(
        text,
        style: FlowText.caption.copyWith(color: danger ? t.danger : t.ink2),
      ),
    );
  }
}
