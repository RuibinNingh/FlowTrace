import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_glyph.dart';

/// 4px 进度条（预算）。超出后轨道和填充都变成 `danger`。
///
/// [left]、[right] 是条下方左右两侧的小字，例如“预算 6,000.00”“还剩 960.90”。
class FtMeter extends StatelessWidget {
  const FtMeter({
    required this.value,
    this.left,
    this.right,
    this.over = false,
    super.key,
  });

  /// 0–1；大于 1 时按满格绘制。
  final double value;
  final String? left, right;
  final bool over;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final color = over ? t.danger : t.accent;
    final track = over ? t.dangerWash(.16) : t.accentWash(.14);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: SizedBox(
            height: 4,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(child: ColoredBox(color: track)),
                TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: value.clamp(0, 1).toDouble()),
                  duration: FlowMotion.of(context, FlowMotion.grow),
                  curve: FlowMotion.ease,
                  builder: (context, v, _) => FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: v,
                    child: ColoredBox(color: color),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (left != null || right != null) ...[
          const SizedBox(height: FlowSpace.x2),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (left != null)
                Flexible(
                  child: Text(
                    left!,
                    overflow: TextOverflow.ellipsis,
                    style: FlowText.captionSmall.copyWith(
                      color: t.ink2,
                      fontSize: 12,
                      fontFeatures: FlowText.tabular,
                    ),
                  ),
                ),
              if (right != null) ...[
                const SizedBox(width: FlowSpace.x2),
                Flexible(
                  child: Text(
                    right!,
                    textAlign: TextAlign.right,
                    overflow: TextOverflow.ellipsis,
                    style: FlowText.captionSmall.copyWith(
                      color: over ? t.danger : t.ink2,
                      fontSize: 12,
                      fontFeatures: FlowText.tabular,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// 分类排行的一行：字标、名称、占比、金额，下方 4px 比例条。
///
/// 金额和名称在同一行，比例条不受金额长短影响，各行才能互相比较。
/// [ratio] 是相对第一名的长度（0–1），[share] 是占总额的百分比文字。
class FtRankItem extends StatelessWidget {
  const FtRankItem({
    required this.glyph,
    required this.name,
    required this.amount,
    required this.ratio,
    this.share,
    this.first = false,
    this.onTap,
    super.key,
  });
  final String glyph, name, amount;
  final String? share;
  final double ratio;
  final bool first;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            FtGlyph(glyph, size: FtGlyphSize.small),
            const SizedBox(width: FlowSpace.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FlowText.body.copyWith(
                            fontSize: 14,
                            color: t.ink,
                          ),
                        ),
                      ),
                      if (share != null) ...[
                        const SizedBox(width: FlowSpace.x3),
                        Text(
                          share!,
                          style: FlowText.captionSmall.copyWith(
                            color: t.ink2,
                            fontSize: 12,
                            fontFeatures: FlowText.tabular,
                          ),
                        ),
                      ],
                      const SizedBox(width: FlowSpace.x3),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 160),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            amount,
                            style: FlowText.amount.copyWith(color: t.ink),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: SizedBox(
                      height: 4,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned.fill(child: ColoredBox(color: t.surface2)),
                          TweenAnimationBuilder<double>(
                            tween: Tween(
                              begin: 0,
                              end: ratio.clamp(0, 1).toDouble(),
                            ),
                            duration: FlowMotion.of(context, FlowMotion.grow),
                            curve: FlowMotion.ease,
                            builder: (context, v, _) => FractionallySizedBox(
                              alignment: Alignment.centerLeft,
                              widthFactor: v,
                              child: ColoredBox(
                                color: first ? t.accent : t.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
