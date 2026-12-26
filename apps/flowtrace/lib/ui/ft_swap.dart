import 'package:flutter/material.dart';

import 'flow_tokens.dart';

/// 换内容时旧的先淡下去，再换成新的亮起来，例如换分类后的账单列表。
///
/// [id] 不变时 [child] 直接更新，不重播。换的那一刻调用 [onSwap]，滚回顶部之类
/// 的事放在这里做。
class FtSwap extends StatefulWidget {
  const FtSwap({required this.id, required this.child, this.onSwap, super.key})
    : _sliver = false;

  /// [child] 是一段可滚动的内容（sliver）。
  const FtSwap.sliver({
    required this.id,
    required this.child,
    this.onSwap,
    super.key,
  }) : _sliver = true;
  final bool _sliver;
  final Object? id;
  final Widget child;
  final VoidCallback? onSwap;

  @override
  State<FtSwap> createState() => _FtSwapState();
}

class _FtSwapState extends State<FtSwap> with SingleTickerProviderStateMixin {
  /// Never quite empty: a white gap in between would look like a flash.
  static const _low = .22;

  late final AnimationController _shown;

  /// The content that is on its way out.
  Widget? _old;
  int _run = 0;

  @override
  void initState() {
    super.initState();
    _shown = AnimationController(
      vsync: this,
      value: 1,
      duration: FlowMotion.base,
      reverseDuration: FlowMotion.leave,
    );
  }

  @override
  void didUpdateWidget(FtSwap old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id || _old != null) return;
    _old = old.child;
    final run = ++_run;
    if (MediaQuery.disableAnimationsOf(context)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _swap(run));
    } else {
      _shown.reverse().whenComplete(() => _swap(run));
    }
  }

  void _swap(int run) {
    if (!mounted || run != _run || _old == null) return;
    widget.onSwap?.call();
    setState(() => _old = null);
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown.value = 1;
    } else {
      _shown.forward();
    }
  }

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _shown,
    child: _old ?? widget.child,
    builder: (context, child) {
      final at = _old != null
          ? _shown.value
          : FlowMotion.ease.transform(_shown.value);
      final shown = _low + (1 - _low) * at;
      return widget._sliver
          ? SliverOpacity(opacity: shown, sliver: child)
          : Opacity(opacity: shown, child: child);
    },
  );
}
