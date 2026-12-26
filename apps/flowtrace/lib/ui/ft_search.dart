import 'package:flutter/material.dart';

import 'flow_tokens.dart';
import 'ft_controls.dart';
import 'ft_glass.dart';

/// 顶部蓝里的搜索框。放在 `FtTopPage.bar` 里。
class FtSearchField extends StatelessWidget {
  const FtSearchField({
    required this.controller,
    required this.hint,
    this.onChanged,
    this.onDone,
    this.onClear,
    this.fieldKey,
    super.key,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String>? onChanged;
  final VoidCallback? onDone, onClear;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final glass = context.glass != FtGlassMode.off;
    final style = FlowText.bill.copyWith(color: t.onTop);
    const shape = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(FlowRadius.pill)),
    );
    final edge = shape.copyWith(
      borderSide: glass
          ? BorderSide(color: t.onTop.withValues(alpha: .3))
          : BorderSide.none,
    );
    return TextSelectionTheme(
      data: TextSelectionThemeData(
        cursorColor: t.onTop,
        selectionColor: t.onTop.withValues(alpha: .35),
        selectionHandleColor: t.onTop,
      ),
      child: ValueListenableBuilder(
        valueListenable: controller,
        builder: (context, value, _) => TextField(
          key: fieldKey,
          controller: controller,
          textInputAction: TextInputAction.search,
          style: style,
          cursorColor: t.onTop,
          onChanged: onChanged,
          onEditingComplete: onDone,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: t.onTop.withValues(alpha: .17),
            hintText: hint,
            hintStyle: style.copyWith(color: t.onTop2),
            contentPadding: const EdgeInsets.symmetric(vertical: 9),
            prefixIcon: Icon(Icons.search_rounded, size: 21, color: t.onTop2),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 44,
              minHeight: 40,
            ),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(
                    tooltip: '清空',
                    onPressed: onClear,
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
            suffixIconConstraints: const BoxConstraints(
              minWidth: 40,
              minHeight: 40,
            ),
            border: edge,
            enabledBorder: edge,
            focusedBorder: shape.copyWith(
              borderSide: BorderSide(color: t.onTop.withValues(alpha: .75)),
            ),
          ),
        ),
      ),
    );
  }
}

/// 选了几笔以后浮在底部的一条：选了多少，能拿它们做什么。
///
/// 放在 `FtTopPage.bottom` 里。
class FtSelectionBar extends StatelessWidget {
  const FtSelectionBar({
    required this.label,
    required this.actions,
    required this.onClear,
    super.key,
  });
  final String label;

  /// 通常是几个 [FtButton]。
  final List<Widget> actions;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return SafeArea(
      top: false,
      child: Align(
        heightFactor: 1,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 640),
          margin: const EdgeInsets.fromLTRB(12, 0, 12, FlowSpace.x3),
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(FlowRadius.tile + 8),
            border: Border.all(color: t.line),
            boxShadow: t.shadow,
          ),
          padding: const EdgeInsets.fromLTRB(16, 6, 8, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: FlowText.bodyStrong.copyWith(color: t.ink),
                    ),
                  ),
                  FtTextAction('不选了', onPressed: onClear),
                ],
              ),
              const SizedBox(height: FlowSpace.x1),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (i, action) in actions.indexed) ...[
                      if (i > 0) const SizedBox(width: FlowSpace.x2),
                      action,
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
