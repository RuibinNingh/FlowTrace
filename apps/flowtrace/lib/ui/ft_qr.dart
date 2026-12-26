import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import 'flow_tokens.dart';

/// 二维码。相机要认得出来，所以不管深色浅色都是白底黑格。
class FtQr extends StatefulWidget {
  const FtQr(this.data, {required this.says, this.size = 164, super.key});
  final String data;

  /// 读屏念什么，例如“邀请链接的二维码”。
  final String says;
  final double size;

  @override
  State<FtQr> createState() => _FtQrState();
}

class _FtQrState extends State<FtQr> {
  late QrImage _image = _make();
  QrImage _make() => QrImage(
    QrCode.fromData(
      data: widget.data,
      errorCorrectLevel: QrErrorCorrectLevel.M,
    ),
  );

  @override
  void didUpdateWidget(FtQr old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _image = _make();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: widget.says,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(FlowRadius.control),
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _QrPainter(_image),
      ),
    ),
  );
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.image);
  final QrImage image;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = FlowTokens.qrPaper);
    // Four quiet cells around it, as the format asks for.
    final n = image.moduleCount, cell = size.width / (n + 8);
    final ink = Paint()
      ..color = FlowTokens.qrInk
      ..isAntiAlias = false;
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (!image.isDark(y, x)) continue;
        canvas.drawRect(
          Rect.fromLTRB(
            (x + 4) * cell,
            (y + 4) * cell,
            (x + 5) * cell + .3,
            (y + 5) * cell + .3,
          ),
          ink,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.image != image;
}
