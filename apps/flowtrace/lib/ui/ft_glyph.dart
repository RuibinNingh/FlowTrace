import 'package:flutter/material.dart';

import 'flow_tokens.dart';

enum FtGlyphTone { neutral, income, accent, pending }

enum FtGlyphSize {
  small(28, 8, 13),
  medium(36, 10, 15),
  large(48, 14, 20);

  const FtGlyphSize(this.side, this.radius, this.font);
  final double side, radius, font;
}

/// 字标：用分类名的一个字代替图标（“餐”“交”“薪”）。
///
/// - 支出：`surface2` 底 + `ink` 字。
/// - 收入：`income` 浅底 + `income` 字。
/// - 选中：强调色底（[FtGlyphTone.accent]）。
/// - 将新建：虚线框（[FtGlyphTone.pending]）。
///
/// 也可以传 [icon] 显示图标（转账、账户等没有字的场景）。
class FtGlyph extends StatelessWidget {
  const FtGlyph(
    this.text, {
    this.icon,
    this.tone = FtGlyphTone.neutral,
    this.size = FtGlyphSize.medium,
    super.key,
  });

  /// 从分类名或自定义字标取一个字。
  factory FtGlyph.of(
    String name, {
    String? glyph,
    FtGlyphTone tone = FtGlyphTone.neutral,
    FtGlyphSize size = FtGlyphSize.medium,
    Key? key,
  }) => FtGlyph(glyphFor(name, glyph), tone: tone, size: size, key: key);

  final String text;
  final IconData? icon;
  final FtGlyphTone tone;
  final FtGlyphSize size;

  /// 自定义字标优先，否则取名称第一个字符；空名称用“·”。
  static String glyphFor(String name, [String? glyph]) {
    final custom = glyph?.trim();
    if (custom != null && custom.isNotEmpty) {
      return String.fromCharCodes(custom.runes.take(1));
    }
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '·';
    return String.fromCharCodes(trimmed.runes.take(1));
  }

  @override
  Widget build(BuildContext context) {
    final t = context.ft;
    final (background, foreground) = switch (tone) {
      FtGlyphTone.neutral => (t.surface2, t.ink),
      FtGlyphTone.income => (t.incomeWash(), t.income),
      FtGlyphTone.accent => (t.accent, t.onAccent),
      FtGlyphTone.pending => (const Color(0x00000000), t.ink2),
    };
    return AnimatedContainer(
      duration: FlowMotion.of(context, FlowMotion.fast),
      width: size.side,
      height: size.side,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(size.radius),
        border: tone == FtGlyphTone.pending
            ? Border.all(color: t.lineStrong, width: 1.5)
            : null,
      ),
      child: icon != null
          ? Icon(icon, size: size.font + 3, color: foreground)
          : Text(
              text,
              style: FlowText.body.copyWith(
                fontSize: size.font,
                height: 1,
                fontWeight: FontWeight.w500,
                color: foreground,
              ),
            ),
    );
  }
}
