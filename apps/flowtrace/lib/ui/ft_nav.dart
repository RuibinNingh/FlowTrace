import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'early_press.dart';
import 'flow_tokens.dart';
import 'ft_drop.dart';
import 'ft_glass.dart';
import 'ft_overlays.dart' show ftOpenSheets;
import 'spring.dart';

/// 底部导航的一项。
@immutable
final class FtNavItem {
  const FtNavItem(this.label, {this.key});
  final String label;
  final Key? key;
}

/// 手机底部导航：四项文字，正中是记一笔。
///
/// 平时是贴底的纸面条；开启液态玻璃后变成悬浮条，选中项下的水滴会滑到新的一项，
/// 也可以按住拖动。放进 `Scaffold.bottomNavigationBar`，悬浮时同时设
/// `extendBody: true`，内容才会从下面滚过。
class FtNavBar extends StatelessWidget {
  const FtNavBar({
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.onAdd,
    this.behind,
    super.key,
  }) : assert(items.length == 4);
  final List<FtNavItem> items;
  final int selected;
  final ValueChanged<int> onSelected;

  /// 为空时“记一笔”不可用。
  final VoidCallback? onAdd;

  /// 从导航下面滚过的内容。
  final FtGlassLink? behind;

  @override
  Widget build(BuildContext context) =>
      context.glass == FtGlassMode.off ? _PaperNav(this) : _FloatingNav(this);
}

/// 电脑上的主导航：一整条浮着的玻璃，页面从它下面滚过去。
///
/// 放在 [Stack] 的最上层，[behind] 是它下面那一整页。
class FtDock extends StatelessWidget {
  const FtDock({
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.action,
    this.logo,
    this.behind,
    super.key,
  });
  final List<FtNavItem> items;
  final int selected;
  final ValueChanged<int> onSelected;

  /// 最右边的实心按钮：记一笔。
  final Widget action;
  final Widget? logo;
  final FtGlassLink? behind;

  static const double height = 48;

  /// 离窗口顶部多远；和页面里那一行账本名对齐。
  static const double top = (FlowLayout.shell - height) / 2;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final glass = context.glass != FtGlassMode.off;
    final row = Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(FlowSpace.x3, 0, 6, 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (logo != null) ...[logo!, const SizedBox(width: 6)],
            FtOptions<int>(
              options: [
                for (final (i, item) in items.indexed)
                  FtOption(i, item.label, key: item.key),
              ],
              selected: selected,
              onSelected: onSelected,
              tour: true,
              height: 40,
              inset: 16,
              drop: 36,
              ground: t.surface,
              quiet: t.ink,
              style: FlowText.body,
            ),
            const SizedBox(width: FlowSpace.x2),
            action,
          ],
        ),
      ),
    );
    return SizedBox(
      height: height,
      child: glass
          ? FtGlass(
              style: FlowGlass.nav,
              radius: height / 2,
              sources: [?behind],
              child: row,
            )
          : DecoratedBox(
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(height / 2),
                boxShadow: t.shadow,
              ),
              child: row,
            ),
    );
  }
}

class _AddButton extends StatelessWidget {
  const _AddButton({required this.onAdd, required this.radius});
  final VoidCallback? onAdd;
  final double radius;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Tooltip(
      message: '记一笔（Ctrl+Alt+N）',
      child: Material(
        color: onAdd != null ? t.fill : t.surface2,
        borderRadius: BorderRadius.circular(radius),
        child: InkWell(
          key: const Key('new-entry'),
          borderRadius: BorderRadius.circular(radius),
          onTap: onAdd,
          child: SizedBox(
            width: 48,
            height: 48,
            child: Icon(
              Icons.add_rounded,
              semanticLabel: '记一笔',
              color: onAdd != null ? t.onAccent : t.ink3,
            ),
          ),
        ),
      ),
    );
  }
}

/// 纸面导航：文字 + 当前项下方强调色圆点。
class _PaperNav extends StatelessWidget {
  const _PaperNav(this.nav);
  final FtNavBar nav;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    Widget item(int index) {
      final active = index == nav.selected;
      final label = nav.items[index].label;
      return Expanded(
        child: Semantics(
          selected: active,
          button: true,
          label: label,
          excludeSemantics: true,
          child: InkWell(
            key: nav.items[index].key,
            onTap: () => nav.onSelected(index),
            child: SizedBox(
              height: 60,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Text(
                    label,
                    style: FlowText.caption.copyWith(
                      color: active ? t.ink : t.ink2,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                  if (active)
                    Positioned(
                      bottom: 10,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(begin: 0, end: 1),
                        duration: FlowMotion.of(context, FlowMotion.base),
                        curve: FlowMotion.ease,
                        builder: (context, v, child) =>
                            Transform.scale(scale: v, child: child),
                        child: Container(
                          width: 4,
                          height: 4,
                          decoration: BoxDecoration(
                            color: t.accent,
                            shape: BoxShape.circle,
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

    return DecoratedBox(
      decoration: BoxDecoration(
        color: t.ground,
        border: Border(top: BorderSide(color: t.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              item(0),
              item(1),
              Expanded(
                child: Center(
                  child: _AddButton(onAdd: nav.onAdd, radius: FlowRadius.fab),
                ),
              ),
              item(2),
              item(3),
            ],
          ),
        ),
      ),
    );
  }
}

class _FloatingNav extends StatefulWidget {
  const _FloatingNav(this.nav);
  final FtNavBar nav;
  @override
  State<_FloatingNav> createState() => _FloatingNavState();
}

class _FloatingNavState extends State<_FloatingNav>
    with SingleTickerProviderStateMixin, EarlyPressListener {
  static const _inset = 5.0;
  final _bar = FtGlassLink();
  final _frame = ValueNotifier(0);
  late final Ticker _ticker;
  Duration? _last;

  // Place, height above the bar and stretch. The last one is lightly damped,
  // so the drop wobbles once when it arrives.
  final _x = Spring(380, 30);
  final _lift = Spring(520, 38);
  final _pull = Spring(620, 22);
  double _slot = 0;
  int? _pointer;
  bool _early = false;

  /// Where the drop still goes by itself before it returns, see [_showOff].
  final _tour = <int>[];
  bool? _steady;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  bool get _still => MediaQuery.disableAnimationsOf(context);

  /// Middle of an item; the add button takes the third of five places.
  double _middle(int index) =>
      _inset + _slot * ((index < 2 ? index : index + 1) + .5);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final steady = context.glassSteady;
    if (_steady != null && steady != _steady) _showOff();
    _steady = steady;
  }

  /// 改了“按钮不变形”，水滴自己从所有按钮上滑一遍，差别一眼就看得到。
  void _showOff() {
    if (_slot == 0 || _still || context.glass != FtGlassMode.liquid) return;
    _tour
      ..clear()
      ..addAll(widget.nav.selected < 2 ? [3, 0] : [0, 3]);
    _x.to = _middle(_tour.first);
    _run();
  }

  @override
  void didUpdateWidget(_FloatingNav old) {
    super.didUpdateWidget(old);
    if (old.nav.selected != widget.nav.selected) _tour.clear();
    if (_pointer == null && !_early && _tour.isEmpty) _aim();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  void _measure(double width) {
    final slot = (width - _inset * 2) / 5;
    if (slot == _slot) return;
    _slot = slot;
    _x.settle(_middle(widget.nav.selected));
  }

  void _aim() {
    if (_slot == 0) return;
    _x.to = _middle(widget.nav.selected);
    if (_still) {
      _x.settle(_x.to);
      _lift.settle(0);
      _pull.settle(0);
      _frame.value++;
    } else {
      _run();
    }
  }

  void _run() {
    if (_ticker.isActive) return;
    _last = null;
    _ticker.start();
  }

  void _tick(Duration now) {
    var left = _last == null
        ? 1 / 120
        : math.min((now - _last!).inMicroseconds / 1e6, .05);
    _last = now;
    left *= Spring.pace;
    while (left > 0) {
      final dt = math.min(left, 1 / 240);
      left -= dt;
      _x.step(dt);
      _lift
        ..to = _pointer != null || _early || (_x.to - _x.at).abs() > _slot * .12
            ? 1
            : 0
        ..step(dt);
      _pull
        ..to = (_x.speed.abs() / 2400).clamp(0, .34)
        ..step(dt);
    }
    if (_tour.isNotEmpty && (_x.to - _x.at).abs() < 8) {
      _tour.removeAt(0);
      _x.to = _middle(_tour.firstOrNull ?? widget.nav.selected);
    }
    if (_pointer == null &&
        !_early &&
        (_x.to - _x.at).abs() < .1 &&
        _x.speed.abs() < 2 &&
        _lift.at.abs() < .004 &&
        _pull.at.abs() < .004) {
      _x.settle(_x.to);
      _lift.settle(0);
      _pull.settle(0);
      _ticker.stop();
    }
    _frame.value++;
  }

  double _clamped(double x) => x.clamp(_middle(0) - 6, _middle(3) + 6);

  bool _onAdd(double x) => (x - _inset - _slot * 2.5).abs() < 28;

  @override
  void onEarlyPress(EarlyPress press) {
    if (_pointer != null) return;
    final box = context.findRenderObject()! as RenderBox;
    final x = box.globalToLocal(press.at).dx - FlowGlass.navSide;
    switch (press.step) {
      case EarlyStep.down:
        if (_slot == 0 || _onAdd(x)) return;
        _early = true;
        _tour.clear();
        _x.to = _clamped(x);
        if (!_still) _run();
      case EarlyStep.move:
        if (_early) _x.to = _clamped(x);
      case EarlyStep.up:
        if (!_early) return;
        _early = false;
        // The tap itself is reported right after this.
        WidgetsBinding.instance
          ..addPostFrameCallback((_) {
            if (mounted && _pointer == null && !_early) _aim();
          })
          ..ensureVisualUpdate();
    }
  }

  void _down(PointerDownEvent event) {
    // The add button keeps its own tap.
    if (_pointer != null ||
        event.buttons > 1 ||
        _onAdd(event.localPosition.dx)) {
      return;
    }
    _pointer = event.pointer;
    _early = false;
    _tour.clear();
    _x.to = _clamped(event.localPosition.dx);
    if (!_still) _run();
  }

  void _move(PointerMoveEvent event) {
    if (event.pointer == _pointer) _x.to = _clamped(event.localPosition.dx);
  }

  void _up(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    final x = _clamped(event.localPosition.dx);
    var nearest = 0;
    for (var i = 1; i < 4; i++) {
      if ((_middle(i) - x).abs() < (_middle(nearest) - x).abs()) nearest = i;
    }
    if (nearest != widget.nav.selected) widget.nav.onSelected(nearest);
    // The parent may refuse the change, so aim at what is selected either way.
    if (mounted) _aim();
  }

  void _cancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _aim();
  }

  @override
  Widget build(BuildContext context) {
    final below = MediaQuery.paddingOf(context).bottom;
    final bottom = math.max(FlowGlass.navBottom, below + 6);
    return ValueListenableBuilder(
      valueListenable: ftOpenSheets,
      builder: (context, sheets, child) => AnimatedOpacity(
        // A sheet is glass too; the add button would shine through it.
        opacity: sheets > 0 ? 0 : 1,
        duration: FlowMotion.of(context, FlowMotion.base),
        child: child,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          FlowGlass.navSide,
          0,
          FlowGlass.navSide,
          bottom,
        ),
        child: SizedBox(
          height: FlowGlass.navHeight,
          child: LayoutBuilder(
            builder: (context, box) {
              _measure(box.maxWidth);
              return Listener(
                onPointerDown: _down,
                onPointerMove: _move,
                onPointerUp: _up,
                onPointerCancel: _cancel,
                child: ValueListenableBuilder(
                  valueListenable: _frame,
                  builder: (context, _, _) => _paint(context, box.maxWidth),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _paint(BuildContext context, double width) {
    final t = context.ft;
    final behind = widget.nav.behind;
    final up = _lift.at.clamp(0.0, 1.1), pull = _pull.at.clamp(-.12, .4);
    final liquid = context.glass == FtGlassMode.liquid && behind != null;
    // The drop then passes between the bar and the buttons.
    final steady = liquid && context.glassSteady;
    const height = FlowGlass.navHeight;
    final grow = liquid ? up : 0.0;
    final dropWidth = (_slot + 24 * grow) * (1 + (liquid ? pull : 0));
    final dropHeight =
        (height - _inset * 2 + 20 * grow) * (1 - (liquid ? pull * .42 : 0));
    final drop = Rect.fromCenter(
      center: Offset(_x.at, height / 2),
      width: dropWidth,
      height: dropHeight,
    );
    Widget item(int index) {
      final active = index == widget.nav.selected;
      final near = (1 - (_middle(index) - _x.at).abs() / (_slot * .8)).clamp(
        0.0,
        1.0,
      );
      return _GlassTab(
        key: widget.nav.items[index].key,
        label: widget.nav.items[index].label,
        selected: active,
        near: near,
        scale: steady ? 1 : 1 + near * .16 * grow.clamp(0, 1),
        onSelected: () {
          if (!active) widget.nav.onSelected(index);
        },
      );
    }

    final buttons = Positioned.fill(
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.all(_inset),
          child: Row(
            children: [
              Expanded(child: item(0)),
              Expanded(child: item(1)),
              Expanded(
                child: Center(
                  child: _AddButton(onAdd: widget.nav.onAdd, radius: 24),
                ),
              ),
              Expanded(child: item(2)),
              Expanded(child: item(3)),
            ],
          ),
        ),
      ),
    );
    final bar = Stack(
      children: [
        // At rest the drop is a pale patch that lies in the bar.
        Positioned.fromRect(
          rect: drop,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: FlowGlass.patch(t, grow.clamp(0, 1)),
              borderRadius: BorderRadius.circular(dropHeight / 2),
            ),
            child: CustomPaint(
              painter: FtDropFace(
                tokens: t,
                top: false,
                glass: true,
                lift: grow.clamp(0, 1),
                brightness: Theme.of(context).brightness,
              ),
            ),
          ),
        ),
        if (!steady) buttons,
      ],
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: FtGlassSource(
            link: _bar,
            child: FtGlass(
              style: FlowGlass.nav,
              radius: height / 2,
              sources: [?behind],
              child: bar,
            ),
          ),
        ),
        if (liquid && up > .02)
          Positioned.fromRect(
            rect: drop,
            child: IgnorePointer(
              child: FtGlass(
                style: FlowGlass.lens,
                radius: dropHeight / 2,
                lift: up.clamp(0, 1),
                sources: [behind, _bar],
              ),
            ),
          ),
        if (steady) buttons,
      ],
    );
  }
}

class _GlassTab extends StatefulWidget {
  const _GlassTab({
    required this.label,
    required this.selected,
    required this.near,
    required this.scale,
    required this.onSelected,
    super.key,
  });
  final String label;
  final bool selected;
  final double near, scale;
  final VoidCallback onSelected;
  @override
  State<_GlassTab> createState() => _GlassTabState();
}

class _GlassTabState extends State<_GlassTab> {
  bool _focused = false;
  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (value) => setState(() => _focused = value),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) => widget.onSelected(),
        ),
      },
      child: Semantics(
        selected: widget.selected,
        button: true,
        label: widget.label,
        excludeSemantics: true,
        onTap: widget.onSelected,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(FlowGlass.navHeight / 2),
            border: _focused ? Border.all(color: t.accent, width: 2) : null,
          ),
          child: Center(
            child: Transform.scale(
              scale: widget.scale,
              child: Text(
                widget.label,
                maxLines: 1,
                style: FlowText.caption.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: Color.lerp(t.ink, FlowGlass.selected(t), widget.near),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 切换底部导航时，新页面顺着方向轻移进来。只在开启液态玻璃时有动画。
class FtNavShift extends StatefulWidget {
  const FtNavShift({required this.index, required this.child, super.key});
  final int index;
  final Widget child;
  @override
  State<FtNavShift> createState() => _FtNavShiftState();
}

class _FtNavShiftState extends State<FtNavShift>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(vsync: this, value: 1);
  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: FlowMotion.ease,
  );
  double _from = 0;

  @override
  void didUpdateWidget(FtNavShift old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    _from = widget.index > old.index ? 36 : -36;
    if (context.glass == FtGlassMode.off ||
        MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller
        ..duration = const Duration(milliseconds: 340)
        ..forward(from: 0);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _curve,
    child: widget.child,
    builder: (context, child) => Transform.translate(
      offset: Offset(_from * (1 - _curve.value), 0),
      child: Opacity(opacity: _curve.value.clamp(0, 1), child: child),
    ),
  );
}
