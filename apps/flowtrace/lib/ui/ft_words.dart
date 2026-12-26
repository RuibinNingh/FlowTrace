import 'package:flutter/material.dart';

import 'flow_tokens.dart';

/// 字墙里的一个词。
@immutable
final class FtWord {
  const FtWord(
    this.value,
    this.text, {
    this.yuan = 0,
    this.count = 1,
    this.says,
  });
  final Object value;
  final String text;

  /// 花了多少，决定字号和粗细。
  final double yuan;

  /// 大于 1 时在右上角写出来：花了几次。
  final int count;
  final String? says;
}

/// 买了什么：字就是图，花得越多字越大越重。放在正文里。
class FtWords extends StatelessWidget {
  const FtWords({
    required this.words,
    required this.onTap,
    this.selected,
    this.flat = false,
    super.key,
  });
  final List<FtWord> words;
  final ValueChanged<Object>? onTap;
  final Object? selected;

  /// 金额隐藏时一样大：大小会泄露花了多少。
  final bool flat;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final grow = FlowLayout.isWide(context) ? 44.0 : 34.0;
    return LayoutBuilder(
      builder: (context, box) => Padding(
        padding: const EdgeInsets.only(top: FlowSpace.x2, bottom: FlowSpace.x1),
        child: Text.rich(
          TextSpan(
            children: [
              for (final word in words)
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: _word(context, word, t, box.maxWidth, grow),
                ),
            ],
          ),
          // Every word already follows the size set in the system.
          textScaler: TextScaler.noScaling,
        ),
      ),
    );
  }

  Widget _word(
    BuildContext context,
    FtWord word,
    FlowTokens t,
    double width,
    double grow,
  ) {
    final heft = flat ? .3 : FlowHeft.of(word.yuan);
    final size = 14 + heft * grow;
    final on = word.value == selected;
    return Semantics(
      button: true,
      selected: on,
      label: word.says ?? word.text,
      excludeSemantics: true,
      onTap: onTap == null ? null : () => onTap!(word.value),
      child: AnimatedOpacity(
        opacity: selected == null || on ? 1 : .34,
        duration: FlowMotion.of(context, FlowMotion.fast),
        child: InkWell(
          key: ValueKey(('word', word.value)),
          borderRadius: BorderRadius.circular(FlowRadius.segment),
          onTap: onTap == null ? null : () => onTap!(word.value),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: Padding(
              padding: EdgeInsets.only(right: size * .3, bottom: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: Text(
                      word.text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FlowText.body.copyWith(
                        fontSize: size,
                        height: 1.16,
                        color: on ? t.accent : t.ink,
                        fontWeight: FlowHeft.title(flat ? 0 : word.yuan),
                      ),
                    ),
                  ),
                  if (word.count > 1)
                    Transform.translate(
                      offset: Offset(2, -size * .42),
                      child: Text(
                        '${word.count}',
                        style: FlowText.tag.copyWith(color: t.ink2, height: 1),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
