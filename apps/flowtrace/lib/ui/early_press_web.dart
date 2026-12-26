import 'dart:js_interop';
import 'dart:ui' show Offset;

import 'package:web/web.dart' as web;

import 'early_press.dart';

void Function() listenEarly(void Function(EarlyPress) heard) {
  final stops = <void Function()>[];
  void on(String type, EarlyStep step) {
    final listener = (web.PointerEvent event) {
      if (!event.isPrimary || step == EarlyStep.down && event.button != 0) {
        return;
      }
      heard(
        EarlyPress(
          step,
          Offset(event.clientX.toDouble(), event.clientY.toDouble()),
          mouse: event.pointerType == 'mouse',
        ),
      );
    }.toJS;
    final options = web.AddEventListenerOptions(capture: true, passive: true);
    web.window.addEventListener(type, listener, options);
    stops.add(() => web.window.removeEventListener(type, listener, options));
  }

  on('pointerdown', EarlyStep.down);
  on('pointermove', EarlyStep.move);
  on('pointerup', EarlyStep.up);
  on('pointercancel', EarlyStep.up);
  return () {
    for (final stop in stops) {
      stop();
    }
  };
}
