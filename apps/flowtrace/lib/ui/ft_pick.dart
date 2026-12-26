import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'flow_tokens.dart';
import 'ft_controls.dart';
import 'ft_drop.dart';
import 'ft_feedback.dart';

/// 一行设置：左边名字，右边几个短选项，当前那个下面垫着水滴。
///
/// 选项多或者字长时用 `FtChoiceItem`。放在 [FtBlock] 或 `FtGroup` 里。
class FtOptionItem<T extends Object> extends StatelessWidget {
  const FtOptionItem({
    required this.title,
    required this.value,
    required this.options,
    required this.onChanged,
    this.subtitle,
    this.ground,
    super.key,
  });
  final String title;
  final String? subtitle;
  final T? value;
  final List<FtOption<T>> options;

  /// 为 null 时只看不能选。
  final ValueChanged<T>? onChanged;

  /// 这一行背后的底色；在 `FtBoard` 里要给出。
  final Color? ground;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Container(
      constraints: const BoxConstraints(minHeight: 54),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: FlowText.body.copyWith(color: t.ink)),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: FlowText.captionSmall.copyWith(color: t.ink2),
                    ),
                ],
              ),
            ),
            const SizedBox(width: FlowSpace.x2),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .74),
              // The last word ends where the numbers above and below end.
              child: Transform.translate(
                offset: const Offset(11, 0),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  reverse: true,
                  clipBehavior: Clip.none,
                  child: FtOptions<T>(
                    options: options,
                    selected: value,
                    ground: ground,
                    onSelected: onChanged == null
                        ? null
                        : (next) {
                            if (next != value) onChanged!(next);
                          },
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一到三十一日里选一天：每月从几日算起、几日出账。
class FtDayPick extends StatelessWidget {
  const FtDayPick({
    required this.selected,
    required this.onSelected,
    this.ground,
    super.key,
  });
  final int? selected;
  final ValueChanged<int>? onSelected;
  final Color? ground;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return FtDrop(
      selected: selected,
      ground: ground,
      height: 34,
      onSelected: onSelected == null ? null : (day) => onSelected!(day as int),
      child: Column(
        children: [
          for (var row = 0; row < 5; row++)
            Row(
              children: [
                for (var day = row * 7 + 1; day <= row * 7 + 7; day++)
                  Expanded(
                    child: day > 31
                        ? const SizedBox.shrink()
                        : Center(
                            child: FtDropSpot(
                              value: day,
                              child: Semantics(
                                button: true,
                                selected: day == selected,
                                label: '$day 日',
                                excludeSemantics: true,
                                onTap: onSelected == null
                                    ? null
                                    : () => onSelected!(day),
                                child: InkWell(
                                  key: ValueKey('day-$day'),
                                  overlayColor: FtDrop.overlay(context),
                                  splashFactory: NoSplash.splashFactory,
                                  customBorder: const CircleBorder(),
                                  onTap: onSelected == null
                                      ? null
                                      : () => onSelected!(day),
                                  child: SizedBox(
                                    width: 34,
                                    height: 42,
                                    child: Center(
                                      child: MediaQuery.withClampedTextScaling(
                                        maxScaleFactor: 1.3,
                                        child: Text(
                                          '$day',
                                          style: FlowText.bodySmall.copyWith(
                                            color: day == selected
                                                ? t.ink
                                                : t.ink2,
                                            fontWeight: day == selected
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            fontFeatures: FlowText.tabular,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

/// 只给看一次的东西：邀请码、密钥。可以选中，旁边一个“复制”。
class FtSecret extends StatelessWidget {
  const FtSecret({
    required this.label,
    required this.value,
    this.copied = '已复制',
    this.valueKey,
    this.copyKey,
    super.key,
  });
  final String label, value, copied;
  final Key? valueKey, copyKey;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Container(
      margin: const EdgeInsets.only(top: FlowSpace.x3),
      padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
      decoration: BoxDecoration(
        color: t.surface2,
        borderRadius: BorderRadius.circular(FlowRadius.tile),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: FlowText.caption.copyWith(color: t.ink2)),
                const SizedBox(height: 2),
                SelectableText(
                  value,
                  key: valueKey,
                  style: FlowText.bill.copyWith(
                    color: t.ink,
                    fontWeight: FontWeight.w600,
                    fontFeatures: FlowText.tabular,
                  ),
                ),
              ],
            ),
          ),
          FtButton.text(
            '复制',
            key: copyKey,
            onPressed: () async {
              var said = copied;
              try {
                await Clipboard.setData(ClipboardData(text: value));
              } catch (_) {
                said = '没能复制，请选中文字后手动复制。';
              }
              if (context.mounted) showFtToast(context, said);
            },
          ),
        ],
      ),
    );
  }
}

/// [FtVersus] 的一边：谁那里、写着什么、多少钱，最下面一句是点了会怎样。
@immutable
final class FtVersusSide {
  const FtVersusSide({
    required this.who,
    required this.title,
    required this.action,
    this.note = '',
    this.amount = '',
    this.yuan = 0,
    this.onTap,
    this.key,
  });
  final String who, title, note, amount, action;
  final double yuan;

  /// 为 null 时只看不能选。
  final VoidCallback? onTap;
  final Key? key;
}

/// 同一笔账的两个样子并排放着，点一边就留那一边。
class FtVersus extends StatelessWidget {
  const FtVersus({required this.sides, super.key});
  final List<FtVersusSide> sides;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(
      horizontal: FlowSpace.page(context),
      vertical: FlowSpace.x2,
    ),
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, side) in sides.indexed) ...[
            if (i > 0) const SizedBox(width: FlowSpace.x2),
            Expanded(child: _side(context, side)),
          ],
        ],
      ),
    ),
  );

  Widget _side(BuildContext context, FtVersusSide side) {
    final t = context.ft;
    final shape = BorderRadius.circular(FlowRadius.tile);
    final small = FlowText.caption.copyWith(color: t.ink2);
    return Semantics(
      button: true,
      enabled: side.onTap != null,
      child: Material(
        color: t.surface2,
        borderRadius: shape,
        child: InkWell(
          key: side.key,
          borderRadius: shape,
          onTap: side.onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(side.who, style: small),
                const SizedBox(height: FlowSpace.x1),
                Text(
                  side.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: FlowText.bill.copyWith(
                    color: t.ink,
                    fontWeight: FlowHeft.title(side.yuan),
                  ),
                ),
                if (side.note.isNotEmpty) Text(side.note, style: small),
                if (side.amount.isNotEmpty)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      side.amount,
                      style: FlowText.figureRow.copyWith(
                        color: t.ink,
                        fontWeight: FlowHeft.amount(side.yuan),
                      ),
                    ),
                  ),
                const Spacer(),
                const SizedBox(height: FlowSpace.x2),
                Text(
                  side.action,
                  style: FlowText.bodySmall.copyWith(
                    color: side.onTap == null ? t.ink3 : t.accent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
