import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'flow_tokens.dart';
import 'ft_swap.dart';
import 'ft_top.dart';

/// 顶栏：返回按钮（可选）+ 标题 + 右侧操作，铺在顶部的蓝上。
///
/// 自己搭 `Scaffold` 时作为 `appBar`；一般直接用 [FtPage] 或 [FtTopPage]。
class FtTopBar extends StatelessWidget implements PreferredSizeWidget {
  const FtTopBar({
    this.title,
    this.titleWidget,
    this.actions = const [],
    this.back,
    this.leading,
    this.maxWidth = double.infinity,
    super.key,
  });
  final String? title;
  final Widget? titleWidget;
  final List<Widget> actions;

  /// 让标题和下面限了宽的正文对齐。
  final double maxWidth;

  /// 是否显示返回按钮；默认：能返回时显示。
  final bool? back;
  final Widget? leading;

  static const double height = 56;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) => FtTopArea(
    child: SafeArea(
      bottom: false,
      child: FlowSide(
        FtTopPage.sideFor(context, maxWidth),
        child: FtTopRow(
          title: title,
          titleWidget: titleWidget,
          actions: actions,
          back: back,
          leading: leading,
        ),
      ),
    ),
  );
}

/// 顶栏里的那一行，返回箭头和图标按钮的边缘与正文对齐。
class FtTopRow extends StatelessWidget {
  const FtTopRow({
    this.title,
    this.titleWidget,
    this.actions = const [],
    this.back,
    this.leading,
    this.height = FtTopBar.height,
    super.key,
  });
  final String? title;
  final Widget? titleWidget;
  final List<Widget> actions;
  final bool? back;
  final Widget? leading;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final canPop = back ?? (ModalRoute.of(context)?.canPop ?? false);
    final first = leading ?? (canPop ? const BackButton() : null);
    final x = FlowSpace.page(context);
    // An icon has 13 empty pixels around it.
    return Padding(
      padding: EdgeInsets.only(
        left: first == null ? x : x - 13,
        right: actions.isEmpty ? x : x - 13,
      ),
      child: SizedBox(
        height: height,
        child: Row(
          children: [
            if (first != null) ...[first, const SizedBox(width: 2)],
            Expanded(
              child:
                  titleWidget ??
                  Semantics(
                    header: true,
                    child: Text(
                      title ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: FlowText.title.copyWith(color: t.onTop),
                    ),
                  ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

/// 电脑上浮着的导航旁边那一行：账本和同步状态。由应用外壳给出，
/// [FtTopPage] 和流水页把它放在顶部的蓝里。
class FtTopLine extends InheritedWidget {
  const FtTopLine({required this.line, required super.child, super.key});
  final Widget line;
  static Widget? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FtTopLine>()?.line;
  @override
  bool updateShouldNotify(FtTopLine old) => line != old.line;
}

/// 流迹的一页：顶部的蓝里依次是标题、一个数字和一句话、一张图、一排选项，
/// 下面是正文。
///
/// 手机上往下滚时，数字和图先退走，只留选项那一行（二级页面留标题行）。
/// 正文里的组件用 [FlowSpace.page] 取边距就会和顶部对齐。
class FtTopPage extends StatefulWidget {
  const FtTopPage({
    this.children = const [],
    this.slivers,
    this.title,
    this.bar,
    this.actions = const [],
    this.back,
    this.figure,
    this.picture,
    this.beside = false,
    this.options,
    this.more,
    this.id,
    this.bottom,
    this.controller,
    this.listKey,
    this.maxWidth = FlowLayout.page,
    this.onRefresh,
    super.key,
  });
  final String? title;

  /// 代替标题的一行，例如左右翻月。
  final Widget? bar;
  final List<Widget> actions;
  final bool? back;

  /// 通常是 [FtTopFigure]。
  final Widget? figure;
  final Widget? picture;

  /// 宽屏上图放在数字右边，不另占一行。
  final bool beside;

  /// 左右两组选项，通常是 [FtOptions]；宽屏上都在标题行右边。
  final Widget? options, more;

  /// 正文。[slivers] 用在很长的列表上，两者取一。
  final List<Widget> children;
  final List<Widget>? slivers;

  /// 换了就把正文淡出再淡入，并回到正文开头。
  final Object? id;

  /// 固定在底部的操作，通常是 [FtActionBar]。
  final Widget? bottom;
  final ScrollController? controller;
  final Key? listKey;
  final double maxWidth;
  final RefreshCallback? onRefresh;

  /// 滚回顶部：在正文里点了一项，变化却在上面的图里时用。[context] 是正文里的。
  static void toTop(BuildContext context) {
    final at = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (at == null || at.pixels <= 0) return;
    if (MediaQuery.disableAnimationsOf(context)) return at.jumpTo(0);
    at.animateTo(0, duration: FlowMotion.turn, curve: FlowMotion.ease);
  }

  /// 内容最宽 [maxWidth] 时左右该留多少。
  static double sideFor(BuildContext context, double maxWidth) {
    final width = MediaQuery.sizeOf(context).width;
    final side = width >= FlowLayout.wide ? FlowSpace.wide : FlowSpace.x5;
    if (!maxWidth.isFinite) return side;
    // Narrow pages keep their own margins inside their width.
    final inner = maxWidth >= FlowLayout.page ? maxWidth : maxWidth - side * 2;
    return math.max(side, (width - inner) / 2);
  }

  @override
  State<FtTopPage> createState() => _FtTopPageState();
}

class _FtTopPageState extends State<FtTopPage> {
  ScrollController? _own;
  ScrollController get _scroll =>
      widget.controller ?? (_own ??= ScrollController());
  final _top = GlobalKey();

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  /// New content starts at its beginning, but the top stays as small as it is.
  void _toStart() {
    if (!_scroll.hasClients) return;
    final top = _top.currentContext?.findRenderObject();
    final folded = top is _RenderTop ? top.travel : 0.0;
    if (_scroll.offset > folded) _scroll.jumpTo(folded);
  }

  @override
  Widget build(BuildContext context) {
    final wide = FlowLayout.isWide(context);
    final canPop = widget.back ?? (ModalRoute.of(context)?.canPop ?? false);
    final line = wide ? FtTopLine.of(context) : null;
    final around = MediaQuery.paddingOf(context);
    final side = FtTopPage.sideFor(context, widget.maxWidth);
    final options = widget.options, more = widget.more;
    final row = FtTopRow(
      title: widget.title,
      // With options at the far right, the page's own buttons stay by its name.
      titleWidget:
          widget.bar ??
          (wide && options != null && widget.actions.isNotEmpty
              ? Row(
                  children: [
                    Flexible(
                      child: Semantics(
                        header: true,
                        child: Text(
                          widget.title ?? '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: FlowText.title.copyWith(
                            color: context.ft.onTop,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: FlowSpace.x2),
                    ...widget.actions,
                  ],
                )
              : null),
      back: widget.back,
      height: wide ? 44 : 48,
      actions: [
        if (!wide || options == null || widget.bar != null) ...widget.actions,
        if (wide && options != null) ...[
          const SizedBox(width: FlowSpace.x5),
          Flexible(flex: 3, child: _scrolling(options)),
        ],
        if (wide && more != null) ...[const SizedBox(width: 22), more],
      ],
    );
    final figure = widget.figure == null
        ? null
        : Padding(
            padding: EdgeInsets.fromLTRB(side, 6, side, 0),
            child: widget.figure,
          );
    final picture = widget.picture == null
        ? null
        : Padding(
            padding: EdgeInsets.fromLTRB(side, wide ? 22 : 18, side, 0),
            child: widget.picture,
          );
    final foot = wide
        ? 26.0
        : options == null && more == null
        ? 20.0
        : 0.0;
    final Widget? middle = figure == null && picture == null
        ? null
        : wide && widget.beside && figure != null && picture != null
        ? Padding(
            padding: EdgeInsets.only(bottom: foot),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(child: figure),
                Flexible(child: picture),
              ],
            ),
          )
        : Column(
            // From the bottom up: the figure is painted over the picture, whose
            // glass can reach a little above it.
            verticalDirection: VerticalDirection.up,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: foot),
              ?picture,
              ?figure,
            ],
          );
    final tabs = wide || (options == null && more == null)
        ? null
        : Padding(
            padding: EdgeInsets.fromLTRB(0, 8, 0, 4),
            child: Row(
              children: [
                Expanded(
                  child: options == null
                      ? const SizedBox.shrink()
                      : _scrolling(options, side: side - 11),
                ),
                if (more != null) ...[
                  if (options != null) const SizedBox(width: FlowSpace.x2),
                  more,
                  SizedBox(width: side - 11),
                ],
              ],
            ),
          );
    Widget area(Widget child) => FtTopArea(child: child);
    final pinned = canPop || tabs == null;
    final header = _TopSliver(
      key: _top,
      pinned: !wide || line == null ? pinned : null,
      under: around.top,
      color: context.ft.top,
      bar: area(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(height: around.top),
            if (line != null)
              SizedBox(
                height: FlowLayout.shell,
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: side),
                  child: line,
                ),
              )
            else if (wide)
              const SizedBox(height: FlowSpace.x2),
            row,
          ],
        ),
      ),
      middle: middle == null ? null : area(middle),
      tabs: tabs == null ? null : area(tabs),
    );
    final below = SizedBox(
      height:
          (widget.bottom == null
              ? FlowSpace.x12
              : FlowSpace.x12 + FtActionBar.room) +
          around.bottom,
    );
    final body = widget.slivers ?? [SliverList.list(children: widget.children)];
    Widget page = CustomScrollView(
      key: widget.listKey,
      controller: _scroll,
      physics: widget.onRefresh == null
          ? null
          : const AlwaysScrollableScrollPhysics(),
      slivers: [
        header,
        FtSwap.sliver(
          id: widget.id,
          onSwap: _toStart,
          child: SliverMainAxisGroup(slivers: body),
        ),
        SliverToBoxAdapter(child: below),
      ],
    );
    if (widget.onRefresh case final refresh?) {
      page = RefreshIndicator(
        onRefresh: refresh,
        edgeOffset: around.top + 48,
        child: page,
      );
    }
    final scaffold = Scaffold(
      body: FlowSide(
        side,
        child: widget.bottom == null
            ? page
            : Stack(
                children: [
                  Positioned.fill(child: page),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: widget.bottom!,
                  ),
                ],
              ),
      ),
    );
    if (widget.bottom == null) return scaffold;
    // A toast appears above the button, never on it.
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        snackBarTheme: theme.snackBarTheme.copyWith(
          insetPadding: const EdgeInsets.fromLTRB(15, 5, 15, FtActionBar.room),
        ),
      ),
      child: scaffold,
    );
  }

  static Widget _scrolling(Widget child, {double side = 0}) => Align(
    alignment: side == 0 ? Alignment.centerRight : Alignment.centerLeft,
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: side),
      child: child,
    ),
  );
}

enum _Part { bar, middle, tabs }

/// The blue top as a sliver. The middle fades away while it scrolls; the bar
/// or the row of options stays.
class _TopSliver extends SlottedMultiChildRenderObjectWidget<_Part, RenderBox> {
  const _TopSliver({
    required this.bar,
    required this.middle,
    required this.tabs,
    required this.pinned,
    required this.under,
    required this.color,
    super.key,
  });
  final Widget bar;
  final Widget? middle, tabs;

  /// Whether the bar stays; null when nothing does.
  final bool? pinned;

  /// The room of the status bar.
  final double under;
  final Color color;

  @override
  Iterable<_Part> get slots => _Part.values;
  @override
  Widget? childForSlot(_Part slot) => switch (slot) {
    _Part.bar => bar,
    _Part.middle => middle,
    _Part.tabs => tabs,
  };
  @override
  _RenderTop createRenderObject(BuildContext context) =>
      _RenderTop(pinned, under, color);
  @override
  void updateRenderObject(BuildContext context, _RenderTop box) => box
    ..pinned = pinned
    ..under = under
    ..color = color;
}

class _RenderTop extends RenderSliver
    with
        SlottedContainerRenderObjectMixin<_Part, RenderBox>,
        RenderSliverHelpers {
  _RenderTop(this._pinned, this._under, this._color);
  bool? _pinned;
  set pinned(bool? value) {
    if (value == _pinned) return;
    _pinned = value;
    markNeedsLayout();
  }

  double _under;
  set under(double value) {
    if (value == _under) return;
    _under = value;
    markNeedsLayout();
  }

  Color _color;
  set color(Color value) {
    if (value == _color) return;
    _color = value;
    markNeedsPaint();
  }

  final _fade = LayerHandle<OpacityLayer>();
  double _full = 0, _keep = 0, _shrink = 0;

  /// How far the page scrolls until the top is at its smallest.
  double get travel => _full - _keep;

  RenderBox? get _bar => childForSlot(_Part.bar);
  RenderBox? get _middle => childForSlot(_Part.middle);
  RenderBox? get _tabs => childForSlot(_Part.tabs);
  double _of(RenderBox? box) => box?.size.height ?? 0;

  // Paint order: the bar and the options cover the middle.
  @override
  Iterable<RenderBox> get children => [?_middle, ?_bar, ?_tabs];

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void performLayout() {
    for (final child in children) {
      child.layout(constraints.asBoxConstraints(), parentUsesSize: true);
    }
    _full = _of(_bar) + _of(_middle) + _of(_tabs);
    _keep = switch (_pinned) {
      null => 0,
      true => _of(_bar) + _of(_tabs),
      false => _under + _of(_tabs),
    };
    final room = constraints.remainingPaintExtent;
    final offset = constraints.scrollOffset;
    final shown = math.max(_keep, _full - offset);
    _shrink = math.min(offset, _full - _keep);
    final painted = math.min(math.max(shown, 0.0), room);
    geometry = SliverGeometry(
      scrollExtent: _full,
      paintExtent: painted,
      layoutExtent: (_full - offset).clamp(0.0, painted),
      maxPaintExtent: _full,
      maxScrollObstructionExtent: _keep,
      hasVisualOverflow: true,
    );
  }

  double get _shown => _full - _keep <= 0
      ? 1
      : (1 - _shrink / (_full - _keep) * 1.25).clamp(0.0, 1.0);

  @override
  double childMainAxisPosition(RenderBox child) {
    // Without a pinned part everything leaves with the page.
    final up = _pinned == null ? constraints.scrollOffset : _shrink;
    if (child == _tabs) return _full - up - _of(_tabs);
    if (child == _middle) return _of(_bar) - up;
    return _pinned == true ? 0 : -up;
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.translateByDouble(0, childMainAxisPosition(child), 0, 1);

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) {
    for (final child in [?_tabs, ?_bar, ?_middle]) {
      if (_pinned != null && _shown == 0 && _faded(child)) continue;
      if (hitTestBoxChild(
        BoxHitTestResult.wrap(result),
        child,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      )) {
        return true;
      }
    }
    return false;
  }

  bool _faded(RenderBox child) =>
      child == _middle || child == _bar && _pinned == false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final extent = geometry!.paintExtent;
    if (extent <= 0) return;
    // Pulled down past the start, the blue comes along.
    final over = math.min(constraints.overlap, 0.0);
    context.canvas.drawRect(
      Rect.fromLTRB(
        offset.dx,
        offset.dy + over,
        offset.dx + constraints.crossAxisExtent,
        offset.dy + extent,
      ),
      Paint()..color = _color,
    );
    void draw(PaintingContext context, Offset offset, RenderBox child) =>
        context.paintChild(
          child,
          offset + Offset(0, childMainAxisPosition(child)),
        );
    final shown = _pinned == null ? 1.0 : _shown;
    final leaving = [
      for (final child in children)
        if (_faded(child)) child,
    ];
    if (shown >= 1) {
      _fade.layer = null;
      for (final child in leaving) {
        draw(context, offset, child);
      }
    } else if (shown > 0) {
      _fade.layer = context.pushOpacity(offset, (shown * 255).round(), (
        context,
        offset,
      ) {
        for (final child in leaving) {
          draw(context, offset, child);
        }
      }, oldLayer: _fade.layer);
    }
    for (final child in children) {
      if (!_faded(child)) draw(context, offset, child);
    }
  }

  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (final child in children) {
      if (_pinned != null && _shown == 0 && _faded(child)) continue;
      visitor(child);
    }
  }

  @override
  void dispose() {
    _fade.layer = null;
    super.dispose();
  }
}

/// 二级页面的简写：标题 + 可滚动内容 + 可选底部操作，内容限在 [maxWidth]。
///
/// 详情、设置子页都用它，保证边距和顶部一致。要放大数字和图时给出
/// [figure]、[picture]，或者直接用 [FtTopPage]。
class FtPage extends StatelessWidget {
  const FtPage({
    required this.children,
    this.title,
    this.actions = const [],
    this.figure,
    this.picture,
    this.options,
    this.id,
    this.bottom,
    this.maxWidth = FlowLayout.readable,
    this.scrollController,
    this.listKey,
    super.key,
  });
  final String? title;
  final List<Widget> actions;
  final List<Widget> children;
  final Widget? figure, picture, options;
  final Object? id;

  /// 固定在底部的操作区，通常是 [FtActionBar]。
  final Widget? bottom;
  final double maxWidth;
  final ScrollController? scrollController;
  final Key? listKey;

  @override
  Widget build(BuildContext context) => FtTopPage(
    title: title,
    actions: actions,
    figure: figure,
    picture: picture,
    options: options,
    id: id,
    bottom: bottom,
    maxWidth: maxWidth,
    controller: scrollController,
    listKey: listKey,
    children: children,
  );
}

/// 宽屏时把内容限制在可读宽度并居中。
class FtReadable extends StatelessWidget {
  const FtReadable({
    required this.child,
    this.maxWidth = FlowLayout.readable,
    super.key,
  });
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// 底部操作栏：主按钮 + 一行说明小字。手机上竖排，宽屏右对齐横排。
class FtActionBar extends StatelessWidget {
  const FtActionBar({required this.button, this.caption, super.key});
  final Widget button;
  final String? caption;

  /// 正文最后给它让出多少。
  static const double room = 88;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final x = FlowSpace.page(context);
    final wide = FlowLayout.isWide(context);
    final note = caption == null
        ? null
        : Text(
            caption!,
            textAlign: wide ? TextAlign.right : TextAlign.center,
            style: FlowText.captionSmall.copyWith(color: t.ink2, fontSize: 12),
          );
    return SafeArea(
      top: false,
      child: Container(
        padding: EdgeInsets.fromLTRB(x, FlowSpace.x3, x, FlowSpace.x5),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [t.ground.withValues(alpha: 0), t.ground, t.ground],
            stops: const [0, .3, 1],
          ),
        ),
        child: wide
            ? Row(
                children: [
                  if (note != null) Expanded(child: note) else const Spacer(),
                  const SizedBox(width: FlowSpace.x4),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 220,
                      maxWidth: 320,
                    ),
                    child: button,
                  ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  button,
                  if (note != null) ...[const SizedBox(height: 6), note],
                ],
              ),
      ),
    );
  }
}

/// 大数字区块的标准内边距包装。
class FtHeroBlock extends StatelessWidget {
  const FtHeroBlock({required this.children, this.padding, super.key});
  final List<Widget> children;
  final EdgeInsets? padding;
  @override
  Widget build(BuildContext context) {
    final x = FlowSpace.page(context);
    return Padding(
      padding: padding ?? EdgeInsets.fromLTRB(x, FlowSpace.x3, x, FlowSpace.x5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }
}
