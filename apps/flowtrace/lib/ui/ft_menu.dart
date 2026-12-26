import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_glass.dart';

/// 弹出菜单按钮。用法和 `PopupMenuButton` 相同；开启液态玻璃后菜单是一小块玻璃。
class FtMenuButton<T> extends StatelessWidget {
  const FtMenuButton({
    required this.itemBuilder,
    required this.onSelected,
    this.tooltip,
    this.icon,
    this.enabled = true,
    super.key,
  });
  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T> onSelected;
  final String? tooltip;
  final Widget? icon;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    if (context.glass == FtGlassMode.off) {
      return PopupMenuButton<T>(
        tooltip: tooltip,
        icon: icon,
        // Without this the dots stay dark on the blue top.
        iconColor: IconButtonTheme.of(
          context,
        ).style?.foregroundColor?.resolve(const {}),
        enabled: enabled,
        onSelected: onSelected,
        itemBuilder: itemBuilder,
      );
    }
    return IconButton(
      tooltip: tooltip ?? MaterialLocalizations.of(context).showMenuTooltip,
      icon: icon ?? Icon(Icons.adaptive.more_rounded),
      onPressed: !enabled
          ? null
          : () async {
              final box = context.findRenderObject()! as RenderBox;
              final value = await showFtMenu<T>(
                context,
                at: box.localToGlobal(Offset.zero) & box.size,
                items: itemBuilder(context),
              );
              if (value != null && context.mounted) onSelected(value);
            },
    );
  }
}

/// 在 [at]（整个窗口里的位置）旁边弹出菜单，返回选中的值。
Future<T?> showFtMenu<T>(
  BuildContext context, {
  required Rect at,
  required List<PopupMenuEntry<T>> items,
}) {
  final navigator = Navigator.of(context);
  final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final anchor = at.shift(-overlay.localToGlobal(Offset.zero));
  if (context.glass == FtGlassMode.off) {
    return showMenu<T>(
      context: context,
      position: RelativeRect.fromRect(anchor, Offset.zero & overlay.size),
      items: items,
    );
  }
  return navigator.push(
    _GlassMenuRoute<T>(
      anchor: anchor,
      items: items,
      behind: FtGlassSource.maybeOf(context),
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      barrierLabel: MaterialLocalizations.of(context).menuDismissLabel,
    ),
  );
}

class _GlassMenuRoute<T> extends PopupRoute<T> {
  _GlassMenuRoute({
    required this.anchor,
    required this.items,
    required this.behind,
    required this.themes,
    required this.barrierLabel,
  });
  final Rect anchor;
  final List<PopupMenuEntry<T>> items;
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
    final right = anchor.center.dx > MediaQuery.sizeOf(context).width / 2;
    final still = MediaQuery.disableAnimationsOf(context);
    final curve = CurvedAnimation(parent: animation, curve: FlowMotion.ease);
    return themes.wrap(
      CustomSingleChildLayout(
        delegate: _MenuLayout(anchor, MediaQuery.paddingOf(context)),
        child: FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween<double>(begin: still ? 1 : .9, end: 1).animate(curve),
            alignment: right ? Alignment.topRight : Alignment.topLeft,
            child: Semantics(
              role: SemanticsRole.menu,
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              label: MaterialLocalizations.of(context).popupMenuLabel,
              child: FtGlass(
                style: FlowGlass.menu,
                radius: FlowRadius.dialog,
                sources: [?behind],
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(FlowRadius.dialog),
                  child: Material(
                    type: MaterialType.transparency,
                    child: FocusScope(
                      autofocus: true,
                      child: IntrinsicWidth(
                        stepWidth: 56,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 168),
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(
                              vertical: FlowSpace.x2,
                            ),
                            child: ListBody(children: items),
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
      ),
    );
  }
}

class _MenuLayout extends SingleChildLayoutDelegate {
  const _MenuLayout(this.anchor, this.padding);
  final Rect anchor;
  final EdgeInsets padding;
  static const _gap = 8.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.loose(
        Size(
          (constraints.maxWidth - _gap * 2).clamp(0, 320),
          constraints.maxHeight - padding.vertical - _gap * 2,
        ),
      );

  @override
  Offset getPositionForChild(Size size, Size child) {
    final right = anchor.center.dx > size.width / 2;
    final x = right ? anchor.right - child.width : anchor.left;
    return Offset(
      x.clamp(_gap, (size.width - child.width - _gap).clamp(_gap, size.width)),
      anchor.top.clamp(
        padding.top + _gap,
        (size.height - padding.bottom - child.height - _gap).clamp(
          padding.top + _gap,
          size.height,
        ),
      ),
    );
  }

  @override
  bool shouldRelayout(_MenuLayout old) =>
      anchor != old.anchor || padding != old.padding;
}
