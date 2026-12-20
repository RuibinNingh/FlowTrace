import 'package:flutter/material.dart';

import 'flow_tokens.dart';

/// 金额的语气：决定颜色和符号。支出不用红色。
enum FtTone { neutral, expense, income, refund, danger, muted }

extension FtToneColor on FtTone {
  Color color(FlowTokens t) => switch (this) {
    FtTone.neutral || FtTone.expense => t.ink,
    FtTone.income => t.income,
    FtTone.refund || FtTone.muted => t.ink2,
    FtTone.danger => t.danger,
  };
}

/// 每页唯一的大数字：货币符号缩小，整数大字，小数缩小变浅。
///
/// ```dart
/// FtHeroNumber(label: '12月支出', value: '5,039.10', prefix: '¥')
/// ```
class FtHeroNumber extends StatelessWidget {
  const FtHeroNumber({
    required this.value,
    this.label,
    this.prefix,
    this.suffix,
    this.tone = FtTone.neutral,
    this.small = false,
    super.key,
  });

  /// 已格式化的数字，例如 `5,039.10`、`105`、`••••`。
  final String value;
  final String? label;

  /// 放在数字前的小号符号，例如 `¥`、`−¥`。
  final String? prefix;

  /// 放在数字后的小号单位，例如 ` 笔`、`%`。
  final String? suffix;
  final FtTone tone;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final base = small
        ? FlowText.heroSmall
        : FlowLayout.isWide(context)
        ? FlowText.heroWide
        : FlowText.hero;
    final color = tone.color(t);
    final dot = value.lastIndexOf('.');
    final integer = dot < 0 ? value : value.substring(0, dot);
    final decimals = dot < 0 ? null : value.substring(dot);
    final minor = base.copyWith(
      fontSize: base.fontSize! * .55,
      color: t.ink2,
      letterSpacing: 0,
      fontWeight: FontWeight.w500,
    );
    final number = Text.rich(
      TextSpan(
        children: [
          if (prefix != null)
            WidgetSpan(
              alignment: PlaceholderAlignment.top,
              child: Padding(
                padding: EdgeInsets.only(
                  top: base.fontSize! * .12,
                  right: FlowSpace.x1,
                ),
                child: Text(
                  prefix!,
                  style: base.copyWith(
                    fontSize: base.fontSize! * .48,
                    color: t.ink2,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0,
                  ),
                ),
              ),
            ),
          TextSpan(
            text: integer,
            style: base.copyWith(color: color),
          ),
          if (decimals != null) TextSpan(text: decimals, style: minor),
          if (suffix != null) TextSpan(text: suffix, style: minor),
        ],
      ),
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
    );
    if (label == null) return number;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FtLabel(label!),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: number,
        ),
      ],
    );
  }
}

/// 小号、字距略开的说明标签，例如“12月支出”“将导入”。
class FtLabel extends StatelessWidget {
  const FtLabel(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Text(text, style: FlowText.label.copyWith(color: context.ft.ink2));
}

/// 列表右侧金额，等宽数字。
class FtAmount extends StatelessWidget {
  const FtAmount(
    this.text, {
    this.tone = FtTone.neutral,
    this.caption,
    this.color,
    super.key,
  });
  final String text;
  final FtTone tone;

  /// 金额下方的小字，例如“待同步”。
  final String? caption;

  /// 覆盖语气颜色（用于用户偏好“收入红”等）。
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final amount = Text(
      text,
      maxLines: 1,
      softWrap: false,
      textAlign: TextAlign.right,
      style: FlowText.amount.copyWith(color: color ?? tone.color(t)),
    );
    if (caption == null) return amount;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        amount,
        Text(
          caption!,
          style: FlowText.captionSmall.copyWith(color: t.ink3, fontSize: 11.5),
        ),
      ],
    );
  }
}

/// 一组“小标签 + 值”，放在大数字下方。最多 3 组。
class FtKeyValues extends StatelessWidget {
  const FtKeyValues(this.items, {super.key});
  final List<FtKeyValue> items;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Wrap(
      spacing: FlowSpace.x7,
      runSpacing: FlowSpace.x2,
      children: [
        for (final item in items)
          Column(
            key: item.key,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.label,
                style: FlowText.captionSmall.copyWith(color: t.ink2),
              ),
              const SizedBox(height: 2),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width * .8,
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    item.value,
                    style: FlowText.amount.copyWith(
                      fontSize: 16,
                      color: item.tone.color(t),
                    ),
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

final class FtKeyValue {
  const FtKeyValue(
    this.label,
    this.value, {
    this.tone = FtTone.neutral,
    this.key,
  });
  final String label, value;
  final FtTone tone;
  final Key? key;
}
