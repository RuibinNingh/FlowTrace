import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'early_press_stub.dart'
    if (dart.library.js_interop) 'early_press_web.dart';

enum EarlyStep { down, move, up }

/// A press as the browser reports it.
@immutable
final class EarlyPress {
  const EarlyPress(this.step, this.at, {required this.mouse});
  final EarlyStep step;
  final Offset at;
  final bool mouse;
}

/// 浏览器里，Flutter 为了配合读屏，会把按钮上的按下事件扣住约 0.2 秒，看它是不是
/// 一次点击。水滴要马上动，所以直接听浏览器的；只用来动画，选中仍走原来的路径。
///
/// 其他平台没有这个延迟，这里什么也不做。
mixin EarlyPressListener<T extends StatefulWidget> on State<T> {
  void Function()? _stop;
  bool _mine = false;

  void onEarlyPress(EarlyPress press);

  @override
  void initState() {
    super.initState();
    _stop = listenEarly(_heard);
  }

  @override
  void dispose() {
    _stop?.call();
    super.dispose();
  }

  void _heard(EarlyPress press) {
    if (!mounted) return;
    if (press.step == EarlyStep.down) _mine = _reaches(press.at);
    if (!_mine) return;
    if (press.step == EarlyStep.up) _mine = false;
    onEarlyPress(press);
  }

  /// Whether a press there would arrive here: not covered by a sheet, a menu
  /// or another page.
  bool _reaches(Offset at) {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    if (!(Offset.zero & box.size).contains(box.globalToLocal(at))) return false;
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(result, at, View.of(context).viewId);
    for (final entry in result.path) {
      RenderObject? target = switch (entry.target) {
        final RenderObject object => object,
        _ => null,
      };
      while (target != null) {
        if (identical(target, box)) return true;
        target = target.parent;
      }
      // Only what is on top counts.
      if (entry.target is RenderObject) return false;
    }
    return false;
  }
}
