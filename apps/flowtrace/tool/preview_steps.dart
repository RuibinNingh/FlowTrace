import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';

/// Plays a few input steps inside the preview, so that a desktop check never
/// has to take over the real mouse. Positions are logical pixels.
///
/// `tap:x:y` `right:x:y` `wheel:x:y:dy` `drag:x:y:x2:y2` `wait:ms`
/// `bench:x:y` scrolls back and forth for a while and reports frame times.
Future<void> playSteps(String steps, void Function(String) report) async {
  var pointer = 900;
  void send(PointerEvent event) =>
      GestureBinding.instance.handlePointerEvent(event);
  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  Future<void> press(Offset from, Offset to, int buttons) async {
    final id = ++pointer;
    const kind = PointerDeviceKind.mouse;
    send(PointerAddedEvent(pointer: id, position: from, kind: kind));
    send(
      PointerDownEvent(
        pointer: id,
        position: from,
        kind: kind,
        buttons: buttons,
      ),
    );
    await wait(60);
    const parts = 20;
    for (var i = 1; from != to && i <= parts; i++) {
      final at = Offset.lerp(from, to, i / parts)!;
      send(
        PointerMoveEvent(
          pointer: id,
          position: at,
          delta: (to - from) / parts.toDouble(),
          kind: kind,
          buttons: buttons,
        ),
      );
      await wait(16);
    }
    send(PointerUpEvent(pointer: id, position: to, kind: kind));
    send(PointerRemovedEvent(pointer: id, position: to, kind: kind));
  }

  for (final step in steps.split(',')) {
    final parts = step.split(':');
    double n(int i) => double.parse(parts[i]);
    switch (parts.first) {
      case 'wait':
        await wait(n(1).round());
      case 'tap':
        await press(Offset(n(1), n(2)), Offset(n(1), n(2)), kPrimaryButton);
      case 'right':
        await press(Offset(n(1), n(2)), Offset(n(1), n(2)), kSecondaryButton);
      case 'drag':
        await press(Offset(n(1), n(2)), Offset(n(3), n(4)), kPrimaryButton);
      case 'wheel':
        send(
          PointerScrollEvent(
            position: Offset(n(1), n(2)),
            scrollDelta: Offset(0, n(3)),
          ),
        );
        await wait(400);
      case 'bench':
        final build = <int>[], raster = <int>[];
        void timed(List<FrameTiming> all) {
          for (final frame in all) {
            build.add(frame.buildDuration.inMicroseconds);
            raster.add(frame.rasterDuration.inMicroseconds);
          }
        }
        SchedulerBinding.instance.addTimingsCallback(timed);
        for (var i = 0; i < 360; i++) {
          send(
            PointerScrollEvent(
              position: Offset(n(1), n(2)),
              scrollDelta: Offset(0, (i ~/ 60).isEven ? 12 : -12),
            ),
          );
          await SchedulerBinding.instance.endOfFrame;
        }
        await wait(1200);
        SchedulerBinding.instance.removeTimingsCallback(timed);
        report(
          'bench ${_summary('build', build)} ${_summary('raster', raster)}',
        );
    }
  }
  report('steps done');
}

String _summary(String name, List<int> times) {
  if (times.isEmpty) return '$name none';
  times.sort();
  String at(double p) =>
      (times[((times.length - 1) * p).round()] / 1000).toStringAsFixed(1);
  final late = times.where((t) => t > 16700).length;
  return '$name n=${times.length} p50=${at(.5)}ms p90=${at(.9)}ms '
      'p99=${at(.99)}ms over16.7=$late';
}
