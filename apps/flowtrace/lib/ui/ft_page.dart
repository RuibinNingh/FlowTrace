import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_glass.dart';

/// 顶栏：返回按钮（可选）+ 标题 + 右侧操作。底色与页面一致、无阴影。
///
/// 用在 [FtPage] 里，或者直接作为 `Scaffold.appBar`。
class FtTopBar extends StatelessWidget implements PreferredSizeWidget {
  const FtTopBar({
    this.title,
    this.titleWidget,
    this.actions = const [],
    this.back,
    this.leading,
    super.key,
  });
  final String? title;
  final Widget? titleWidget;
  final List<Widget> actions;

  /// 是否显示返回按钮；默认：能返回时显示。
  final bool? back;
  final Widget? leading;

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final canPop = back ?? (ModalRoute.of(context)?.canPop ?? false);
    final x = FlowSpace.page(context);
    final floating = context.dependOnInheritedWidgetOfExactType<_FloatingBar>();
    if (floating != null) return _floating(context, floating.behind, x);
    return SafeArea(
      bottom: false,
      child: Container(
        height: wide ? 68 : 56,
        padding: EdgeInsets.fromLTRB(
          canPop || leading != null ? 4 : x,
          wide ? 8 : 0,
          wide ? x - 8 : 8,
          0,
        ),
        color: t.ground,
        child: Row(
          children: [
            if (leading != null) leading! else if (canPop) const BackButton(),
            if (canPop || leading != null) const SizedBox(width: 4),
            Expanded(
              child:
                  titleWidget ??
                  Text(
                    title ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: (wide ? FlowText.titleWide : FlowText.title)
                        .copyWith(color: t.ink),
                  ),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

extension on FtTopBar {
  /// 两小块玻璃：左边是标题，右边是操作。
  Widget _floating(BuildContext context, FtGlassLink behind, double x) {
    final title = titleWidget;
    Widget piece(List<Widget> children, {double inset = 4}) => FtGlass(
      style: FlowGlass.bar,
      radius: FlowGlass.barHeight / 2,
      sources: [behind],
      child: Material(
        type: MaterialType.transparency,
        child: Container(
          height: FlowGlass.barHeight,
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Row(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(x - 14, FlowGlass.barTop, x - 14, 0),
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: ButtonStyle(
            minimumSize: const WidgetStatePropertyAll(Size.square(36)),
            maximumSize: const WidgetStatePropertyAll(Size.square(36)),
            padding: const WidgetStatePropertyAll(EdgeInsets.zero),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? context.ft.ink3
                  : context.ft.ink,
            ),
          ),
        ),
        child: Row(
          children: [
            Flexible(
              child: piece(inset: leading == null ? 14 : 4, [
                ?leading,
                Flexible(
                  child:
                      title ??
                      Text(
                        this.title ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: FlowText.titleWide.copyWith(
                          color: context.ft.ink,
                        ),
                      ),
                ),
              ]),
            ),
            const SizedBox(width: FlowSpace.x3),
            const Spacer(),
            if (actions.isNotEmpty) piece(actions),
          ],
        ),
      ),
    );
  }
}

class _FloatingBar extends InheritedWidget {
  const _FloatingBar({required this.behind, required super.child});
  final FtGlassLink behind;
  @override
  bool updateShouldNotify(_FloatingBar old) => behind != old.behind;
}

/// 顶栏 + 内容。平时上下排列；宽屏开启液态玻璃后，[bar] 变成两小块悬浮玻璃，
/// 内容从下面滚过。
///
/// 内容里的列表要把 `MediaQuery.paddingOf(context).top` 加进自己的上边距，
/// 平时它是 0。[barRight] 让工具条停在右栏左边。
class FtBarLayout extends StatefulWidget {
  const FtBarLayout({
    required this.bar,
    required this.child,
    this.barRight = 0,
    super.key,
  });
  final FtTopBar bar;
  final Widget child;
  final double barRight;
  static const double space = FlowGlass.barTop + FlowGlass.barHeight + 12;

  /// 现在是否悬浮。
  static bool floats(BuildContext context) =>
      context.glass != FtGlassMode.off && FlowLayout.isWide(context);
  @override
  State<FtBarLayout> createState() => _FtBarLayoutState();
}

class _FtBarLayoutState extends State<FtBarLayout> {
  final _link = FtGlassLink();
  @override
  Widget build(BuildContext context) {
    if (!FtBarLayout.floats(context)) {
      return Column(
        children: [
          widget.bar,
          Expanded(child: widget.child),
        ],
      );
    }
    final media = MediaQuery.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: FtGlassSource(
            link: _link,
            child: MediaQuery(
              data: media.copyWith(
                padding: media.padding.copyWith(top: FtBarLayout.space),
              ),
              child: widget.child,
            ),
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          right: widget.barRight,
          child: _FloatingBar(behind: _link, child: widget.bar),
        ),
      ],
    );
  }
}

/// 标准页面：顶栏 + 可滚动内容（宽屏时居中、最大 [maxWidth]）+ 可选底部操作栏。
///
/// 二级页面（详情、设置子页、导入）都用它，保证边距、底色、顶栏一致。
class FtPage extends StatelessWidget {
  const FtPage({
    required this.children,
    this.title,
    this.actions = const [],
    this.bottom,
    this.maxWidth = FlowLayout.readable,
    this.topBar,
    this.scrollController,
    this.listKey,
    super.key,
  });
  final String? title;
  final List<Widget> actions;
  final List<Widget> children;

  /// 固定在底部的操作区，通常是 [FtActionBar]。
  final Widget? bottom;
  final double maxWidth;
  final PreferredSizeWidget? topBar;
  final ScrollController? scrollController;
  final Key? listKey;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: topBar ?? FtTopBar(title: title, actions: actions),
    body: Column(
      children: [
        Expanded(
          child: ListView(
            key: listKey,
            controller: scrollController,
            padding: const EdgeInsets.only(bottom: FlowSpace.x8),
            children: [
              for (final child in children)
                FtReadable(maxWidth: maxWidth, child: child),
            ],
          ),
        ),
        if (bottom != null) FtReadable(maxWidth: maxWidth, child: bottom!),
      ],
    ),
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
