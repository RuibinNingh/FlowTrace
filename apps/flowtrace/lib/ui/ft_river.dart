import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_ledger.dart';

/// 水流里的一股。
@immutable
final class FtRiverPart {
  const FtRiverPart(
    this.value,
    this.name,
    this.weight, {
    required this.amount,
    this.yuan = 0,
    this.says,
    this.rest = false,
  });
  final Object value;
  final String name, amount;

  /// 有多宽；[yuan] 决定字的粗细。
  final double weight, yuan;

  /// 读屏念什么，例如“餐饮 1,038.30，19%”。
  final String? says;

  /// 剩下那些小的合成的一股，不能点。
  final bool rest;
}

/// 一股水从左边进来，分成几股：谁分走得多一眼看出来。放在 [FtTopArea] 里。
///
/// 点一股或右边的名字触发 [onTap]。换一批 [parts] 时每一股顺着变过去，
/// 所以把一股再往下分时看得出是同一条水。
class FtRiver extends StatefulWidget {
  const FtRiver({
    required this.parts,
    required this.onTap,
    this.selected,
    this.onBack,
    this.backKey,
    super.key,
  });
  final List<FtRiverPart> parts;
  final ValueChanged<Object>? onTap;

  /// 亮着的那一股，其余退后；为 null 时都亮。
  final Object? selected;

  /// 左上角的“全部”：现在看的是其中一股再往下分的样子。
  final VoidCallback? onBack;
  final Key? backKey;

  static double heightOf(BuildContext context) =>
      (FlowLayout.isWide(context) ? 256 : 240) *
      math.min(1.4, FtBillLine.scaleOf(context));

  @override
  State<FtRiver> createState() => _FtRiverState();
}

/// Where one stream leaves the trunk, where it arrives and how thick it is.
typedef _Stream = ({double from, double to, double thick, double shown});

typedef _Mouth = ({double top, double room, double size});

class _FtRiverState extends State<FtRiver> with TickerProviderStateMixin {
  late final _turn = AnimationController(
    vsync: this,
    value: 1,
    duration: FlowMotion.turn,
  );
  late final _pour = AnimationController(
    vsync: this,
    duration: FlowMotion.grow,
  );
  List<_Stream> _old = const [], _now = const [];
  bool _poured = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_poured) return;
    _poured = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _pour.value = 1;
    } else {
      _pour.forward();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    _pour.dispose();
    super.dispose();
  }

  static _Stream _between(_Stream a, _Stream b, double t) => (
    from: lerpDouble(a.from, b.from, t)!,
    to: lerpDouble(a.to, b.to, t)!,
    thick: lerpDouble(a.thick, b.thick, t)!,
    shown: lerpDouble(a.shown, b.shown, t)!,
  );

  /// A stream that is not there has no width and lies where the last one is.
  static _Stream _at(List<_Stream> all, int i) => i < all.length
      ? all[i]
      : all.isEmpty
      ? (from: 0, to: 0, thick: 0, shown: 0)
      : (from: all.last.from, to: all.last.to, thick: 0, shown: 0);

  List<_Stream> get _shown {
    final t = FlowMotion.ease.transform(_turn.value);
    if (t >= 1) return _now;
    return [
      for (var i = 0; i < math.max(_old.length, _now.length); i++)
        _between(_at(_old, i), _at(_now, i), t),
    ];
  }

  void _flowTo(List<_Stream> next) {
    if (_now.length == next.length &&
        [for (final (i, s) in next.indexed) s == _now[i]].every((e) => e)) {
      return;
    }
    final first = _now.isEmpty;
    _old = _shown;
    _now = next;
    if (first || MediaQuery.disableAnimationsOf(context)) {
      _turn.value = 1;
    } else {
      _turn.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final wide = FlowLayout.isWide(context);
    final height = FtRiver.heightOf(context);
    final parts = widget.parts;
    if (parts.isEmpty) return SizedBox(height: height);
    final scale = math.min(1.3, FtBillLine.scaleOf(context));
    final column =
        (wide
            ? 196.0
            : widget.onBack == null
            ? 116.0
            : 134.0) *
        math.min(1.15, scale);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, box) {
          final reach = math.max(40.0, box.maxWidth - column);
          final (streams, mouths) = _lay(parts, height, scale, wide: wide);
          _flowTo([
            for (final (i, s) in streams.indexed)
              (
                from: s.from,
                to: s.to,
                thick: s.thick,
                shown:
                    widget.selected == null || widget.selected == parts[i].value
                    ? 1
                    : .3,
              ),
          ]);
          return MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.3,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: GestureDetector(
                    excludeFromSemantics: true,
                    behavior: HitTestBehavior.opaque,
                    onTapUp: widget.onTap == null
                        ? null
                        : (e) {
                            for (final (i, s) in _now.indexed) {
                              if (_ribbon(s, reach).contains(e.localPosition)) {
                                if (parts[i].rest) return;
                                return widget.onTap!(parts[i].value);
                              }
                            }
                          },
                    child: AnimatedBuilder(
                      animation: Listenable.merge([_turn, _pour]),
                      builder: (context, _) => RepaintBoundary(
                        child: CustomPaint(
                          painter: _RiverPainter(
                            _shown,
                            reach,
                            Curves.easeInOutCubic.transform(_pour.value),
                            t.onTop,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                for (final (i, part) in parts.indexed)
                  AnimatedPositioned(
                    key: ValueKey(part.value),
                    duration: FlowMotion.of(context, FlowMotion.turn),
                    curve: FlowMotion.ease,
                    top: mouths[i].top,
                    height: mouths[i].room,
                    left: reach + 8,
                    right: 0,
                    child: _name(part, mouths[i].size / scale, t),
                  ),
                if (widget.onBack != null)
                  Positioned(
                    left: -6,
                    top: -8,
                    child: TextButton.icon(
                      key: widget.backKey,
                      onPressed: widget.onBack,
                      style: TextButton.styleFrom(
                        foregroundColor: t.onTop,
                        padding: const EdgeInsets.only(left: 2, right: 12),
                        minimumSize: const Size(44, 36),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        textStyle: FlowText.bodySmall.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      icon: const Icon(Icons.chevron_left_rounded, size: 20),
                      label: const Text('全部'),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _name(FtRiverPart part, double size, FlowTokens t) {
    final dim = widget.selected != null && widget.selected != part.value;
    final tap = part.rest || widget.onTap == null
        ? null
        : () => widget.onTap!(part.value);
    final style = FlowText.body.copyWith(
      color: t.onTop,
      fontSize: size,
      height: 1.2,
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: dim ? .55 : 1),
      duration: FlowMotion.of(context, FlowMotion.base),
      builder: (context, shown, child) => Opacity(opacity: shown, child: child),
      child: Semantics(
        button: tap != null,
        selected: widget.selected == part.value,
        label: part.says ?? '${part.name} ${part.amount}',
        excludeSemantics: true,
        onTap: tap,
        child: InkWell(
          key: ValueKey('river-${part.value}'),
          borderRadius: BorderRadius.circular(FlowRadius.segment),
          onTap: tap,
          // Thin streams share little room, and their names may stand closer
          // than a line is high.
          child: OverflowBox(
            maxHeight: double.infinity,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    part.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.copyWith(
                      fontWeight: FlowHeft.title(part.yuan),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  part.amount,
                  maxLines: 1,
                  style: style.copyWith(
                    fontWeight: FlowHeft.amount(part.yuan),
                    fontFeatures: FlowText.tabular,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Every stream keeps at least the height of a line of text, more for larger
  /// text. With many of them all lines move closer, so that the water itself
  /// always has room; the scale is the same for every stream.
  static (List<_Stream>, List<_Mouth>) _lay(
    List<FtRiverPart> parts,
    double height,
    double scale, {
    required bool wide,
  }) {
    const gap = 3.0, between = 1.5;
    final weights = [for (final p in parts) math.max(p.weight, 0.0)];
    final most = math.max(weights.reduce(math.max), 1e-9);
    final total = math.max(weights.fold(0.0, (a, b) => a + b), 1e-9);
    final sizes = [
      for (final w in weights)
        ((wide ? 14 : 12.5) + math.sqrt(w / most) * 5) * scale,
    ];
    final tight = math.min(
      1.0,
      height * .72 / sizes.fold(0.0, (sum, size) => sum + size + 5),
    );
    double room(int i, double k) =>
        math.max(weights[i] * k + gap, (sizes[i] + 5) * tight);
    double need(double k) {
      var sum = 0.0;
      for (var i = 0; i < parts.length; i++) {
        sum += room(i, k);
      }
      return sum;
    }

    var low = 0.0, high = height * .46 / total;
    for (var i = 0; i < 40; i++) {
      final k = (low + high) / 2;
      need(k) <= height ? low = k : high = k;
    }
    final k = low, gaps = parts.length - 1;
    // Only a few streams spread out to both sides.
    final loose = math.min(34.0, (height - need(k)) / math.max(1, gaps));
    var from = (height - total * k - gaps * between) / 2;
    var to = (height - need(k) - loose * gaps) / 2;
    final streams = <_Stream>[], mouths = <_Mouth>[];
    for (var i = 0; i < parts.length; i++) {
      final thick = math.max(weights[i] * k, 1.2), space = room(i, k);
      streams.add((
        from: from,
        to: to + (space - thick) / 2,
        thick: thick,
        shown: 1,
      ));
      mouths.add((top: to, room: space, size: sizes[i]));
      from += thick + between;
      to += space + loose;
    }
    return (streams, mouths);
  }
}

/// It comes in from beyond the edge of the page.
const _bleed = 60.0;

Path _ribbon(_Stream s, double reach) {
  final a = s.from, b = s.to, h = s.thick;
  return Path()
    ..moveTo(-_bleed, a)
    ..lineTo(reach * .12, a)
    ..cubicTo(reach * .5, a, reach * .52, b, reach, b)
    ..lineTo(reach, b + h)
    ..cubicTo(reach * .52, b + h, reach * .5, a + h, reach * .12, a + h)
    ..lineTo(-_bleed, a + h)
    ..close();
}

class _RiverPainter extends CustomPainter {
  _RiverPainter(this.streams, this.reach, this.poured, this.color);
  final List<_Stream> streams;
  final double reach, poured;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (poured < 1) {
      canvas.clipRect(
        Rect.fromLTRB(
          -_bleed,
          -40,
          -_bleed + (reach + _bleed + 1) * poured,
          size.height + 40,
        ),
      );
    }
    for (final s in streams) {
      if (s.shown <= 0 || s.thick <= 0) continue;
      canvas.drawPath(
        _ribbon(s, reach),
        Paint()..color = color.withValues(alpha: s.shown),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RiverPainter old) =>
      old.streams != streams ||
      old.poured != poured ||
      old.reach != reach ||
      old.color != color;
}
