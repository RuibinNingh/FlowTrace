import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'flow_tokens.dart';

/// 取出 [FtCrop] 里圈住的那一块。
class FtCropController {
  _FtCropState? _state;

  /// 边长 [side] 的正方形 PNG；还没画出来时为 null。
  Future<Uint8List?> cut({int side = 512}) async => _state?._cut(side);
}

/// 把照片拖一拖、放大缩小，圈住要的那一块。圆外面写淡，存下来的是正方形。
class FtCrop extends StatefulWidget {
  const FtCrop({
    required this.image,
    required this.controller,
    this.size = 240,
    super.key,
  });
  final ui.Image image;
  final FtCropController controller;
  final double size;

  @override
  State<FtCrop> createState() => _FtCropState();
}

class _FtCropState extends State<FtCrop> {
  late final _view = TransformationController(_middle());

  /// 短的那边正好填满。
  double get _scale =>
      widget.size / math.min(widget.image.width, widget.image.height);
  Size get _whole =>
      Size(widget.image.width * _scale, widget.image.height * _scale);
  Matrix4 _middle() => Matrix4.translationValues(
    (widget.size - _whole.width) / 2,
    (widget.size - _whole.height) / 2,
    0,
  );

  @override
  void initState() {
    super.initState();
    widget.controller._state = this;
  }

  @override
  void didUpdateWidget(FtCrop old) {
    super.didUpdateWidget(old);
    widget.controller._state = this;
    if (old.image != widget.image) _view.value = _middle();
  }

  @override
  void dispose() {
    if (widget.controller._state == this) widget.controller._state = null;
    _view.dispose();
    super.dispose();
  }

  Future<Uint8List?> _cut(int side) async {
    final from = _view.toScene(Offset.zero);
    final to = _view.toScene(Offset(widget.size, widget.size));
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      widget.image,
      Rect.fromPoints(from / _scale, to / _scale),
      Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
      Paint()..filterQuality = FilterQuality.high,
    );
    final picture = recorder.endRecording();
    final cut = await picture.toImage(side, side);
    picture.dispose();
    final bytes = await cut.toByteData(format: ui.ImageByteFormat.png);
    cut.dispose();
    return bytes?.buffer.asUint8List();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: '拖动照片，圈住要的部分',
    child: ClipRRect(
      borderRadius: BorderRadius.circular(FlowRadius.control),
      child: SizedBox.square(
        dimension: widget.size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            InteractiveViewer(
              transformationController: _view,
              constrained: false,
              minScale: 1,
              maxScale: 5,
              child: SizedBox.fromSize(
                size: _whole,
                child: RawImage(image: widget.image, fit: BoxFit.fill),
              ),
            ),
            IgnorePointer(
              child: CustomPaint(painter: _Outside(context.ft.scrim)),
            ),
          ],
        ),
      ),
    ),
  );
}

class _Outside extends CustomPainter {
  const _Outside(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
    Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Offset.zero & size),
    Paint()..color = color,
  );
  @override
  bool shouldRepaint(_Outside old) => old.color != color;
}
