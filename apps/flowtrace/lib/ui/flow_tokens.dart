import 'dart:ui' show FontFeature, lerpDouble;

import 'package:flutter/material.dart';

/// 「纸面账页」设计令牌。页面代码只从这里取颜色、字号、间距、圆角和时长。
///
/// 读取方式：`final t = context.ft;` 然后用 `t.ink`、`t.line` 等。
/// 不要在 `lib/features/` 里写 `Color(0x…)`、`Colors.xxx` 或裸 `fontSize:`，
/// `test/ui/ui_guardrails_test.dart` 会拦住新增的写法。
@immutable
final class FlowTokens extends ThemeExtension<FlowTokens> {
  const FlowTokens({
    required this.ground,
    required this.surface,
    required this.surface2,
    required this.line,
    required this.lineStrong,
    required this.ink,
    required this.ink2,
    required this.ink3,
    required this.accent,
    required this.onAccent,
    required this.income,
    required this.danger,
    required this.scrim,
    required this.shadow,
  });

  /// 页面底色（暖纸，不用纯白）。
  final Color ground;

  /// 浮层、弹层、键盘的底色。
  final Color surface;

  /// 字标底、分段控件底、按下态、浅按钮。
  final Color surface2;

  /// 1px 细线。
  final Color line;

  /// 虚线框、拖动条等更明显的线。
  final Color lineStrong;

  /// 主文字、支出金额、柱子。
  final Color ink;

  /// 次要文字、标签、刻度（对比度 ≥ 4.5）。
  final Color ink2;

  /// 只作装饰：箭头、占位符、未来日期。不要用来写需要读的信息。
  final Color ink3;

  /// 唯一强调色：主按钮、当前位置、焦点框、今天。
  final Color accent;
  final Color onAccent;

  /// 收入金额与收入字标。
  final Color income;

  /// 删除、撤销、超预算、错误。
  final Color danger;
  final Color scrim;
  final List<BoxShadow> shadow;

  static const light = FlowTokens(
    ground: Color(0xFFF4F3EF),
    surface: Color(0xFFFBFAF8),
    surface2: Color(0xFFEBEAE5),
    line: Color(0xFFE1DFD8),
    lineStrong: Color(0xFFCFCCC3),
    ink: Color(0xFF1C1C1A),
    ink2: Color(0xFF6B6A64),
    ink3: Color(0xFF85837A),
    accent: Color(0xFF2A66E8),
    onAccent: Color(0xFFFFFFFF),
    income: Color(0xFF217555),
    danger: Color(0xFFC2412D),
    scrim: Color(0x521C1C1A),
    shadow: [
      BoxShadow(
        color: Color(0x241C1C1A),
        blurRadius: 48,
        offset: Offset(0, 18),
      ),
      BoxShadow(color: Color(0x0F1C1C1A), blurRadius: 6, offset: Offset(0, 2)),
    ],
  );

  static const dark = FlowTokens(
    ground: Color(0xFF141413),
    surface: Color(0xFF1D1D1B),
    surface2: Color(0xFF272724),
    line: Color(0xFF2F2E2B),
    lineStrong: Color(0xFF3D3C38),
    ink: Color(0xFFEDECE7),
    ink2: Color(0xFFA19F97),
    ink3: Color(0xFF6F6D66),
    accent: Color(0xFF7AA3FF),
    onAccent: Color(0xFF0F1524),
    income: Color(0xFF5CC596),
    danger: Color(0xFFF07A63),
    scrim: Color(0x8C000000),
    shadow: [
      BoxShadow(
        color: Color(0x80000000),
        blurRadius: 48,
        offset: Offset(0, 18),
      ),
    ],
  );

  /// 带透明度的强调色浅底（标签、横幅、新行高亮）。
  Color accentWash([double amount = .12]) =>
      Color.alphaBlend(accent.withValues(alpha: amount), ground);

  Color incomeWash([double amount = .14]) =>
      Color.alphaBlend(income.withValues(alpha: amount), ground);

  Color dangerWash([double amount = .14]) =>
      Color.alphaBlend(danger.withValues(alpha: amount), ground);

  @override
  FlowTokens copyWith({Color? accent, Color? onAccent}) => FlowTokens(
    ground: ground,
    surface: surface,
    surface2: surface2,
    line: line,
    lineStrong: lineStrong,
    ink: ink,
    ink2: ink2,
    ink3: ink3,
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    income: income,
    danger: danger,
    scrim: scrim,
    shadow: shadow,
  );

  @override
  FlowTokens lerp(FlowTokens? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return FlowTokens(
      ground: c(ground, other.ground),
      surface: c(surface, other.surface),
      surface2: c(surface2, other.surface2),
      line: c(line, other.line),
      lineStrong: c(lineStrong, other.lineStrong),
      ink: c(ink, other.ink),
      ink2: c(ink2, other.ink2),
      ink3: c(ink3, other.ink3),
      accent: c(accent, other.accent),
      onAccent: c(onAccent, other.onAccent),
      income: c(income, other.income),
      danger: c(danger, other.danger),
      scrim: c(scrim, other.scrim),
      shadow: t < .5 ? shadow : other.shadow,
    );
  }
}

/// 间距：以 4 为基数。页面左右边距用 [FlowSpace.page]（按宽度自动切换）。
abstract final class FlowSpace {
  static const double x1 = 4;
  static const double x2 = 8;
  static const double x3 = 12;
  static const double x4 = 16;
  static const double x5 = 20;
  static const double x6 = 24;
  static const double x7 = 28;
  static const double x8 = 32;
  static const double x12 = 48;

  /// 页面左右边距：手机 20，桌面 32。
  static double page(BuildContext context) =>
      FlowLayout.isWide(context) ? x8 : x5;
}

/// 圆角：列表和页面区块不加圆角，只有控件和浮层有。
abstract final class FlowRadius {
  static const double segment = 8;
  static const double glyph = 10;
  static const double control = 12;
  static const double fab = 16;
  static const double dialog = 18;
  static const double sheet = 20;
  static const pill = 999.0;
}

/// 动效时长与缓动。只用来表达因果，系统“减少动态效果”时自动变成 0。
abstract final class FlowMotion {
  static const fast = Duration(milliseconds: 140);
  static const base = Duration(milliseconds: 220);
  static const sheet = Duration(milliseconds: 320);
  static const flash = Duration(milliseconds: 900);
  static const grow = Duration(milliseconds: 700);
  static const Curve ease = Cubic(.2, .8, .2, 1);

  static Duration of(BuildContext context, Duration value) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true
      ? Duration.zero
      : value;
}

/// 断点：按应用宽度，不按设备类型。
abstract final class FlowLayout {
  static const double wide = 880;
  static const double sidebar = 232;
  static const double aside = 340;
  static const double readable = 720;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wide;
}

/// 字体规范。数字和拉丁字母用 Manrope，中文回落到 Noto Sans SC。
abstract final class FlowText {
  static const family = 'Manrope';
  static const fallback = ['NotoSansCJKSC'];
  static const tabular = [FontFeature.tabularFigures()];

  static TextStyle _s(double size, FontWeight weight, {double? height}) =>
      TextStyle(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: size,
        fontWeight: weight,
        height: height,
      );

  /// 每页唯一主数字。桌面用 [heroWide]。
  static final hero = _s(
    44,
    FontWeight.w600,
    height: 1.05,
  ).copyWith(letterSpacing: -1.1);
  static final heroWide = _s(
    52,
    FontWeight.w600,
    height: 1.05,
  ).copyWith(letterSpacing: -1.3);
  static final heroSmall = _s(
    34,
    FontWeight.w600,
    height: 1.1,
  ).copyWith(letterSpacing: -.8);

  /// 记一笔的金额。
  static final entry = _s(
    46,
    FontWeight.w600,
    height: 1.1,
  ).copyWith(letterSpacing: -1.1);

  /// 引导标题（导入步骤、空状态）。
  static final lead = _s(26, FontWeight.w600, height: 1.3);
  static final leadSmall = _s(22, FontWeight.w600, height: 1.35);

  /// 顶栏标题。桌面用 [titleWide]。
  static final title = _s(17, FontWeight.w600);
  static final titleWide = _s(22, FontWeight.w600);

  /// 较大的标题（个人资料名、头像字）。
  static final titleLarge = _s(19, FontWeight.w600);

  /// 小节标题。
  static final section = _s(15, FontWeight.w600);

  /// 正文、列表行标题。
  static final body = _s(15, FontWeight.w400, height: 1.45);
  static final bodyStrong = _s(15, FontWeight.w500, height: 1.45);

  /// 列表右侧金额（等宽数字）。
  static final amount = _s(
    15.5,
    FontWeight.w500,
  ).copyWith(fontFeatures: tabular);

  /// 稍小的正文（侧栏导航、排行名称、日历日期）。
  static final bodySmall = _s(14, FontWeight.w400, height: 1.4);

  /// 次要文字（备注 · 账户、说明）。
  static final caption = _s(13, FontWeight.w400, height: 1.45);
  static final captionSmall = _s(12.5, FontWeight.w400, height: 1.4);

  /// 标签（“12月支出”“将导入”），字距略开。
  static final label = _s(12, FontWeight.w400).copyWith(letterSpacing: .7);

  /// 最小字号（日历格里的金额、图表刻度）。
  static final micro = _s(10, FontWeight.w400, height: 1.3);

  /// 小标签（“同名”“将新建”“退款”）。
  static final tag = _s(11, FontWeight.w500, height: 1.6);

  /// 键盘按键。
  static final key = _s(21, FontWeight.w500);

  static TextStyle lerpSize(TextStyle a, TextStyle b, double t) =>
      a.copyWith(fontSize: lerpDouble(a.fontSize, b.fontSize, t));
}

extension FlowTokensContext on BuildContext {
  /// 当前主题的设计令牌。
  FlowTokens get ft =>
      Theme.of(this).extension<FlowTokens>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? FlowTokens.dark
          : FlowTokens.light);
}
