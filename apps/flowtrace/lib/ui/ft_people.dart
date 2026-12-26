import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_drop.dart';
import 'ft_face.dart';
import 'ft_fill.dart';
import 'ft_ledger.dart';

/// 一个人一根柱。
@immutable
final class FtColumn {
  const FtColumn(
    this.value,
    this.name,
    this.part, {
    this.text = '',
    this.says,
    this.fill = FtFill.solid,
  });
  final Object value;
  final String name;

  /// 占最高那根的多少，0 到 1。金额隐藏时每根给一样的。
  final double part;

  /// 柱子上面的数；金额隐藏时留空。
  final String text;

  /// 读屏念什么。
  final String? says;
  final FtFill fill;
}

/// 谁付了多少，一人一根。放在 [FtTopArea] 里；点一根只看这个人，再点取消。
class FtColumns extends StatelessWidget {
  const FtColumns({
    required this.columns,
    required this.selected,
    required this.onSelected,
    super.key,
  });
  final List<FtColumn> columns;
  final Object? selected;
  final ValueChanged<Object?>? onSelected;

  static const _least = 62.0;

  @override
  Widget build(BuildContext context) {
    final t = context.ft, wide = FlowLayout.isWide(context);
    final scale = FtBillLine.scaleOf(context);
    final line = 18 * scale, tall = wide ? 104.0 : 96.0;
    final height = tall + line * 2 + 14;
    void choose(Object value) =>
        onSelected?.call(value == selected ? null : value);
    return LayoutBuilder(
      builder: (context, box) {
        final gap = wide ? 24.0 : 6.0, n = math.max(1, columns.length);
        final each = math.max(
          _least * scale,
          math.min(
            wide ? 92.0 * scale : 88.0 * scale,
            (box.maxWidth - gap * (n - 1)) / n,
          ),
        );
        final all = each * n + gap * (n - 1), scrolls = all > box.maxWidth + .5;
        final row = FtDrop(
          selected: selected,
          onSelected: onSelected == null ? null : choose,
          radius: 16,
          outset: 2,
          picture: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, one) in columns.indexed) ...[
                if (i > 0) SizedBox(width: gap),
                FtDropSpot(
                  key: ValueKey(one.value),
                  value: one.value,
                  child: SizedBox(
                    width: each,
                    height: height,
                    child: _column(context, t, one, tall, line, wide, choose),
                  ),
                ),
              ],
            ],
          ),
        );
        if (scrolls) {
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: row,
          );
        }
        return Align(
          alignment: wide ? Alignment.centerLeft : Alignment.center,
          child: row,
        );
      },
    );
  }

  Widget _column(
    BuildContext context,
    FlowTokens t,
    FtColumn one,
    double tall,
    double line,
    bool wide,
    void Function(Object) choose,
  ) {
    final on = one.value == selected;
    Widget words(String text, FontWeight weight) => SizedBox(
      height: line,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: FlowText.caption.copyWith(
          color: t.onTop,
          fontSize: 13,
          height: 18 / 13,
          fontWeight: weight,
          fontFeatures: FlowText.tabular,
        ),
      ),
    );
    return Semantics(
      button: true,
      selected: on,
      label: one.says ?? '${one.name} ${one.text}',
      excludeSemantics: true,
      onTap: onSelected == null ? null : () => choose(one.value),
      child: InkWell(
        key: ValueKey('column-${one.value}'),
        overlayColor: FtDrop.overlay(context),
        splashFactory: NoSplash.splashFactory,
        borderRadius: BorderRadius.circular(16),
        onTap: onSelected == null ? null : () => choose(one.value),
        child: AnimatedOpacity(
          opacity: selected == null || on ? 1 : .55,
          duration: FlowMotion.of(context, FlowMotion.fast),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: words(one.text, FontWeight.w600),
              ),
              const SizedBox(height: 4),
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: one.part.clamp(0, 1).toDouble()),
                duration: FlowMotion.of(context, FlowMotion.turn),
                curve: FlowMotion.ease,
                builder: (context, part, _) => CustomPaint(
                  size: Size(wide ? 56 : 44, math.max(3, part * tall)),
                  painter: FtFillPainter(
                    fill: one.fill,
                    ink: t.onTop,
                    shape: const BorderRadius.vertical(
                      top: Radius.circular(9),
                      bottom: Radius.circular(3),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              words(one.name, on ? FontWeight.w600 : FontWeight.w400),
              const SizedBox(height: 4),
            ],
          ),
        ),
      ),
    );
  }
}

/// [FtFaces] 里的一个人，或者最后那个“加一个”。
@immutable
final class FtFacing {
  const FtFacing(this.value, this.name, this.face, {this.faint = false});
  final Object value;
  final String name;

  /// 通常是 56 大的 [FtFace]。
  final Widget face;
  final bool faint;
}

/// 顶部的一排人：头像在上，名字在下。给出 [onSelected] 时点一个只看这个人；
/// 不给时只是介绍有谁。
class FtFaces extends StatelessWidget {
  const FtFaces({
    required this.people,
    this.selected,
    this.onSelected,
    super.key,
  });
  final List<FtFacing> people;
  final Object? selected;
  final ValueChanged<Object?>? onSelected;

  @override
  Widget build(BuildContext context) {
    final t = context.ft, live = onSelected != null;
    void choose(Object value) =>
        onSelected?.call(value == selected ? null : value);
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, one) in people.indexed) ...[
          if (i > 0) const SizedBox(width: 4),
          _spot(
            one,
            Semantics(
              button: live,
              selected: live ? one.value == selected : null,
              child: InkWell(
                key: ValueKey('facing-${one.value}'),
                overlayColor: FtDrop.overlay(context),
                splashFactory: NoSplash.splashFactory,
                borderRadius: BorderRadius.circular(20),
                onTap: live ? () => choose(one.value) : null,
                child: AnimatedOpacity(
                  opacity: selected == null || one.value == selected ? 1 : .6,
                  duration: FlowMotion.of(context, FlowMotion.fast),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 78,
                      maxWidth: 104,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          one.face,
                          const SizedBox(height: 7),
                          Text(
                            one.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: FlowText.bodySmall.copyWith(
                              color: one.faint ? t.onTop2 : t.onTop,
                              fontWeight: one.value == selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: live
          ? FtDrop(
              selected: selected,
              onSelected: choose,
              radius: 20,
              picture: true,
              child: row,
            )
          : row,
    );
  }

  Widget _spot(FtFacing one, Widget child) => onSelected == null
      ? child
      : FtDropSpot(key: ValueKey(one.value), value: one.value, child: child);
}

/// 一件事和对它的回答：“阿宁想请一个人加入”　同意　不同意。
class FtNotice extends StatelessWidget {
  const FtNotice({
    required this.title,
    this.detail,
    this.leading,
    this.answers = const [],
    super.key,
  });
  final String title;
  final String? detail;
  final Widget? leading;

  /// 通常是 [FtAnswer] 或 [FtTextAction]；放不下时换到下一行。
  final List<Widget> answers;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: FlowSpace.page(context),
        vertical: FlowSpace.x2,
      ),
      child: Row(
        children: [
          if (leading case final leading?) ...[
            leading,
            const SizedBox(width: FlowSpace.x3),
          ],
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: FlowSpace.x3,
              runSpacing: FlowSpace.x1,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: FlowText.body.copyWith(color: t.ink)),
                    if (detail case final detail?)
                      Text(
                        detail,
                        style: FlowText.caption.copyWith(color: t.ink2),
                      ),
                  ],
                ),
                if (answers.isNotEmpty)
                  Wrap(spacing: FlowSpace.x2, children: answers),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 几种做法选一种，每种下面有一句说明；选中的那种可以再展开 [child]。
class FtWay extends StatelessWidget {
  const FtWay({
    required this.title,
    required this.note,
    required this.selected,
    required this.onTap,
    this.child,
    super.key,
  });
  final String title, note;
  final bool selected;
  final VoidCallback? onTap;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final t = context.ft, x = FlowSpace.page(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          inMutuallyExclusiveGroup: true,
          checked: selected,
          button: true,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(FlowRadius.segment),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 62),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: x, vertical: 8),
                child: Row(
                  children: [
                    AnimatedContainer(
                      duration: FlowMotion.of(context, FlowMotion.fast),
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? t.accent : t.ink2,
                          width: selected ? 7 : 1.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: FlowSpace.x3),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: FlowText.bodyStrong.copyWith(color: t.ink),
                          ),
                          Text(
                            note,
                            style: FlowText.caption.copyWith(color: t.ink2),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (selected && child != null)
          Padding(
            padding: EdgeInsets.fromLTRB(x + 34, 0, x, FlowSpace.x3),
            child: child,
          ),
        Divider(
          height: 1,
          thickness: 1,
          indent: x,
          endIndent: x,
          color: t.line,
        ),
      ],
    );
  }
}
