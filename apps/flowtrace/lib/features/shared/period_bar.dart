import 'package:flutter/material.dart';

import '../../ui/ui.dart';

/// 顶部的“‹ 12月 ›”：左右翻，点名字选别的时间。
class PeriodBar extends StatelessWidget {
  const PeriodBar({
    required this.title,
    required this.onPick,
    this.note,
    this.onBack,
    this.onNext,
    this.arrows = true,
    this.back = '上个月',
    this.next = '下个月',
    this.pickKey,
    this.titleKey,
    this.tight = false,
    super.key,
  });
  final String title, back, next;

  /// 名字后面的小字，例如不是今年时的年份。
  final String? note;
  final VoidCallback? onPick, onBack, onNext;

  /// 看全部账单时没有前后可翻。
  final bool arrows;

  /// 左边还有账本名，箭头靠紧一些。
  final bool tight;
  final Key? pickKey, titleKey;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final density = tight || FlowLayout.isWide(context)
        ? VisualDensity.compact
        : null;
    return Transform.translate(
      // The arrow itself, not the room around it, lines up with the figure.
      offset: Offset(arrows && !tight ? -13 : 0, 0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (arrows)
            IconButton(
              tooltip: back,
              visualDensity: density,
              onPressed: onBack,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
          Flexible(
            child: InkWell(
              key: pickKey,
              borderRadius: BorderRadius.circular(FlowRadius.segment),
              onTap: onPick,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: arrows ? 4 : 0,
                  vertical: 8,
                ),
                child: Text.rich(
                  TextSpan(
                    text: title,
                    children: [
                      if (note != null)
                        TextSpan(
                          text: '  $note',
                          style: FlowText.caption.copyWith(color: t.onTop2),
                        ),
                    ],
                  ),
                  key: titleKey,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FlowText.title.copyWith(color: t.onTop),
                ),
              ),
            ),
          ),
          if (arrows)
            IconButton(
              tooltip: next,
              visualDensity: density,
              onPressed: onNext,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
        ],
      ),
    );
  }
}
