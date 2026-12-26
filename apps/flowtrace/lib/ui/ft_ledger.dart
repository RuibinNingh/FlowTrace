import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_controls.dart';
import 'ft_rows.dart' show ftMarked;
import 'ft_text.dart';

/// 流水里的一笔：标题、分类小字、金额，一行写完。
///
/// [yuan] 是这笔有多大（主单位），决定标题和金额的笔画粗细；金额被隐藏时
/// 必须传 0，不然粗细会泄露大小。
class FtBillLine extends StatefulWidget {
  const FtBillLine({
    required this.title,
    required this.amount,
    this.detail,
    this.tag,
    this.leading,
    this.yuan = 0,
    this.tone = FtTone.expense,
    this.color,
    this.fresh = false,
    this.draft = false,
    this.dense = false,
    this.faint = false,
    this.hollow = false,
    this.tags = const [],
    this.titleMarks = const [],
    this.detailMarks = const [],
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.onSecondaryTapDown,
    super.key,
  });
  final String title, amount;

  /// 用户贴的标签，搜索结果里显示，放不下时截断。
  final List<String> tags;

  /// 标题和小字里要标出来的 [起, 止) 位置：搜到的字。
  final List<(int, int)> titleMarks, detailMarks;

  /// 正在选几笔时，这一笔选上了。
  final bool selected;
  final VoidCallback? onLongPress;

  /// 标题后面的小字，通常是分类。
  final String? detail;

  /// “退款”“有冲突”。
  final String? tag;
  final Widget? leading;
  final double yuan;
  final FtTone tone;

  /// 覆盖金额颜色（用户偏好“收入红”）。
  final Color? color;

  /// 刚出现的一笔，从强调色淡回墨色。
  final bool fresh;

  /// 正在写、还没记下的一笔。
  final bool draft;

  /// 桌面三栏里的紧凑行。
  final bool dense;

  /// 不算进上面那个数：别的币种、别人付的、不计入收支的。字浅一些，不分轻重。
  final bool faint;

  /// 退出的人留下的快照：金额只有轮廓，不算数。
  final bool hollow;
  final VoidCallback? onTap;
  final GestureTapDownCallback? onSecondaryTapDown;

  /// 一行的高度，跟着系统字号变。
  static double heightOf(BuildContext context, {bool dense = false}) =>
      (dense ? 30 : 44) * scaleOf(context);
  static double scaleOf(BuildContext context) =>
      math.max(1, MediaQuery.textScalerOf(context).scale(16) / 16);

  @override
  State<FtBillLine> createState() => _FtBillLineState();
}

class _FtBillLineState extends State<FtBillLine>
    with SingleTickerProviderStateMixin {
  late final _ink = AnimationController(vsync: this, value: 1);

  @override
  void initState() {
    super.initState();
    if (widget.fresh) _flash();
  }

  @override
  void didUpdateWidget(FtBillLine old) {
    super.didUpdateWidget(old);
    if (widget.fresh && !old.fresh) _flash();
  }

  void _flash() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final duration = FlowMotion.of(context, const Duration(milliseconds: 1200));
    if (duration == Duration.zero) return;
    _ink
      ..duration = duration
      ..forward(from: 0);
  });

  @override
  void dispose() {
    _ink.dispose();
    super.dispose();
  }

  /// A style with a paint of its own must not carry a colour as well.
  TextStyle _outline(Color ink) => TextStyle(
    inherit: false,
    fontFamily: FlowText.figureRow.fontFamily,
    fontFamilyFallback: FlowText.figureRow.fontFamilyFallback,
    fontFeatures: FlowText.figureRow.fontFeatures,
    fontSize: widget.dense ? 16 : FlowText.figureRow.fontSize,
    height: FlowText.figureRow.height,
    letterSpacing: .4,
    fontWeight: FontWeight.w700,
    foreground: Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .8
      ..color = ink,
  );

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final light = widget.faint || widget.hollow;
    final yuan = light ? 0.0 : widget.yuan;
    final amountInk = light ? t.ink2 : widget.color ?? widget.tone.color(t);
    return GestureDetector(
      onSecondaryTapDown: widget.onSecondaryTapDown,
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        borderRadius: BorderRadius.circular(FlowRadius.segment),
        child: SizedBox(
          height: FtBillLine.heightOf(context, dense: widget.dense),
          child: AnimatedBuilder(
            animation: _ink,
            builder: (context, _) {
              Color ink(Color to) => widget.draft
                  ? t.accent
                  : Color.lerp(
                      t.accent,
                      to,
                      Curves.easeOut.transform(_ink.value),
                    )!;
              return LayoutBuilder(
                builder: (context, box) => Row(
                  children: [
                    if (widget.leading != null) ...[
                      widget.leading!,
                      const SizedBox(width: FlowSpace.x3),
                    ],
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, words) => Row(
                          children: [
                            Flexible(
                              child: Text.rich(
                                ftMarked(
                                  context,
                                  widget.title,
                                  widget.titleMarks,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style:
                                    (widget.dense
                                            ? FlowText.body
                                            : FlowText.bill)
                                        .copyWith(
                                          color: ink(light ? t.ink2 : t.ink),
                                          fontWeight: FlowHeft.title(yuan),
                                        ),
                              ),
                            ),
                            if (widget.detail case final detail?) ...[
                              const SizedBox(width: FlowSpace.x2),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  // A long amount leaves the words less room.
                                  maxWidth: math.min(
                                    box.maxWidth * .42,
                                    words.maxWidth * .6,
                                  ),
                                ),
                                child: Text.rich(
                                  ftMarked(context, detail, widget.detailMarks),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: FlowText.caption.copyWith(
                                    color: ink(t.ink2),
                                  ),
                                ),
                              ),
                            ],
                            for (final tag in widget.tags) ...[
                              const SizedBox(width: 6),
                              Flexible(child: FtTag('#$tag')),
                            ],
                            if (widget.tag case final tag?) ...[
                              const SizedBox(width: 6),
                              FtTag(tag),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: FlowSpace.x3),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .5),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          widget.amount,
                          maxLines: 1,
                          style: widget.hollow
                              ? _outline(ink(amountInk))
                              : FlowText.figureRow.copyWith(
                                  fontSize: widget.dense ? 16 : null,
                                  color: ink(amountInk),
                                  fontWeight: FlowHeft.amount(yuan),
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// 一天：左边是日期，右边是那天的几笔。
class FtDayBlock extends StatelessWidget {
  const FtDayBlock({
    required this.day,
    required this.children,
    this.word,
    this.here = false,
    this.faded = false,
    this.dense = false,
    this.divider = true,
    super.key,
  });

  /// 几号，例如 `25`；也可以是一段 `26–31`。
  final String day;

  /// 日期下面的小字：“今天”“周四”。桌面紧凑排法不显示。
  final String? word;
  final List<Widget> children;

  /// 走势线正停在这一天。
  final bool here;

  /// 正在看别的某一天，这一天先退后。
  final bool faded, dense, divider;

  static const _pad = 6.0;

  /// 有 [lines] 笔时整块有多高；列表据此直接定位到某一天。
  static double heightOf(BuildContext context, int lines) =>
      lines * FtBillLine.heightOf(context) +
      _pad * 2 +
      FtBillLine.scaleOf(context) * 2;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final range = day.length > 2;
    final date = range
        ? FlowText.bodySmall.copyWith(
            color: t.ink2,
            fontWeight: FontWeight.w500,
          )
        : FlowText.day.copyWith(
            color: here ? t.accent : t.ink,
            fontSize: dense ? 17 : null,
          );
    final line = FtBillLine.heightOf(context, dense: dense);
    final scale = FtBillLine.scaleOf(context);
    return AnimatedOpacity(
      opacity: faded ? .32 : 1,
      duration: FlowMotion.of(context, FlowMotion.fast),
      child: Padding(
        padding: dense
            ? const EdgeInsets.symmetric(vertical: 3)
            : EdgeInsets.symmetric(horizontal: FlowSpace.page(context)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: dense ? 44 : FlowSpace.dayColumn,
              child: Padding(
                padding: EdgeInsets.only(
                  top: (dense ? 0 : _pad) + (line - 21 * scale) / 2,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 21 * scale,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(day, maxLines: 1, style: date),
                      ),
                    ),
                    if (word != null && !dense)
                      // A fixed height: a day with a single bill has just
                      // enough room for both, whatever the text size.
                      Container(
                        margin: const EdgeInsets.only(top: 4),
                        height: 13 * scale,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            word!,
                            maxLines: 1,
                            style: FlowText.captionSmall.copyWith(
                              color: t.ink2,
                              fontSize: 12,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: dense || !divider
                      ? null
                      : Border(bottom: BorderSide(color: t.line)),
                ),
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: dense ? 0 : _pad),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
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
