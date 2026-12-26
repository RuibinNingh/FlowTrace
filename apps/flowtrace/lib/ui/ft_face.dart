import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_top.dart';

/// 一个人的圆：有照片放照片，没有就画一笔由编号决定的手写线，同一个人在哪儿都
/// 一样。只是个样子，名字要写在旁边，读屏不念它。
///
/// 人物（没有账号的人）用 [FtFace.person]，只描一个圈；没有人用 [FtFace.blank]。
class FtFace extends StatelessWidget {
  const FtFace(this.id, {this.photo, this.size = 28, super.key})
    : person = false;
  const FtFace.person(this.id, {this.size = 28, super.key})
    : photo = null,
      person = true;
  const FtFace.blank({this.size = 28, super.key})
    : id = null,
      photo = null,
      person = true;

  final String? id;
  final Uint8List? photo;
  final double size;
  final bool person;

  @override
  Widget build(BuildContext context) {
    final t = context.ft, top = FtTopArea.covers(context);
    final ink = top ? t.onTop : t.accent;
    Widget drawn() => CustomPaint(
      painter: _FacePainter(
        id: id,
        ink: ink,
        ground: person
            ? null
            : top
            ? t.onTop.withValues(alpha: .2)
            : t.accentWash(.13),
      ),
    );
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: photo == null
            ? drawn()
            : ClipOval(
                child: Image.memory(
                  photo!,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                      .ceil(),
                  errorBuilder: (_, _, _) => drawn(),
                ),
              ),
      ),
    );
  }
}

/// 一笔怎么走：绕几圈、往哪边斜，都由编号定。画在 40×40 的格子里。
@visibleForTesting
List<Offset> facePen(String id) {
  final dice = _Dice('$id/pen');
  for (var i = 0; i < 5; i++) {
    dice.next();
  }
  final loops = 1.5 + (dice.next() * 4).floor() * .5;
  final wide = .16 + dice.next() * .2, lean = (dice.next() - .5) * .7;
  final a = dice.next() * 6.28, b = dice.next() * 6.28;
  final fade = .35 + dice.next() * .6;
  final path = <Offset>[
    for (var i = 0; i <= 60; i++)
      if (i / 60 case final t)
        Offset(
          t + wide * math.sin(loops * 6.283 * t + a) * (1 - t * .4),
          math.sin(loops * 6.283 * t + b) * (1 - fade * t) +
              lean * (t - .5) * 2,
        ),
  ];
  var box = Rect.fromPoints(path.first, path.first);
  for (final at in path) {
    box = box.expandToInclude(Rect.fromPoints(at, at));
  }
  final y = math.min(21 / box.width, 16 / box.height);
  final x = math.min(y * 1.7, 21 / box.width);
  return [
    for (final at in path)
      Offset(
        20 + (at.dx - box.center.dx) * x,
        20 + (at.dy - box.center.dy) * y,
      ),
  ];
}

/// The same numbers on every platform; web integers are doubles, so the
/// 32-bit product is put together from two halves.
final class _Dice {
  _Dice(String seed) {
    var hash = 2166136261;
    for (final unit in seed.codeUnits) {
      hash = (hash ^ unit) & 0xffffffff;
      final low = (hash & 0xffff) * 16777619;
      final high = ((hash >> 16) & 0xffff) * 16777619 % 65536;
      hash = (low + high * 65536) % 4294967296;
    }
    _state = hash == 0 ? 1 : hash;
  }
  late int _state;
  double next() => (_state = _state * 48271 % 2147483647) / 2147483647;
}

class _FacePainter extends CustomPainter {
  _FacePainter({required this.id, required this.ink, required this.ground});
  final String? id;
  final Color ink;

  /// 为 null 时只描一个圈。
  final Color? ground;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero), r = size.shortestSide / 2;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (ground case final ground?) {
      canvas.drawCircle(center, r, Paint()..color = ground);
    } else {
      line
        ..color = ink.withValues(alpha: .45)
        ..strokeWidth = 1.5;
      if (id != null) {
        canvas.drawCircle(center, r - .75, line);
      } else {
        final ring = Rect.fromCircle(center: center, radius: r - .75);
        const parts = 14;
        for (var i = 0; i < parts; i++) {
          canvas.drawArc(
            ring,
            i * 2 * math.pi / parts,
            math.pi / parts,
            false,
            line,
          );
        }
      }
    }
    if (id == null) return;
    final scale = size.shortestSide / 40;
    final points = facePen(id!);
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final at in points.skip(1)) {
      path.lineTo(at.dx, at.dy);
    }
    canvas
      ..save()
      ..scale(scale)
      ..drawPath(
        path,
        line
          ..color = ink
          ..strokeWidth = 2.6,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_FacePainter old) =>
      old.id != id || old.ink != ink || old.ground != ground;
}
