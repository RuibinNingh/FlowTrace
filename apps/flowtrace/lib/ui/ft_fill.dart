import 'package:flutter/material.dart';

/// 图上一块怎么填：实心、浅一层、只描边、斜纹。人物只描边，没写是谁的用斜纹，
/// 要删掉的也用斜纹。
enum FtFill { solid, soft, outline, hatched }

/// 按 [fill] 画一块圆角矩形；放在顶部的蓝上，[ground] 是它的底色。
class FtFillPainter extends CustomPainter {
  const FtFillPainter({
    required this.fill,
    required this.ink,
    this.shape = BorderRadius.zero,
  });
  final FtFill fill;
  final Color ink;
  final BorderRadius shape;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final box = shape.toRRect(Offset.zero & size);
    switch (fill) {
      case FtFill.solid:
        canvas.drawRRect(box, Paint()..color = ink);
      case FtFill.soft:
        canvas.drawRRect(box, Paint()..color = ink.withValues(alpha: .34));
      case FtFill.outline:
        final line = size.shortestSide < 4 ? size.shortestSide / 2 : 2.0;
        canvas.drawRRect(
          box.deflate(line / 2),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = line
            ..color = ink,
        );
      case FtFill.hatched:
        canvas
          ..save()
          ..clipRRect(box)
          ..drawRRect(box, Paint()..color = ink.withValues(alpha: .4));
        final stroke = Paint()
          ..strokeWidth = 3.4
          ..color = ink;
        // Every stripe leans the same way whatever the block's height.
        for (var x = -size.height * .47; x < size.width; x += 8) {
          canvas.drawLine(
            Offset(x, size.height + 2),
            Offset(x + (size.height + 2) * .47, 0),
            stroke,
          );
        }
        canvas.restore();
    }
  }

  @override
  bool shouldRepaint(FtFillPainter old) =>
      old.fill != fill || old.ink != ink || old.shape != shape;
}
