import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'flow_tokens.dart';

/// 液态玻璃当前怎样显示。
enum FtGlassMode {
  /// 关闭：全部是纸面。
  off,

  /// 磨砂：着色器不可用或画面跟不上时的退路。
  frost,

  /// 折射背后的画面。
  liquid,
}

/// 决定全应用的玻璃模式。放在 `MaterialApp.builder` 里，始终存在，
/// 所以开关时不会重建页面。
class FtGlassHost extends StatefulWidget {
  const FtGlassHost({
    required this.enabled,
    required this.child,
    this.steady = true,
    super.key,
  });
  final bool enabled;

  /// 水滴滑过时按钮不变形，见 [FtGlassContext.glassSteady]。
  final bool steady;
  final Widget child;
  @override
  State<FtGlassHost> createState() => _FtGlassHostState();
}

class _FtGlassHostState extends State<FtGlassHost> {
  static ui.FragmentProgram? _program;
  bool _failed = false, _slow = false, _watching = false;
  int _frames = 0, _late = 0, _badWindows = 0;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  @override
  void didUpdateWidget(FtGlassHost old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled) _prepare();
  }

  @override
  void dispose() {
    _watch(false);
    super.dispose();
  }

  Future<void> _prepare() async {
    // Turning it on again gives the device another chance.
    _slow = false;
    _frames = _late = _badWindows = 0;
    _watch(widget.enabled);
    if (!widget.enabled || _program != null || _failed) return;
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/ft_glass.frag');
    } catch (_) {
      _failed = true;
    }
    if (mounted) setState(() {});
  }

  void _watch(bool on) {
    if (on == _watching) return;
    _watching = on;
    on
        ? SchedulerBinding.instance.addTimingsCallback(_timed)
        : SchedulerBinding.instance.removeTimingsCallback(_timed);
  }

  /// Falls back to frost when more than one frame in ten is drawn too slowly,
  /// twice in a row. Judged in release builds only; others are always slow.
  void _timed(List<FrameTiming> timings) {
    if (!kReleaseMode || _slow) return;
    for (final timing in timings) {
      _frames++;
      // The picture behind is captured while the frame is built, and drawn later.
      const limit = Duration(microseconds: 16700);
      if (timing.rasterDuration > limit || timing.buildDuration > limit) {
        _late++;
      }
      if (_frames < 120) continue;
      _badWindows = _late > 12 ? _badWindows + 1 : 0;
      _frames = _late = 0;
      if (_badWindows == 2 && mounted) {
        setState(() => _slow = true);
        return;
      }
    }
  }

  @override
  Widget build(BuildContext context) => _GlassScope(
    mode: !widget.enabled
        ? FtGlassMode.off
        : _program != null && !_slow
        ? FtGlassMode.liquid
        : FtGlassMode.frost,
    steady: widget.steady,
    program: _program,
    child: widget.child,
  );
}

class _GlassScope extends InheritedWidget {
  const _GlassScope({
    required this.mode,
    required this.steady,
    required this.program,
    required super.child,
  });
  final FtGlassMode mode;
  final bool steady;
  final ui.FragmentProgram? program;
  @override
  bool updateShouldNotify(_GlassScope old) =>
      mode != old.mode || steady != old.steady || program != old.program;
}

extension FtGlassContext on BuildContext {
  FtGlassMode get glass =>
      dependOnInheritedWidgetOfExactType<_GlassScope>()?.mode ??
      FtGlassMode.off;

  /// 水滴从按钮底下过去，字和图标保持原样。关掉时水滴在最上面，按钮透过它看，
  /// 会跟着弯。顶部图上的水滴不受影响：那里弯的是图，不是按钮。
  bool get glassSteady =>
      dependOnInheritedWidgetOfExactType<_GlassScope>()?.steady ?? true;
}

/// 连接一块玻璃和它背后的画面。
final class FtGlassLink {
  _RenderGlassSource? _source;
}

/// 标出可以被玻璃折射的画面。玻璃不能放在它自己折射的画面里面。
///
/// 每个页面路由已经自带一个（见 [FtGlassTransitions]），弹层和弹出菜单用
/// [maybeOf] 取用。给出 [link] 时只连接这个 link，不影响 [maybeOf]。
class FtGlassSource extends StatefulWidget {
  const FtGlassSource({required this.child, this.link, super.key});
  final FtGlassLink? link;
  final Widget child;

  static FtGlassLink? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_SourceScope>()?.link;

  @override
  State<FtGlassSource> createState() => _FtGlassSourceState();
}

class _FtGlassSourceState extends State<FtGlassSource> {
  final _own = FtGlassLink();
  @override
  Widget build(BuildContext context) {
    final link = widget.link;
    if (link != null) return _SourceBox(link: link, child: widget.child);
    return _SourceScope(
      link: _own,
      child: _SourceBox(link: _own, child: widget.child),
    );
  }
}

/// 页面切换动画不变，只是让每个页面都能成为玻璃背后的画面。
class FtGlassTransitions extends PageTransitionsBuilder {
  const FtGlassTransitions(this.inner);
  final PageTransitionsBuilder inner;
  @override
  Duration get transitionDuration => inner.transitionDuration;
  @override
  Duration get reverseTransitionDuration => inner.reverseTransitionDuration;
  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      inner.delegatedTransition;
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => inner.buildTransitions(
    route,
    context,
    animation,
    secondaryAnimation,
    FtGlassSource(child: child),
  );
}

class _SourceScope extends InheritedWidget {
  const _SourceScope({required this.link, required super.child});
  final FtGlassLink link;
  @override
  bool updateShouldNotify(_SourceScope old) => link != old.link;
}

class _SourceBox extends SingleChildRenderObjectWidget {
  const _SourceBox({required this.link, super.child});
  final FtGlassLink link;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderGlassSource(link);
  @override
  void updateRenderObject(BuildContext context, _RenderGlassSource box) =>
      box.link = link;
}

class _RenderGlassSource extends RenderRepaintBoundary {
  _RenderGlassSource(this._link);
  FtGlassLink _link;
  set link(FtGlassLink value) {
    if (identical(value, _link)) return;
    if (identical(_link._source, this)) _link._source = null;
    _link = value;
    if (attached) value._source = this;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _link._source = this;
  }

  @override
  void detach() {
    release();
    if (identical(_link._source, this)) _link._source = null;
    super.detach();
  }

  bool _capturing = false;

  ui.Image? _whole;
  List<Object?>? _wholeSeen;

  /// All of this source with a margin, captured once and used until it changes.
  /// Kept only as long as glass is sliding over it, see [release].
  ({ui.Image image, Offset origin})? captureWhole(double margin, double ratio) {
    if (!attached || !hasSize) return null;
    final origin = _origin, area = (origin & size).inflate(margin);
    final now = <Object?>[size, margin, ratio];
    final known = describe(area, now);
    if (!known || _whole == null || !listEquals(now, _wholeSeen)) {
      release();
      _whole = capture(area, ratio);
      _wholeSeen = now;
    }
    final image = _whole;
    return image == null ? null : (image: image, origin: area.topLeft);
  }

  void release() {
    _whole?.dispose();
    _whole = _wholeSeen = null;
  }

  Offset get _origin =>
      MatrixUtils.transformPoint(getTransformTo(null), Offset.zero);

  /// Lists everything painted inside [global]. Two equal lists mean the same
  /// picture. False when that cannot be told.
  bool describe(Rect global, List<Object?> into) {
    final painted = layer;
    if (painted == null || !attached || !hasSize) {
      into.add(null);
      return true;
    }
    final origin = _origin;
    into.add(global.topLeft - origin);
    return _describe(painted, Offset.zero, global.shift(-origin), into);
  }

  /// The picture inside [global], or null while nothing has been painted.
  /// Glass placed inside its own source would ask again without end.
  ui.Image? capture(Rect global, double ratio) {
    final painted = layer as OffsetLayer?;
    if (painted == null || !attached || !hasSize || _capturing) return null;
    final origin = _origin;
    _capturing = true;
    try {
      return painted.toImageSync(global.shift(-origin), pixelRatio: ratio);
    } finally {
      _capturing = false;
    }
  }
}

/// Shadows and strokes may reach a little outside of what was laid out.
const _overhang = 48.0;

bool _describe(
  ContainerLayer parent,
  Offset at,
  Rect area,
  List<Object?> into,
) {
  for (
    var child = parent.firstChild;
    child != null;
    child = child.nextSibling
  ) {
    switch (child) {
      case PictureLayer():
        if (child.canvasBounds.shift(at).inflate(_overhang).overlaps(area)) {
          into
            ..add(child.picture)
            ..add(at);
        }
      case _LiquidLayer():
        final place = (at + child.offset) & child.box.size;
        if (place.inflate(_overhang).overlaps(area)) {
          into
            ..add(child._current)
            ..add(place);
        }
      case ImageFilterLayer():
        return false;
      case TransformLayer():
        final matrix = child.transform ?? Matrix4.identity();
        final move = MatrixUtils.getAsTranslation(matrix);
        if (move != null) {
          if (!_describe(child, at + child.offset + move, area, into)) {
            return false;
          }
        } else {
          into
            ..add(matrix.clone())
            ..add(at + child.offset);
          // Places inside are no longer comparable, so all of it counts.
          if (!_describe(child, Offset.zero, Rect.largest, into)) return false;
        }
      case OpacityLayer():
        into.add(child.alpha);
        if (!_describe(child, at + child.offset, area, into)) {
          return false;
        }
      case OffsetLayer():
        if (!_describe(child, at + child.offset, area, into)) return false;
      case ClipRectLayer():
        final clip = child.clipRect?.shift(at);
        if (clip != null && !clip.overlaps(area)) continue;
        into.add(clip);
        if (!_describe(child, at, area, into)) return false;
      case ClipRRectLayer():
        into
          ..add(child.clipRRect)
          ..add(at);
        if (!_describe(child, at, area, into)) return false;
      case ClipPathLayer():
        into
          ..add(child.clipPath)
          ..add(at);
        if (!_describe(child, at, area, into)) return false;
      case ColorFilterLayer():
        into.add(child.colorFilter);
        if (!_describe(child, at, area, into)) return false;
      case LeaderLayer():
        if (!_describe(child, at + child.offset, area, into)) return false;
      case AnnotatedRegionLayer():
        if (!_describe(child, at, area, into)) return false;
      default:
        return false;
    }
  }
  return true;
}

/// 一块玻璃底板。只用于浮起来的层：导航、工具条、菜单、弹层和提示。
/// 账单、金额和正文始终是纸面。
///
/// [sources] 按从后到前的顺序给出背后的画面；为空时用磨砂。
class FtGlass extends StatelessWidget {
  const FtGlass({
    required this.style,
    required this.radius,
    this.sources = const [],
    this.lift = 1,
    this.ground,
    this.sliding = false,
    this.child,
    super.key,
  });
  final FlowGlass style;
  final double radius;
  final List<FtGlassLink> sources;

  /// 0 到 1：玻璃从贴着底面到完全浮起。
  final double lift;

  /// 背后的画面透明处垫什么颜色；默认是页面底色。
  final Color? ground;

  /// 玻璃在一小块不动的画面上滑（选项行上的水滴）：那块画面只截一次。
  /// 只用于单个来源的透镜。
  final bool sliding;
  final Widget? child;

  /// 一共画过几次玻璃，只给测试看：背后没变时不该增加。
  @visibleForTesting
  static int drawn = 0;

  @override
  Widget build(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_GlassScope>();
    final t = context.ft;
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final contrast = MediaQuery.highContrastOf(context);
    final base = style.solid ? t.ink : t.surface;
    final look = _Look(
      style: style,
      radius: radius,
      lift: lift,
      tint: contrast
          ? base
          : base.withValues(alpha: dark ? style.tintDark : style.tint),
      ground: ground ?? t.ground,
      shine: style.solid
          ? FlowGlass.shineEnd(Brightness.dark)
          : FlowGlass.shine(brightness),
      shineEnd: style.solid
          ? FlowGlass.shineEnd(Brightness.dark)
          : FlowGlass.shineEnd(brightness),
      shadow: FlowGlass.shadow(brightness),
      ink: t.ink,
    );
    final program = scope?.program;
    if (!contrast &&
        scope?.mode == FtGlassMode.liquid &&
        program != null &&
        sources.isNotEmpty) {
      return _LiquidBox(
        look: look,
        program: program,
        sources: sources,
        sliding: sliding,
        // A strongly blurred picture needs few pixels, and browsers read every
        // one of them back from the graphics card.
        ratio: MediaQuery.devicePixelRatioOf(
          context,
        ).clamp(1, style.soften >= 10 ? 1.25 : (kIsWeb ? 2 : 3)),
        child: child,
      );
    }
    final frosted = CustomPaint(
      painter: _FacePainter(look),
      child: child ?? const SizedBox.expand(),
    );
    return CustomPaint(
      painter: _ShadowPainter(look),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: contrast || style.soften == 0
            ? frosted
            : BackdropFilter(
                filter: ui.ImageFilter.compose(
                  outer: _saturate(1.4),
                  inner: ui.ImageFilter.blur(
                    sigmaX: 18,
                    sigmaY: 18,
                    tileMode: TileMode.clamp,
                  ),
                ),
                child: frosted,
              ),
      ),
    );
  }
}

ColorFilter _saturate(double s) {
  final r = .2126 * (1 - s), g = .7152 * (1 - s), b = .0722 * (1 - s);
  return ColorFilter.matrix([
    r + s, g, b, 0, 0, //
    r, g + s, b, 0, 0, //
    r, g, b + s, 0, 0, //
    0, 0, 0, 1, 0,
  ]);
}

@immutable
final class _Look {
  const _Look({
    required this.style,
    required this.radius,
    required this.lift,
    required this.tint,
    required this.ground,
    required this.shine,
    required this.shineEnd,
    required this.shadow,
    required this.ink,
  });
  final FlowGlass style;
  final double radius, lift;
  final Color tint, ground, shine, shineEnd, shadow, ink;

  RRect shape(Size size) => RRect.fromRectAndRadius(
    Offset.zero & size,
    Radius.circular(radius.clamp(0, size.shortestSide / 2)),
  );

  void paintShadow(Canvas canvas, Size size) {
    if (lift <= 0) return;
    final rrect = shape(size);
    canvas
      ..save()
      ..clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(rrect.outerRect.inflate(80))
          ..addRRect(rrect),
      )
      ..drawRRect(
        rrect.shift(Offset(0, 9 * lift)),
        Paint()
          ..color = shadow.withValues(alpha: shadow.a * lift)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 13),
      )
      ..restore();
  }

  /// Tint and the light along the edge. The caller has clipped to the shape.
  void paintFace(Canvas canvas, Size size) {
    final rrect = shape(size);
    canvas.drawRRect(rrect, Paint()..color = tint);
    if (style.soften == 0) {
      // A drop: brighter towards its rim, a little darker at the bottom.
      canvas
        ..drawRRect(
          rrect,
          Paint()
            ..color = shine.withValues(alpha: .34 * lift * shine.a)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 10
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        )
        ..drawRRect(
          rrect.shift(const Offset(0, -2)),
          Paint()
            ..color = ink.withValues(alpha: .1 * lift)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
    }
    canvas.drawRRect(
      rrect.deflate(.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = ui.Gradient.linear(
          rrect.outerRect.topLeft,
          rrect.outerRect.bottomRight,
          [
            shine.withValues(alpha: shine.a * lift),
            shine.withValues(alpha: 0),
            shineEnd.withValues(alpha: 0),
            shineEnd.withValues(alpha: shineEnd.a * lift),
          ],
          const [0, .34, .62, 1],
        ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is _Look &&
      other.style == style &&
      other.radius == radius &&
      other.lift == lift &&
      other.tint == tint &&
      other.ground == ground &&
      other.shine == shine &&
      other.shineEnd == shineEnd &&
      other.shadow == shadow &&
      other.ink == ink;
  @override
  int get hashCode =>
      Object.hash(style, radius, lift, tint, ground, shine, shadow, ink);
}

class _FacePainter extends CustomPainter {
  const _FacePainter(this.look);
  final _Look look;
  @override
  void paint(Canvas canvas, Size size) => look.paintFace(canvas, size);
  @override
  bool shouldRepaint(_FacePainter old) => old.look != look;
}

class _ShadowPainter extends CustomPainter {
  const _ShadowPainter(this.look);
  final _Look look;
  @override
  void paint(Canvas canvas, Size size) => look.paintShadow(canvas, size);
  @override
  bool shouldRepaint(_ShadowPainter old) => old.look != look;
}

class _LiquidBox extends SingleChildRenderObjectWidget {
  const _LiquidBox({
    required this.look,
    required this.program,
    required this.sources,
    required this.sliding,
    required this.ratio,
    super.child,
  });
  final _Look look;
  final ui.FragmentProgram program;
  final List<FtGlassLink> sources;
  final bool sliding;
  final double ratio;
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLiquid(look, program, sources, ratio)..sliding = sliding;
  @override
  void updateRenderObject(BuildContext context, _RenderLiquid box) => box
    ..look = look
    ..sources = sources
    ..sliding = sliding
    ..ratio = ratio;
}

class _RenderLiquid extends RenderProxyBox {
  _RenderLiquid(
    this._look,
    ui.FragmentProgram program,
    this.sources,
    this.ratio,
  ) : _shader = program.fragmentShader();
  final ui.FragmentShader _shader;
  final _layer = LayerHandle<_LiquidLayer>();
  List<FtGlassLink> sources;
  bool sliding = false;
  double ratio;
  _Look _look;
  set look(_Look value) {
    if (value == _look) return;
    _look = value;
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void performLayout() {
    if (child != null) return super.performLayout();
    size = constraints.biggest;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    // Kept between paints, so that what it has drawn can be used again.
    context.addLayer((_layer.layer ??= _LiquidLayer(this))..offset = offset);
    super.paint(context, offset);
  }

  @override
  void detach() {
    if (sliding) sources.firstOrNull?._source?.release();
    super.detach();
  }

  @override
  void dispose() {
    _layer.layer = null;
    _shader.dispose();
    super.dispose();
  }

  static const _pad = 16.0;

  /// What is captured around the glass. Browsers set up a new surface whenever
  /// the size differs from the last one, and a moving drop changes its size
  /// with every frame, so sizes go up in steps.
  Rect get _area {
    final step = 64 / ratio;
    double up(double v) => ((v + _pad * 2) / step).ceil() * step;
    return const Offset(-_pad, -_pad) & Size(up(size.width), up(size.height));
  }

  /// Everything the drawn glass depends on, or null when that is not known.
  List<Object?>? describe() {
    final origin = MatrixUtils.transformPoint(
      getTransformTo(null),
      Offset.zero,
    );
    final area = _area.shift(origin);
    final all = <Object?>[_look, size, ratio];
    for (final link in sources.take(2)) {
      final source = link._source;
      if (source == null) {
        all.add(null);
      } else if (!source.describe(area, all)) {
        return null;
      }
    }
    return all;
  }

  /// Draws the glass with what is behind it right now. The captured images are
  /// released before this returns; the drawn glass itself goes with its layer.
  ui.Picture compose() {
    final style = _look.style;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    _look.paintShadow(canvas, size);
    final origin = MatrixUtils.transformPoint(
      getTransformTo(null),
      Offset.zero,
    );
    final whole = sliding && style.soften == 0
        ? sources.firstOrNull?._source?.captureWhole(_pad * 2, ratio)
        : null;
    final area = _area;
    final images = [
      if (whole != null)
        whole.image
      else
        for (final link in sources.take(2))
          ?link._source?.capture(area.shift(origin), ratio),
    ];
    final from = whole == null ? -area.topLeft : origin - whole.origin;
    final rrect = _look.shape(size);
    canvas
      ..save()
      ..clipRRect(rrect)
      ..drawRect(area, Paint()..color = _look.ground);
    if (images.isNotEmpty) {
      if (style.soften > 0) {
        final paint = Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: style.soften,
            sigmaY: style.soften,
            tileMode: TileMode.clamp,
          )
          ..colorFilter = _saturate(style.saturation)
          ..filterQuality = FilterQuality.low;
        for (final image in images) {
          canvas.drawImageRect(
            image,
            Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
            area,
            paint,
          );
        }
      }
      final lens = style.soften == 0;
      final band = lens ? style.band : style.band.clamp(0.0, size.height / 2.1);
      final shape = lens ? const Size(184, 152) : size;
      final values = [
        size.width, size.height, from.dx, from.dy, ratio, //
        images.first.width.toDouble(), images.first.height.toDouble(),
        shape.width, shape.height, lens ? 76.0 : rrect.tlRadiusX, band, //
        style.bend * (lens ? _look.lift : 1), style.spread, lens ? 0.0 : 1.0,
        lens ? 1 + (style.saturation - 1) * _look.lift : style.saturation,
        _look.ground.r, _look.ground.g, _look.ground.b, 1.0,
      ];
      for (final (i, value) in values.indexed) {
        _shader.setFloat(i, value);
      }
      _shader
        ..setImageSampler(0, images.first)
        ..setImageSampler(1, images.last);
      canvas.drawRect(Offset.zero & size, Paint()..shader = _shader);
    }
    _look.paintFace(canvas, size);
    canvas.restore();
    final picture = recorder.endRecording();
    if (whole == null) {
      for (final image in images) {
        image.dispose();
      }
    }
    return picture;
  }
}

/// Checked with every frame, so the glass always shows the same frame as the
/// content under it, without a delay and without its own ticker. It is drawn
/// again only when that content has changed: capturing it is slow in browsers,
/// which read every pixel back from the graphics card.
class _LiquidLayer extends Layer {
  _LiquidLayer(this.box);
  final _RenderLiquid box;
  Offset offset = Offset.zero;

  /// Pictures with the frame they were made in. The engine may still be
  /// drawing the last ones, so they are released a few frames later.
  final List<(int, ui.Picture)> _drawn = [];
  List<Object?>? _seen;

  ui.Picture? get _current => _drawn.isEmpty ? null : _drawn.last.$2;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void addToScene(ui.SceneBuilder builder) {
    if (!box.attached || !box.hasSize || box.size.isEmpty) return;
    final frame =
        SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
    final frames = {for (final (made, _) in _drawn) made}.toList()..sort();
    if (frames.length > 3) {
      final oldest = frames[frames.length - 3];
      _drawn.removeWhere((entry) {
        if (entry.$1 >= oldest || entry == _drawn.last) return false;
        entry.$2.dispose();
        return true;
      });
    }
    final now = box.describe();
    final same = now != null && listEquals(now, _seen) ? _current : null;
    if (same != null) {
      builder.addPicture(offset, same);
      return;
    }
    final picture = box.compose();
    FtGlass.drawn++;
    _seen = now;
    _drawn.add((frame, picture));
    builder.addPicture(offset, picture);
  }

  @override
  void dispose() {
    final left = List.of(_drawn);
    _drawn.clear();
    SchedulerBinding.instance.addPostFrameCallback((_) {
      for (final (_, picture) in left) {
        picture.dispose();
      }
    });
    super.dispose();
  }
}
