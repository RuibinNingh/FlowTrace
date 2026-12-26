import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_glass.dart';

/// 从顶部的一个名字下面展开的一块：看哪些账本。点外面收起。
///
/// 手机上左右各离屏幕一点，宽屏上和 [at] 的右边对齐。开启液态玻璃时是玻璃。
/// 里面的内容要自己监听数据，展开期间才会跟着变。
Future<T?> showFtPanel<T>(
  BuildContext context, {
  required Rect at,
  required String label,
  required WidgetBuilder builder,
  double maxWidth = 392,
}) {
  final navigator = Navigator.of(context);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  return navigator.push(
    _PanelRoute<T>(
      anchor: at.shift(-overlay.localToGlobal(Offset.zero)),
      label: label,
      maxWidth: maxWidth,
      builder: builder,
      behind: FtGlassSource.maybeOf(context),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierLabel: MaterialLocalizations.of(context).menuDismissLabel,
    ),
  );
}

class _PanelRoute<T> extends PopupRoute<T> {
  _PanelRoute({
    required this.anchor,
    required this.label,
    required this.maxWidth,
    required this.builder,
    required this.behind,
    required this.themes,
    required this.barrierLabel,
  });
  final Rect anchor;
  final String label;
  final double maxWidth;
  final WidgetBuilder builder;
  final FtGlassLink? behind;
  final CapturedThemes themes;
  @override
  final String barrierLabel;
  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  Duration get transitionDuration => FlowMotion.base;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final still = MediaQuery.disableAnimationsOf(context);
    final eased = CurvedAnimation(parent: animation, curve: FlowMotion.ease);
    return themes.wrap(
      CustomSingleChildLayout(
        delegate: _PanelLayout(anchor, MediaQuery.paddingOf(context), maxWidth),
        child: FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween(
              begin: Offset(0, still ? 0 : -.03),
              end: Offset.zero,
            ).animate(eased),
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: label,
              child: Builder(builder: _surface),
            ),
          ),
        ),
      ),
    );
  }

  Widget _surface(BuildContext context) {
    final t = context.ft;
    final glass = context.glass != FtGlassMode.off;
    final radius = glass ? FlowGlass.sheetRadius : FlowRadius.dialog;
    final body = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Material(
        type: MaterialType.transparency,
        child: FocusScope(
          autofocus: true,
          child: SingleChildScrollView(child: Builder(builder: builder)),
        ),
      ),
    );
    return glass
        ? FtGlass(
            style: FlowGlass.sheet,
            radius: radius,
            sources: [?behind],
            child: body,
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(radius),
              boxShadow: t.shadow,
            ),
            child: body,
          );
  }
}

class _PanelLayout extends SingleChildLayoutDelegate {
  const _PanelLayout(this.anchor, this.padding, this.maxWidth);
  final Rect anchor;
  final EdgeInsets padding;
  final double maxWidth;
  static const _gap = 8.0;

  double _top(Size size) => anchor.bottom.clamp(
    padding.top + _gap,
    math.max(padding.top + _gap, size.height * .6),
  );

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final width = math.min(maxWidth, constraints.maxWidth - _gap * 2);
    return BoxConstraints(
      minWidth: width,
      maxWidth: width,
      maxHeight:
          constraints.maxHeight -
          _top(constraints.biggest) -
          padding.bottom -
          _gap,
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final right = anchor.center.dx > size.width / 2;
    final x = right ? anchor.right - child.width : anchor.left - _gap;
    return Offset(
      x.clamp(_gap, math.max(_gap, size.width - child.width - _gap)),
      _top(size),
    );
  }

  @override
  bool shouldRelayout(_PanelLayout old) =>
      anchor != old.anchor ||
      padding != old.padding ||
      maxWidth != old.maxWidth;
}
