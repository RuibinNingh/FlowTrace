import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'early_press.dart';
import 'flow_tokens.dart';
import 'ft_glass.dart';
import 'ft_top.dart';
import 'spring.dart';
import 'text_width.dart';

/// 一组选项下面的水滴：标出你选的是哪一个，换一个时滑过去。
///
/// 每个选项用 [FtDropSpot] 包住并给出自己的 `value`；水滴停在 [selected]
/// 那一个下面，为 null 或找不到时不显示。
///
/// 给出 [onSelected] 后可以按住：水滴滑到手指下面并跟着走，松开才选中那一项。
/// 单击、键盘和读屏仍由选项自己处理，所以选项要保留自己的 `onTap`。
class FtDrop extends StatefulWidget {
  const FtDrop({
    required this.selected,
    required this.child,
    this.onSelected,
    this.height,
    this.outset = 0,
    this.radius,
    this.ground,
    this.picture = false,
    this.tour = false,
    super.key,
  });
  final Object? selected;
  final Widget child;
  final ValueChanged<Object>? onSelected;

  /// 水滴的高度；为 null 时和选项一样高。
  final double? height;

  /// 比选项大出一圈；选项本身是实心的块时，这样才看得见水滴。
  final double outset;

  /// 圆角；默认两头是半圆。
  final double? radius;

  /// 选项背后的底色；默认是页面底色，在 [FtTopArea] 里是那块蓝。
  final Color? ground;

  /// 选的是图上的一处（带子的一段、一只杯子），不是按钮：开着“按钮不变形”时
  /// 玻璃仍然折射它。
  final bool picture;

  /// 改“按钮不变形”时自己从头滑到尾，让人看见差别；只给主导航用。
  final bool tour;

  /// 按住时水滴下面是哪一项，没有按住时为 null。
  static ValueNotifier<Object?>? underOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_DropScope>()?.state._under;

  /// The last thing that happened to any of these options was a key. A browser
  /// also gives focus to what is clicked, which is not worth a mark.
  static bool _keys = false;

  /// 选项自己的底色：只在用键盘移到上面时出现。悬停和按下由水滴表示，
  /// 再叠一层会在玻璃里多出一块。
  static WidgetStateProperty<Color?> overlay(BuildContext context) {
    final t = context.ft;
    final color = FtTopArea.covers(context)
        ? t.onTop.withValues(alpha: .24)
        : t.accent.withValues(alpha: .16);
    return WidgetStateProperty.resolveWith(
      (states) =>
          states.contains(WidgetState.focused) &&
              !states.contains(WidgetState.pressed) &&
              (_keys || HardwareKeyboard.instance.logicalKeysPressed.isNotEmpty)
          ? color
          : color.withValues(alpha: 0),
    );
  }

  @override
  State<FtDrop> createState() => _FtDropState();
}

class _FtDropState extends State<FtDrop>
    with SingleTickerProviderStateMixin, EarlyPressListener {
  /// 按住多久后手势归水滴，不再让给滚动。玻璃在这之前就已经过来了。
  static const _wait = Duration(milliseconds: 140);

  /// 触屏上先等一下再动，不然每次滚动都会闪一下；鼠标不用等。
  static const _touchWait = Duration(milliseconds: 50);

  final _spots = <Object, BuildContext>{};
  final _under = ValueNotifier<Object?>(null);
  final _frame = ValueNotifier(0);
  final _picture = FtGlassLink();
  final _x = Spring(380, 30), _y = Spring(380, 30);
  final _w = Spring(420, 34), _h = Spring(420, 34);
  final _lift = Spring(520, 38), _pull = Spring(620, 22);
  late final Ticker _ticker;
  Duration? _last;
  bool _shown = false;
  Object? _aimed, _pressed, _revealed;

  /// Where the drop still goes by itself before it returns.
  final _tour = <Object>[];
  bool? _steady;

  // The pointer that is down, before a recognizer has claimed it.
  int? _pointer;
  Offset _downAt = Offset.zero;
  bool _claimed = false;
  Timer? _soon;

  /// Where the finger is on the screen while it holds the drop.
  Offset? _finger;

  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_tick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final steady = context.glassSteady;
    if (widget.tour && _steady != null && steady != _steady) _showOff();
    _steady = steady;
  }

  void _showOff() {
    if (!_shown || _still || context.glass != FtGlassMode.liquid) return;
    final values = _spots.keys.toList();
    if (values.length < 2) return;
    _tour
      ..clear()
      ..addAll(
        widget.selected == values.last
            ? [values.first, values.last]
            : [values.last, values.first],
      );
    _visit();
  }

  /// On to the next stop, or home when there is none left.
  void _visit() {
    final next = _rectOf(_tour.firstOrNull ?? widget.selected);
    if (next == null) return _tour.clear();
    _aimed = _tour.firstOrNull ?? widget.selected;
    _aim(next.center, next.size, jump: false);
  }

  @override
  void didUpdateWidget(FtDrop old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) _tour.clear();
    if (widget.onSelected == null && _finger != null) {
      _finger = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => _letGo());
    }
  }

  @override
  void dispose() {
    _soon?.cancel();
    _ticker.dispose();
    _frame.dispose();
    _under.dispose();
    super.dispose();
  }

  Rect? _rectOf(Object? value) {
    final box = context.findRenderObject();
    final spot = _spots[value]?.findRenderObject();
    if (box is! RenderBox ||
        spot is! RenderBox ||
        !spot.attached ||
        !spot.hasSize) {
      return null;
    }
    final rect = (spot.localToGlobal(Offset.zero, ancestor: box) & spot.size)
        .inflate(widget.outset);
    final height = widget.height;
    return height == null
        ? rect
        : Rect.fromCenter(
            center: rect.center,
            width: rect.width,
            height: height,
          );
  }

  Map<Object, Rect> _rects() => {
    for (final value in _spots.keys) value: ?_rectOf(value),
  };

  void _measure() {
    if (!mounted || _finger != null || _tour.isNotEmpty) return;
    final next = _rectOf(widget.selected);
    if (next == null) {
      if (!_shown) return;
      _shown = false;
      _ticker.stop();
      _frame.value++;
      return;
    }
    if (_revealed != widget.selected) {
      if (_revealed != null) _reveal(next);
      _revealed = widget.selected;
    }
    final same = _aimed == widget.selected && !_ticker.isActive;
    if (_shown &&
        same &&
        next.center == Offset(_x.to, _y.to) &&
        next.size == Size(_w.to, _h.to)) {
      return;
    }
    // A new choice is travelled to; a new layout is simply followed.
    final jump = !_shown || same || _still;
    _aimed = widget.selected;
    _shown = true;
    _aim(next.center, next.size, jump: jump);
  }

  /// Brings a new choice into view in a row that scrolls, with a bit of the
  /// option next to it.
  void _reveal(Rect rect) {
    final row = Scrollable.maybeOf(context, axis: Axis.horizontal);
    final view = row?.context.findRenderObject();
    final box = context.findRenderObject();
    if (row == null ||
        view is! RenderBox ||
        !view.hasSize ||
        box is! RenderBox) {
      return;
    }
    const peek = 44.0;
    final left = view.globalToLocal(box.localToGlobal(rect.topLeft)).dx;
    final over = left < peek
        ? left - peek
        : math.max(left + rect.width + peek - view.size.width, 0.0);
    final position = row.position;
    final to = (position.pixels + over).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((to - position.pixels).abs() < 1) return;
    if (_still) {
      position.jumpTo(to);
    } else {
      position.animateTo(
        to,
        duration: FlowMotion.sheet,
        curve: FlowMotion.ease,
      );
    }
  }

  void _aim(Offset center, Size size, {required bool jump}) {
    _x.to = center.dx;
    _y.to = center.dy;
    _w.to = size.width;
    _h.to = size.height;
    if (jump) {
      _rest();
      _ticker.stop();
      _frame.value++;
    } else if (!_ticker.isActive) {
      _last = null;
      _ticker.start();
    }
  }

  void _rest() {
    for (final spring in [_x, _y, _w, _h]) {
      spring.settle(spring.to);
    }
    _lift.settle(0);
    _pull.settle(0);
  }

  void _tick(Duration now) {
    var left = _last == null
        ? 1 / 120
        : math.min((now - _last!).inMicroseconds / 1e6, .05);
    _last = now;
    _scrollAtEdge(left);
    left *= Spring.pace;
    final held = _finger != null;
    while (left > 0) {
      final dt = math.min(left, 1 / 240);
      left -= dt;
      for (final spring in [_x, _y, _w, _h]) {
        spring.step(dt);
      }
      final gap = Offset(_x.to - _x.at, _y.to - _y.at).distance;
      _lift
        ..to = held || gap > _w.at * .14 ? 1 : 0
        ..step(dt);
      _pull
        ..to = (_x.speed.abs() / 2400).clamp(0, .32)
        ..step(dt);
    }
    if (_tour.isNotEmpty && (_x.to - _x.at).abs() < 8) {
      _tour.removeAt(0);
      _visit();
    }
    if (!held &&
        _x.still() &&
        _y.still() &&
        _w.still() &&
        _h.still() &&
        _lift.at.abs() < .004 &&
        _pull.at.abs() < .004) {
      _rest();
      _ticker.stop();
    }
    _frame.value++;
  }

  // ---------- 按住 ----------

  Offset _local(Offset global) =>
      (context.findRenderObject()! as RenderBox).globalToLocal(global);

  /// The option at [point] and whether there is more than one row of them.
  ({Object value, Rect rect, bool grid})? _nearest(Offset point) {
    final rects = _rects();
    if (rects.isEmpty) return null;
    final first = rects.values.first.center.dy;
    final grid = rects.values.any((r) => (r.center.dy - first).abs() > 1);
    double away(Rect r) {
      final dx = math.max(math.max(r.left - point.dx, point.dx - r.right), 0.0);
      final dy = math.max(math.max(r.top - point.dy, point.dy - r.bottom), 0.0);
      return grid ? dx * dx + dy * dy : dx;
    }

    final best = rects.entries.reduce(
      (a, b) => away(b.value) < away(a.value) ? b : a,
    );
    return (value: best.key, rect: best.value, grid: grid);
  }

  bool _onSpot(Offset global) {
    for (final spot in _spots.values) {
      final box = spot.findRenderObject();
      if (box is RenderBox &&
          box.attached &&
          box.hasSize &&
          (Offset.zero & box.size).contains(box.globalToLocal(global))) {
        return true;
      }
    }
    return false;
  }

  /// The glass comes with the press itself. Whether it becomes a tap, a slide
  /// or a scroll is settled later.
  @override
  void onEarlyPress(EarlyPress press) {
    if (press.step == EarlyStep.down) FtDrop._keys = false;
    if (widget.onSelected == null || _claimed || _pointer != null) return;
    switch (press.step) {
      case EarlyStep.down:
        if (_onSpot(press.at)) _begin(press.at, mouse: press.mouse);
      case EarlyStep.move:
        if (press.mouse) {
          _follow(press.at);
        } else {
          _stray(press.at);
        }
      case EarlyStep.up:
        _soon?.cancel();
        _cancel();
    }
  }

  void _begin(Offset at, {required bool mouse}) {
    _downAt = at;
    _soon?.cancel();
    if (mouse) {
      _press(at);
    } else {
      _soon = Timer(_touchWait, () => _press(_downAt));
    }
  }

  /// Something else, such as a scroll, has this movement.
  void _stray(Offset at) {
    if ((at - _downAt).distance <= kTouchSlop) return;
    _soon?.cancel();
    _cancel();
  }

  void _down(PointerDownEvent event) {
    FtDrop._keys = false;
    if (widget.onSelected == null ||
        _pointer != null ||
        event.buttons != kPrimaryButton ||
        !_onSpot(event.position)) {
      return;
    }
    _pointer = event.pointer;
    // The browser may have told already.
    if (_finger != null) {
      _downAt = event.position;
    } else {
      _begin(event.position, mouse: event.kind == PointerDeviceKind.mouse);
    }
  }

  void _moved(PointerMoveEvent event) {
    if (event.pointer == _pointer && !_claimed) _stray(event.position);
  }

  void _up(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _soon?.cancel();
    // Not claimed: the option handles its own tap right after this.
    if (!_claimed) _cancel();
  }

  void _lost(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _soon?.cancel();
    _cancel();
  }

  void _press(Offset global) {
    if (!mounted || widget.onSelected == null) return;
    _tour.clear();
    _finger = global;
    _pressed = _nearest(_local(global))?.value;
    _follow(global);
  }

  void _hold(Offset global) {
    _claimed = true;
    _soon?.cancel();
    if (_finger == null) _press(_downAt);
    _follow(global);
  }

  void _follow(Offset global) {
    if (_finger == null) return;
    _finger = global;
    final point = _local(global), near = _nearest(point);
    if (near == null) return;
    _under.value = near.value;
    var center = near.rect.center;
    if (!_still) {
      final centers = [for (final r in _rects().values) r.center];
      double within(double v, Iterable<double> all) =>
          v.clamp(all.reduce(math.min) - 6, all.reduce(math.max) + 6);
      center = Offset(
        within(point.dx, centers.map((c) => c.dx)),
        near.grid ? within(point.dy, centers.map((c) => c.dy)) : center.dy,
      );
    }
    final jump = !_shown || _still;
    _shown = true;
    _aim(center, near.rect.size, jump: jump);
    // Nothing was selected before, so the drop rises where the finger is.
    if (jump && !_still) _aim(center, near.rect.size, jump: false);
  }

  void _drop() {
    final finger = _finger;
    if (finger == null) return;
    final point = _local(finger), near = _nearest(point);
    _finger = null;
    // Between the rows of a grid there can be cells that are not options.
    final hit =
        near != null && (!near.grid || near.rect.inflate(4).contains(point));
    // Pressed and released on one option is the same as tapping it.
    if (hit && (near.value != widget.selected || near.value == _pressed)) {
      widget.onSelected?.call(near.value);
    }
    if (mounted) _letGo();
  }

  /// Back to what is selected; the parent may have refused the change.
  void _letGo() {
    if (!mounted) return;
    _finger = null;
    _pressed = null;
    _claimed = false;
    _under.value = null;
    _aimed = null;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => _measure())
      ..ensureVisualUpdate();
  }

  void _cancel() {
    if (_finger != null) _letGo();
  }

  /// Holding the drop at the edge of a row that scrolls brings up the rest.
  void _scrollAtEdge(double dt) {
    final finger = _finger;
    if (finger == null) return;
    final row = Scrollable.maybeOf(context, axis: Axis.horizontal);
    final box = row?.context.findRenderObject();
    if (row == null || box is! RenderBox || !box.hasSize) return;
    const edge = 40.0;
    final x = box.globalToLocal(finger).dx;
    final over = x < edge ? x - edge : math.max(x - box.size.width + edge, 0.0);
    if (over == 0) return;
    final position = row.position;
    final to = (position.pixels + over.clamp(-edge, edge) * 12 * dt).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if (to == position.pixels) return;
    position.jumpTo(to);
    _follow(finger);
  }

  Map<Type, GestureRecognizerFactory> _gestures(BuildContext context) {
    if (widget.onSelected == null) return const {};
    // A finger that moves along a scrolling row scrolls it.
    final scrolls = Scrollable.maybeOf(context, axis: Axis.horizontal) != null;
    return {
      _HoldRecognizer: GestureRecognizerFactoryWithHandlers<_HoldRecognizer>(
        () => _HoldRecognizer(_onSpot, _wait),
        (hold) => hold
          ..onLongPressStart = ((e) => _hold(e.globalPosition))
          ..onLongPressMoveUpdate = ((e) => _follow(e.globalPosition))
          ..onLongPressEnd = ((e) => _drop()),
      ),
      _SlideRecognizer: GestureRecognizerFactoryWithHandlers<_SlideRecognizer>(
        () => _SlideRecognizer(_onSpot),
        (slide) => slide
          ..supportedDevices = {
            PointerDeviceKind.mouse,
            if (!scrolls) ...{
              PointerDeviceKind.touch,
              PointerDeviceKind.stylus,
            },
          }
          ..onStart = ((e) => _hold(e.globalPosition))
          ..onUpdate = ((e) => _follow(e.globalPosition))
          ..onEnd = ((e) => _drop()),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    final t = context.ft;
    final top = FtTopArea.covers(context);
    final mode = context.glass;
    final ground = widget.ground ?? (top ? t.top : t.ground);
    // A scrolling row cuts off what stands out above and below it.
    final grow = Scrollable.maybeOf(context, axis: Axis.horizontal) == null
        ? 16
        : 10;
    final glass = mode != FtGlassMode.off;
    final liquid = mode == FtGlassMode.liquid;
    final under = context.glassSteady && !widget.picture;
    final brightness = Theme.of(context).brightness;

    /// Fills the row, so that a moving drop never lays out the page again.
    Widget moving(Widget? Function(Rect rect, double up) build) =>
        Positioned.fill(
          child: IgnorePointer(
            child: ValueListenableBuilder(
              valueListenable: _frame,
              builder: (context, _, _) {
                final up = glass ? _lift.at.clamp(0.0, 1.1) : 0.0;
                final pull = glass ? _pull.at.clamp(-.12, .38) : 0.0;
                final rect = Rect.fromCenter(
                  center: Offset(_x.at, _y.at),
                  width: math.max((_w.at + 22 * up) * (1 + pull), 0),
                  height: math.max((_h.at + grow * up) * (1 - pull * .4), 0),
                );
                final drop = _shown ? build(rect, up.clamp(0, 1)) : null;
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    if (drop != null)
                      Positioned.fromRect(rect: rect, child: drop),
                  ],
                );
              },
            ),
          ),
        );
    FtDropFace face(double lift, {bool fill = true}) => FtDropFace(
      tokens: t,
      top: top,
      glass: glass,
      lift: lift,
      fill: fill,
      radius: widget.radius,
      brightness: brightness,
    );
    // Above the options it bends them; below them there is only the ground,
    // which looks the same bent.
    final lens = moving(
      (rect, up) => !liquid || up <= .02
          ? null
          : FtGlass(
              style: FlowGlass.slide,
              radius: math.min(
                widget.radius ?? double.infinity,
                rect.shortestSide / 2,
              ),
              lift: up,
              ground: Color.alphaBlend(face(up).color, ground),
              sources: [if (!under) _picture],
              sliding: true,
              child: CustomPaint(
                painter: face(up, fill: false),
                child: const SizedBox.expand(),
              ),
            ),
    );
    const none = SizedBox.shrink();
    return _DropScope(
      state: this,
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
          return false;
        },
        // On its own layer: what moves here leaves other glass as it was.
        child: RepaintBoundary(
          child: Listener(
            onPointerDown: _down,
            onPointerMove: _moved,
            onPointerUp: _up,
            onPointerCancel: _lost,
            child: RawGestureDetector(
              excludeFromSemantics: true,
              gestures: _gestures(context),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  moving(
                    (rect, up) => CustomPaint(
                      key: const ValueKey('ft-drop'),
                      // Without a lens on top it stays solid.
                      painter: face(liquid ? up : 0),
                    ),
                  ),
                  // Both places stay, so that the options keep their state.
                  under ? lens : none,
                  FtGlassSource(
                    link: _picture,
                    child: SizeChangedLayoutNotifier(
                      child: Focus(
                        canRequestFocus: false,
                        skipTraversal: true,
                        includeSemantics: false,
                        onKeyEvent: (_, _) {
                          FtDrop._keys = true;
                          return KeyEventResult.ignored;
                        },
                        child: widget.child,
                      ),
                    ),
                  ),
                  under ? none : lens,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 水滴停着时的样子：一层浅底，开玻璃时有亮边。浮起来以后由玻璃接手，这层淡下去。
class FtDropFace extends CustomPainter {
  const FtDropFace({
    required this.tokens,
    required this.top,
    required this.glass,
    required this.lift,
    required this.brightness,
    this.fill = true,
    this.radius,
  });
  final double? radius;
  final FlowTokens tokens;

  /// 为 false 时只画亮边，底色由玻璃自己垫。
  final bool fill;
  final Brightness brightness;
  final bool top, glass;
  final double lift;

  Color get color {
    final base = top ? tokens.onTop.withValues(alpha: .17) : tokens.pick;
    return base.withValues(alpha: base.a * (1 - .75 * lift));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = tokens;
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(
        math.min(radius ?? double.infinity, size.shortestSide / 2),
      ),
    );
    if (fill) canvas.drawRRect(shape, Paint()..color = color);
    if (!glass || lift >= 1) return;
    final rest = 1 - lift;
    if (!top) {
      canvas.drawRRect(
        shape.deflate(.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..color = t.accent.withValues(alpha: .16 * rest),
      );
    }
    final shine = top ? t.onTop : FlowGlass.shine(brightness);
    canvas.drawRRect(
      shape.deflate(top ? .6 : 1.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            shine.withValues(alpha: shine.a * .66 * rest),
            shine.withValues(alpha: .07 * rest),
            shine.withValues(alpha: .07 * rest),
            shine.withValues(alpha: shine.a * .5 * rest),
          ],
          stops: const [0, .36, .62, 1],
        ).createShader(shape.outerRect),
    );
  }

  @override
  bool shouldRepaint(FtDropFace old) =>
      old.tokens != tokens ||
      old.brightness != brightness ||
      old.top != top ||
      old.fill != fill ||
      old.radius != radius ||
      old.glass != glass ||
      old.lift != lift;
}

class _HoldRecognizer extends LongPressGestureRecognizer {
  _HoldRecognizer(this.allow, Duration wait) : super(duration: wait);
  final bool Function(Offset) allow;
  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      allow(event.position) && super.isPointerAllowed(event);
}

class _SlideRecognizer extends HorizontalDragGestureRecognizer {
  _SlideRecognizer(this.allow);
  final bool Function(Offset) allow;
  @override
  bool isPointerAllowed(PointerEvent event) =>
      allow(event.position) && super.isPointerAllowed(event);
}

class _DropScope extends InheritedWidget {
  const _DropScope({required this.state, required super.child});
  final _FtDropState state;
  @override
  bool updateShouldNotify(_DropScope old) => false;
}

/// [FtDrop] 里的一个位置。
class FtDropSpot extends StatefulWidget {
  const FtDropSpot({required this.value, required this.child, super.key});
  final Object value;
  final Widget child;
  @override
  State<FtDropSpot> createState() => _FtDropSpotState();
}

class _FtDropSpotState extends State<FtDropSpot> {
  _FtDropState? _drop;

  void _join() => _drop?._spots[widget.value] = context;
  void _leave(Object value) {
    if (identical(_drop?._spots[value], context)) _drop?._spots.remove(value);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _drop = context.getInheritedWidgetOfExactType<_DropScope>()?.state;
    _join();
  }

  @override
  void didUpdateWidget(FtDropSpot old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _leave(old.value);
    _join();
  }

  @override
  void dispose() {
    _leave(widget.value);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// 一项文字选项。[detail] 是名字后面的数，例如分类的金额。
@immutable
final class FtOption<T extends Object> {
  const FtOption(this.value, this.label, {this.detail, this.key});
  final T value;
  final String label;
  final String? detail;
  final Key? key;
}

/// 一排文字选项，当前那一项下面垫着水滴：分类、支出 / 收入 / 转账、主导航。
///
/// 按住可以滑着选，松开才切换。放在 [FtTopArea] 里时是白字，其余地方是墨色字。
class FtOptions<T extends Object> extends StatelessWidget {
  const FtOptions({
    required this.options,
    required this.selected,
    required this.onSelected,
    this.height = 44,
    this.inset = 11,
    this.drop = 34,
    this.ground,
    this.style,
    this.quiet,
    this.tour = false,
    super.key,
  });
  final List<FtOption<T>> options;
  final T? selected;
  final ValueChanged<T>? onSelected;
  final double height, inset;

  /// 水滴的高度和选项背后的底色，见 [FtDrop]。
  final double drop;
  final Color? ground;
  final TextStyle? style;

  /// 没选中的字；默认比选中的浅。
  final Color? quiet;

  /// 见 [FtDrop.tour]。
  final bool tour;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final top = FtTopArea.covers(context);
    final base = style ?? FlowText.bodySmall;
    return FtDrop(
      selected: selected,
      onSelected: onSelected == null
          ? null
          : (value) => onSelected!(value as T),
      height: drop,
      ground: ground,
      tour: tour,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final option in options)
            FtDropSpot(
              value: option.value,
              child: Semantics(
                button: true,
                selected: option.value == selected,
                child: InkWell(
                  key: option.key,
                  overlayColor: FtDrop.overlay(context),
                  splashFactory: NoSplash.splashFactory,
                  borderRadius: BorderRadius.circular(FlowRadius.pill),
                  onTap: onSelected == null
                      ? null
                      : () => onSelected!(option.value),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: height),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: inset),
                      child: Center(
                        widthFactor: 1,
                        child: _OptionText(
                          option: option,
                          selected: selected,
                          style: base,
                          on: top ? t.onTop : t.picked,
                          off: quiet ?? (top ? t.onTop2 : t.ink2),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 选项的字。按住滑动时，水滴下面那一项先亮起来，粗细等选定了再变。
/// 每一项都按选中时的粗细留位置，换一项时旁边的不会挪动。
class _OptionText extends StatelessWidget {
  const _OptionText({
    required this.option,
    required this.selected,
    required this.style,
    required this.on,
    required this.off,
  });
  final FtOption<Object> option;
  final Object? selected;
  final TextStyle style;
  final Color on, off;

  @override
  Widget build(BuildContext context) {
    final span = TextSpan(
      text: option.label,
      children: [
        if (option.detail != null)
          TextSpan(
            text: ' ${option.detail}',
            style: const TextStyle(
              fontFeatures: FlowText.tabular,
              fontWeight: FontWeight.w500,
            ),
          ),
      ],
    );
    final duration = FlowMotion.of(context, FlowMotion.fast);
    Widget text(Object? lit) => TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: option.value == lit ? on : off),
      duration: duration,
      builder: (context, color, _) => Text.rich(
        span,
        maxLines: 1,
        textAlign: TextAlign.center,
        style: style.copyWith(
          color: color,
          fontWeight: option.value == selected
              ? FontWeight.w600
              : FontWeight.w400,
        ),
      ),
    );
    final under = FtDrop.underOf(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: textWidth(
          context,
          span,
          style.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      child: under == null
          ? text(selected)
          : ValueListenableBuilder(
              valueListenable: under,
              builder: (context, held, _) => text(held ?? selected),
            ),
    );
  }
}
