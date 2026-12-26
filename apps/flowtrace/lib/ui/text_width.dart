import 'package:flutter/widgets.dart';

/// [span] 单行写出来有多宽，字体和缩放同 [Text]。
double textWidth(BuildContext context, InlineSpan span, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      style: DefaultTextStyle.of(context).style.merge(style),
      children: [span],
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    locale: Localizations.maybeLocaleOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
