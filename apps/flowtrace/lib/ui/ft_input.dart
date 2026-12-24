import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'flow_tokens.dart';
import 'ft_controls.dart';
import 'ft_feedback.dart';

/// 备注输入框：默认一行，随内容长到五行，再多就在框内滚动。
/// 回车换行，Ctrl+回车（或 ⌘+回车）触发 [onSubmit]。
class FtNoteField extends StatelessWidget {
  const FtNoteField({
    required this.controller,
    this.fieldKey,
    this.focusNode,
    this.hint,
    this.label,
    this.maxLength = 2000,
    this.onSubmit,
    super.key,
  });
  final TextEditingController controller;

  /// 加在内部 `TextField` 上的 key，供测试和自动化使用。
  final Key? fieldKey;
  final FocusNode? focusNode;
  final String? hint, label;
  final int maxLength;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      key: fieldKey,
      controller: controller,
      focusNode: focusNode,
      minLines: 1,
      maxLines: 5,
      maxLength: maxLength,
      keyboardType: TextInputType.multiline,
      textInputAction: TextInputAction.newline,
      decoration: InputDecoration(
        hintText: hint,
        labelText: label,
        counterText: '',
      ),
    );
    if (onSubmit == null) return field;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true):
            onSubmit!,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): onSubmit!,
        const SingleActivator(LogicalKeyboardKey.numpadEnter, control: true):
            onSubmit!,
      },
      child: field,
    );
  }
}

/// 标签胶囊：颜色圆点 + 名称。已选时加底色和“×”；[create] 是虚线感的“新建”。
class FtTagChip extends StatelessWidget {
  const FtTagChip(
    this.label, {
    required this.onTap,
    this.color,
    this.selected = false,
    this.create = false,
    this.note,
    super.key,
  });
  final String label;

  /// 用户给标签选的颜色（`#RRGGBB`）；为 null 时不显示圆点。
  final String? color;
  final bool selected;

  /// “＋标签”“新建「出差」”。
  final bool create;

  /// 名称后的浅色说明，例如“恢复并使用”。
  final String? note;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(FlowRadius.pill),
        onTap: onTap,
        child: AnimatedContainer(
          duration: FlowMotion.of(context, FlowMotion.fast),
          constraints: const BoxConstraints(minHeight: 32),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? t.surface2 : null,
            border: Border.all(
              color: selected
                  ? t.ink2
                  : create
                  ? t.lineStrong
                  : t.line,
            ),
            borderRadius: BorderRadius.circular(FlowRadius.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (create) ...[
                Icon(Icons.add_rounded, size: 15, color: t.ink2),
                const SizedBox(width: 4),
              ] else if (color != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: FtColorSwatch.parse(color) ?? t.accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: FlowText.caption.copyWith(
                    color: create ? t.ink2 : t.ink,
                    fontWeight: selected ? FontWeight.w600 : null,
                  ),
                ),
              ),
              if (note != null) ...[
                const SizedBox(width: 6),
                Text(note!, style: FlowText.tag.copyWith(color: t.ink2)),
              ],
              if (selected) ...[
                const SizedBox(width: 4),
                Icon(Icons.close_rounded, size: 14, color: t.ink2),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 搜索条件：点文字改回普通搜索词，点“×”去掉。
class FtConditionChip extends StatelessWidget {
  const FtConditionChip(
    this.label, {
    required this.onRemove,
    this.onTap,
    this.hint,
    super.key,
  });
  final String label;

  /// 用户原来输入的词，例如条件写出具体日期时的“上个月”。
  final String? hint;
  final VoidCallback? onTap;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final text = Text.rich(
      TextSpan(
        text: label,
        children: [
          if (hint != null)
            TextSpan(
              text: '  $hint',
              style: TextStyle(color: Color.lerp(t.ground, t.ink, .35)),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: FlowText.caption.copyWith(
        color: t.ground,
        fontFeatures: FlowText.tabular,
      ),
    );
    return Material(
      color: t.ink,
      borderRadius: BorderRadius.circular(FlowRadius.pill),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: InkWell(
              onTap: onTap,
              child: Tooltip(
                message: onTap == null ? '' : '改回普通文字',
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
                  child: text,
                ),
              ),
            ),
          ),
          InkWell(
            onTap: onRemove,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 9, 10, 9),
              child: Icon(
                Icons.close_rounded,
                size: 14,
                color: t.ground,
                semanticLabel: '去掉条件 $label',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 只读的一项内容加“复制”：地址、密钥。内容完整显示，可以选中。
class FtCopyField extends StatelessWidget {
  const FtCopyField({required this.label, required this.value, super.key});
  final String label, value;

  Future<void> _copy(BuildContext context) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (context.mounted) showFtToast(context, '已复制$label');
    } catch (_) {
      if (context.mounted) showFtToast(context, '没能复制，请选中文字后手动复制。');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: FlowSpace.x3),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: FlowText.label.copyWith(color: t.ink2)),
                const SizedBox(height: FlowSpace.x1),
                SelectableText(
                  value,
                  style: FlowText.body.copyWith(
                    color: t.ink,
                    fontFeatures: FlowText.tabular,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: FlowSpace.x3),
          FtButton.quiet(
            '复制',
            icon: Icons.copy_rounded,
            onPressed: () => _copy(context),
          ),
        ],
      ),
    );
  }
}
