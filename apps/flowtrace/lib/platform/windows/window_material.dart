import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'windows_runtime_channel.dart';

/// Lets Windows 11 draw its window material (the tint of the desktop behind the
/// window) while [enabled]. [builder] learns whether it is really there; on
/// other systems, older Windows or with transparency effects off it is not.
class WindowMaterial extends StatefulWidget {
  const WindowMaterial({
    required this.enabled,
    required this.dark,
    required this.builder,
    super.key,
  });
  final bool enabled, dark;
  final Widget Function(BuildContext context, bool active) builder;
  @override
  State<WindowMaterial> createState() => _WindowMaterialState();
}

class _WindowMaterialState extends State<WindowMaterial> {
  bool _active = false, _asked = false;
  int _request = 0;

  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  @override
  void initState() {
    super.initState();
    _apply();
  }

  @override
  void didUpdateWidget(WindowMaterial old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled ||
        widget.enabled && old.dark != widget.dark) {
      _apply();
    }
  }

  Future<void> _apply() async {
    // A window that never used the material is left exactly as it was.
    if (!_supported || !widget.enabled && !_asked) return;
    _asked = true;
    final request = ++_request;
    // Paint paper again before the material goes away, never a black window.
    if (!widget.enabled && _active) {
      _active = false;
      await WidgetsBinding.instance.endOfFrame;
      if (request != _request) return;
    }
    var active = false;
    try {
      active =
          await windowsRuntimeChannel.invokeMethod<bool>('setMaterial', {
            'enabled': widget.enabled,
            'dark': widget.dark,
          }) ??
          false;
    } catch (_) {
      // An older runner has no such method.
    }
    if (mounted && request == _request && active != _active) {
      setState(() => _active = active);
    }
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _active && widget.enabled);
}
