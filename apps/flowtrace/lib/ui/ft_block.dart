import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_ledger.dart';
import 'ft_rows.dart';
import 'ft_text.dart';

/// 正文里的一段：左边名字，右边一句说明或一个操作，下面一条细线，然后是内容。
class FtBlock extends StatelessWidget {
  const FtBlock(
    this.title, {
    required this.children,
    this.note,
    this.action,
    super.key,
  });
  final String title;
  final String? note;

  /// 通常是 [FtTextAction]。
  final Widget? action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.symmetric(horizontal: FlowSpace.page(context)),
    child: FlowSide(
      0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FtSectionHeader(title, caption: note, trailing: action),
          ...children,
        ],
      ),
    ),
  );
}

/// 宽屏上并排的几栏，手机上依次往下排。
class FtSplit extends StatelessWidget {
  const FtSplit({required this.columns, this.gap = FlowLayout.gap, super.key});
  final List<List<Widget>> columns;
  final double gap;

  @override
  Widget build(BuildContext context) {
    if (!FlowLayout.isWide(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [for (final column in columns) ...column],
      );
    }
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: FlowSpace.page(context)),
      child: FlowSide(
        0,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, column) in columns.indexed) ...[
              if (i > 0) SizedBox(width: gap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: column,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 一行：名字、小字、金额。金额越大笔画越重，隐藏金额时 [yuan] 传 0。
///
/// 账单用 [FtBillLine]；这个用在分类、账户、月份这些合计上。
class FtLine extends StatelessWidget {
  const FtLine({
    required this.title,
    required this.amount,
    this.note = '',
    this.yuan = 0,
    this.bad = false,
    this.tone = FtTone.neutral,
    this.expanded,
    this.leading,
    this.onTap,
    super.key,
  });
  final String title, note, amount;
  final double yuan;

  /// 小字说的是坏事：超出预算。
  final bool bad;
  final FtTone tone;

  /// 点开会在下面展开时，现在是不是开着。
  final bool? expanded;
  final Widget? leading;
  final VoidCallback? onTap;

  static double heightOf(BuildContext context) =>
      (FlowLayout.isWide(context) ? 38 : 44) * FtBillLine.scaleOf(context);

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Semantics(
      button: onTap != null,
      expanded: expanded,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(FlowRadius.segment),
        child: SizedBox(
          height: heightOf(context),
          child: LayoutBuilder(
            builder: (context, box) => Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: FlowSpace.x3),
                ],
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          // A face takes its room from both sides.
                          maxWidth: leading == null
                              ? box.maxWidth * .46
                              : math.max(0, box.maxWidth * .6 - 52),
                        ),
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FlowText.bill.copyWith(
                            color: t.ink,
                            fontWeight: FlowHeft.title(yuan),
                          ),
                        ),
                      ),
                      if (note.isNotEmpty)
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.only(left: FlowSpace.x2),
                            child: Text(
                              note,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: FlowText.caption.copyWith(
                                color: bad ? t.danger : t.ink2,
                                fontFeatures: FlowText.tabular,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: FlowSpace.x3),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: box.maxWidth * (leading == null ? .5 : .4),
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      amount,
                      maxLines: 1,
                      style: FlowText.figureRow.copyWith(
                        fontSize: 17,
                        color: tone.color(t),
                        fontWeight: FlowHeft.amount(yuan),
                      ),
                    ),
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

/// 点开以后露出来的一块，高度慢慢撑开。
class FtMore extends StatelessWidget {
  const FtMore({required this.open, required this.child, super.key});
  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSize(
    duration: FlowMotion.of(context, FlowMotion.base),
    curve: FlowMotion.ease,
    alignment: Alignment.topCenter,
    child: open ? child : const SizedBox(width: double.infinity),
  );
}

/// 一格入口：小字是名字，大字是现在的样子。放在 [FtTiles] 里。
class FtTile extends StatelessWidget {
  const FtTile({
    required this.label,
    required this.value,
    required this.onTap,
    this.lead = false,
    this.expanded,
    this.warning = false,
    super.key,
  });
  final String label, value;
  final VoidCallback? onTap;

  /// 占一整行的主入口，实心的蓝。
  final bool lead;
  final bool? expanded;

  /// 现在的样子需要处理一下。
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final shape = BorderRadius.circular(FlowRadius.tile);
    final ink = lead
        ? t.onAccent
        : warning
        ? t.danger
        : t.ink;
    return Semantics(
      button: true,
      expanded: expanded,
      child: Material(
        color: lead ? t.fill : t.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: shape,
          side: expanded == true
              ? BorderSide(color: t.accent, width: 1.5)
              : BorderSide.none,
        ),
        child: InkWell(
          borderRadius: shape,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: lead
                        ? FlowText.bill.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w600,
                          )
                        : FlowText.caption.copyWith(color: t.ink2),
                  ),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: lead
                        ? FlowText.bodySmall.copyWith(color: ink)
                        : FlowText.bill.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w500,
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

/// 两格一行的入口；[FtTile.lead] 占一整行。
class FtTiles extends StatelessWidget {
  const FtTiles({required this.children, super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const gap = FlowSpace.x2;
    final rows = <Widget>[];
    var pair = <Widget>[];
    void close() {
      if (pair.isEmpty) return;
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: pair.first),
              const SizedBox(width: gap),
              Expanded(
                child: pair.length > 1 ? pair.last : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
      pair = [];
    }

    for (final child in children) {
      if (child is FtTile && child.lead) {
        close();
        rows.add(child);
      } else {
        pair.add(child);
        if (pair.length == 2) close();
      }
    }
    close();
    return Padding(
      padding: EdgeInsets.fromLTRB(
        FlowSpace.page(context),
        gap,
        FlowSpace.page(context),
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: gap),
            row,
          ],
        ],
      ),
    );
  }
}

/// 就地展开的板：浅底圆角，里面放一小段列表或设置。
class FtBoard extends StatelessWidget {
  const FtBoard({required this.child, super.key});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    margin: EdgeInsets.fromLTRB(
      FlowSpace.page(context),
      FlowSpace.x2,
      FlowSpace.page(context),
      0,
    ),
    padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
    decoration: BoxDecoration(
      color: context.ft.surface2,
      borderRadius: BorderRadius.circular(FlowRadius.tile),
    ),
    child: FlowSide(0, child: child),
  );
}

/// 一排操作：还款、记一笔、改余额。放得下就一行，放不下就换行。
class FtDoing extends StatelessWidget {
  const FtDoing({required this.children, super.key});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      FlowSpace.page(context),
      FlowSpace.x3,
      FlowSpace.page(context),
      6,
    ),
    child: Wrap(
      spacing: FlowSpace.x2,
      runSpacing: FlowSpace.x2,
      children: children,
    ),
  );
}

/// 账本立在书架上：记得越多书越厚。最右边的虚线框加一本新的。
class FtShelf extends StatelessWidget {
  const FtShelf({
    required this.children,
    this.onAdd,
    this.addKey,
    this.addLabel = '新账本',
    super.key,
  });

  /// 每本是一个 [FtSpine]，外面通常包一层 [FtDrop]。
  final Widget children;
  final VoidCallback? onAdd;
  final Key? addKey;
  final String addLabel;

  static double heightOf(BuildContext context) =>
      FlowLayout.isWide(context) ? 136 : 118;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final height = heightOf(context);
    return Container(
      height: height + 2,
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.topLine, width: 2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              // Spines stand on the shelf whether or not one is picked.
              child: SizedBox(
                height: height,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  widthFactor: 1,
                  child: children,
                ),
              ),
            ),
          ),
          if (onAdd != null) ...[
            const SizedBox(width: FlowSpace.x3),
            Tooltip(
              message: addLabel,
              child: InkWell(
                key: addKey,
                onTap: onAdd,
                child: CustomPaint(
                  painter: _Dashed(t.topFaint),
                  child: SizedBox(
                    width: 36,
                    height: height * .74,
                    child: Icon(
                      Icons.add_rounded,
                      size: 20,
                      color: t.onTop,
                      semanticLabel: addLabel,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 书架上的一本：竖写名字，[weight] 0–1 决定厚薄。
class FtSpine extends StatelessWidget {
  const FtSpine({
    required this.name,
    required this.weight,
    required this.selected,
    required this.onTap,
    this.faded = false,
    super.key,
  });
  final String name;
  final double weight;
  final bool selected, faded;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final height = FtShelf.heightOf(context);
    final letters = name.characters.toList();
    const size = 15.0;
    final most = ((height * .9 - 20) / (size * 1.25)).floor();
    final shown = letters.length > most
        ? [...letters.take(math.max(1, most - 1)), '…']
        : letters;
    // Letters lie on their side, like on a real spine.
    final latin = RegExp(r'^[\x00-\x7f]+$|[A-Za-z]{3}').hasMatch(name);
    final style = FlowText.body.copyWith(
      fontSize: size,
      height: 1.25,
      color: selected ? t.top : t.onTop.withValues(alpha: faded ? .6 : 1),
      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
    );
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: FlowMotion.of(context, FlowMotion.base),
          curve: FlowMotion.ease,
          width: 34 + weight.clamp(0, 1) * (wide ? 60 : 46),
          height: height * (selected ? 1 : .9),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: t.onTop.withValues(alpha: selected ? 1 : .2),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(6)),
          ),
          child: MediaQuery.withNoTextScaling(
            child: latin
                ? RotatedBox(
                    quarterTurns: 1,
                    child: SizedBox(
                      width: height * .9 - 16,
                      child: Text(
                        name,
                        maxLines: 1,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final letter in shown) Text(letter, style: style),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _Dashed extends CustomPainter {
  const _Dashed(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(0, size.height)
      ..lineTo(0, 6)
      ..quadraticBezierTo(0, 0, 6, 0)
      ..lineTo(size.width - 6, 0)
      ..quadraticBezierTo(size.width, 0, size.width, 6)
      ..lineTo(size.width, size.height);
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in path.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 7) {
        canvas.drawPath(metric.extractPath(at, at + 4), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashed old) => old.color != color;
}

/// 显示设置旁边的样子：蓝的一条写着花了多少，下面是几笔账。
class FtSample extends StatelessWidget {
  const FtSample({
    required this.lead,
    required this.value,
    required this.children,
    super.key,
  });
  final String lead, value;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: Container(
          margin: const EdgeInsets.only(top: FlowSpace.x2, bottom: 6),
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FlowRadius.tile),
            border: Border.all(color: t.line),
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FlowRadius.tile),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: t.top,
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        lead,
                        style: FlowText.bodySmall.copyWith(color: t.onTop),
                      ),
                      const SizedBox(width: FlowSpace.x2),
                      Text(
                        value,
                        style: FlowText.figure.copyWith(
                          color: t.onTop,
                          fontSize: 26,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
                child: FlowSide(0, child: Column(children: children)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
