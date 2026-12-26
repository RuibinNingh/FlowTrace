import 'dart:math' as math;
import 'dart:ui' show FontFeature, lerpDouble;

import 'package:flutter/material.dart';

/// 流迹设计令牌（v2「轻重」）。页面代码只从这里取颜色、字号、间距、圆角和时长。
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
    required this.fill,
    required this.onAccent,
    required this.top,
    required this.onTop,
    required this.onTop2,
    required this.topLine,
    required this.topFaint,
    required this.income,
    required this.danger,
    required this.scrim,
    required this.shadow,
  });

  /// 页面底色。
  final Color ground;

  /// 浮层、弹层、键盘的底色。
  final Color surface;

  /// 字标底、分段控件底、按下态、浅按钮。
  final Color surface2;

  /// 1px 细线。
  final Color line;

  /// 虚线框、拖动条等更明显的线。
  final Color lineStrong;

  /// 主文字、支出金额。
  final Color ink;

  /// 次要文字、标签、刻度（对比度 ≥ 4.5）。
  final Color ink2;

  /// 只作装饰：箭头、占位符、未来日期。不要用来写需要读的信息。
  final Color ink3;

  /// 唯一强调色，写成字或画成线时用：选中的文字、焦点框、今天。
  final Color accent;

  /// 强调色作底：主按钮、开关、记一笔。上面的字用 [onAccent]。
  final Color fill;
  final Color onAccent;

  /// 流水页顶部那块蓝，以及它上面的字、细线和上个月的线。
  final Color top, onTop, onTop2, topLine, topFaint;

  /// 收入金额与收入字标。
  final Color income;

  /// 删除、撤销、超预算、错误。
  final Color danger;
  final Color scrim;
  final List<BoxShadow> shadow;

  static const light = FlowTokens(
    ground: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    surface2: Color(0xFFF0F3F8),
    line: Color(0xFFE4E8EE),
    lineStrong: Color(0xFFC9D0DB),
    ink: Color(0xFF10151D),
    ink2: Color(0xFF59616E),
    ink3: Color(0xFF858E9B),
    accent: Color(0xFF0B5CF0),
    fill: Color(0xFF0B5CF0),
    onAccent: Color(0xFFFFFFFF),
    top: Color(0xFF0B5CF0),
    onTop: Color(0xFFFFFFFF),
    onTop2: Color(0xFFDFE9FF),
    topLine: Color(0x57FFFFFF),
    topFaint: Color(0x8CFFFFFF),
    income: Color(0xFF0A7552),
    danger: Color(0xFFC8321F),
    scrim: Color(0x5210151D),
    shadow: [
      BoxShadow(
        color: Color(0x24101C36),
        blurRadius: 48,
        offset: Offset(0, 18),
      ),
      BoxShadow(color: Color(0x0F101C36), blurRadius: 6, offset: Offset(0, 2)),
    ],
  );

  static const dark = FlowTokens(
    ground: Color(0xFF0F1217),
    surface: Color(0xFF1B212B),
    surface2: Color(0xFF252C37),
    line: Color(0xFF242A33),
    lineStrong: Color(0xFF434C5A),
    ink: Color(0xFFE9EDF3),
    ink2: Color(0xFF9AA3B1),
    ink3: Color(0xFF6B7482),
    accent: Color(0xFF7EA6FF),
    fill: Color(0xFF2C67EA),
    onAccent: Color(0xFFFFFFFF),
    top: Color(0xFF12337F),
    onTop: Color(0xFFFFFFFF),
    onTop2: Color(0xFFC3D3F7),
    topLine: Color(0x42FFFFFF),
    topFaint: Color(0x6BFFFFFF),
    income: Color(0xFF4CC596),
    danger: Color(0xFFFF8069),
    scrim: Color(0x99000000),
    shadow: [
      BoxShadow(
        color: Color(0x80000000),
        blurRadius: 48,
        offset: Offset(0, 18),
      ),
    ],
  );

  /// 顶部的图上超出预算的那一段。
  static const overBand = Color(0xFFFFB3A6);

  /// 二维码的纸和墨，深色下也一样，不然相机认不出来。
  static const qrPaper = Color(0xFFFFFFFF), qrInk = Color(0xFF101318);

  /// 表单格子的底：比页面深一点点，放在玻璃上也成立。
  Color get cell => ink.withValues(alpha: .06);

  /// 选中的小类、标签的底。
  Color get pick => accent.withValues(alpha: .15);

  /// 玻璃和浅蓝底上选中的字：比强调色再深（深色主题里再浅）一档才看得清。
  Color get picked => Color.lerp(accent, ink, .34)!;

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
    fill: fill,
    onAccent: onAccent ?? this.onAccent,
    top: top,
    onTop: onTop,
    onTop2: onTop2,
    topLine: topLine,
    topFaint: topFaint,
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
      fill: c(fill, other.fill),
      top: c(top, other.top),
      onTop: c(onTop, other.onTop),
      onTop2: c(onTop2, other.onTop2),
      topLine: c(topLine, other.topLine),
      topFaint: c(topFaint, other.topFaint),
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
  /// 账单左边日期那一栏。
  static const double dayColumn = 52;
  static const double x1 = 4;
  static const double x2 = 8;
  static const double x3 = 12;
  static const double x4 = 16;
  static const double x5 = 20;
  static const double x6 = 24;
  static const double x7 = 28;
  static const double x8 = 32;
  static const double x12 = 48;

  /// 页面左右边距：手机 20，桌面 40；放在 [FlowSide] 里时由它决定。
  static double page(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FlowSide>()?.side ??
      (FlowLayout.isWide(context) ? wide : x5);
  static const double wide = 40;
}

/// 给里面的内容换一个左右边距。页框用它让顶部和正文对齐，分栏用它把边距
/// 归零，里面的组件照常写 [FlowSpace.page]。
class FlowSide extends InheritedWidget {
  const FlowSide(this.side, {required super.child, super.key});
  final double side;
  @override
  bool updateShouldNotify(FlowSide old) => side != old.side;
}

/// 圆角：列表和页面区块不加圆角，只有控件和浮层有。
abstract final class FlowRadius {
  static const double segment = 8;
  static const double glyph = 10;
  static const double control = 12;
  static const double fab = 16;

  /// 首选项那样的小块、展开的板。
  static const double tile = 16;

  /// 顶部那条带子的两端。
  static const double band = 14;
  static const double dialog = 18;
  static const double sheet = 20;

  /// 桌面上浮着的记一笔。
  static const double plate = 26;
  static const pill = 999.0;
}

/// 动效时长与缓动。只用来表达因果，系统“减少动态效果”时自动变成 0。
abstract final class FlowMotion {
  static const fast = Duration(milliseconds: 140);
  static const base = Duration(milliseconds: 220);

  /// 旧内容退场，比进场快。
  static const leave = Duration(milliseconds: 90);

  /// 顶部的数字和走势线一起变到新的数。
  static const turn = Duration(milliseconds: 380);
  static const sheet = Duration(milliseconds: 320);
  static const flash = Duration(milliseconds: 900);
  static const grow = Duration(milliseconds: 700);
  static const Curve ease = Cubic(.2, .8, .2, 1);

  /// 水滴停下来时轻轻过一点再回来。
  static const Curve settle = Cubic(.3, 1.25, .4, 1);

  static Duration of(BuildContext context, Duration value) =>
      MediaQuery.maybeDisableAnimationsOf(context) == true
      ? Duration.zero
      : value;
}

/// 测试版液态玻璃的参数。只由 `lib/ui/ft_glass*.dart` 使用。
///
/// 底色浓度按最不利的背景（浅色主题压在墨色上，深色主题压在浅字上）取值，
/// 玻璃上的字仍能看清。
@immutable
final class FlowGlass {
  const FlowGlass({
    required this.tint,
    required this.tintDark,
    this.soften = 5,
    this.bend = 24,
    this.band = 28,
    this.spread = .03,
    this.saturation = 1.5,
    this.solid = false,
  });

  /// 纸色底的浓度。
  final double tint, tintDark;

  /// 中间部分的模糊；0 表示不模糊，整块都折射（导航水滴）。
  final double soften;
  final double bend, band, spread, saturation;

  /// 用墨色作底（轻提示）。
  final bool solid;

  static const nav = FlowGlass(
    tint: .6,
    tintDark: .66,
    bend: 16,
    spread: .015,
    saturation: 1.4,
  );
  static const menu = FlowGlass(tint: .66, tintDark: .72, soften: 7);
  static const sheet = FlowGlass(tint: .8, tintDark: .84, soften: 14);
  static const toast = FlowGlass(
    tint: .78,
    tintDark: .78,
    soften: 12,
    solid: true,
  );
  static const lens = FlowGlass(
    tint: 0,
    tintDark: 0,
    soften: 0,
    band: 58,
    spread: .045,
    saturation: 1.3,
  );

  /// 选项行上的水滴：折射只到字的外侧，按住时下面那一项仍然好读。
  static const slide = FlowGlass(
    tint: 0,
    tintDark: 0,
    soften: 0,
    band: 34,
    spread: .045,
    saturation: 1.3,
  );

  /// 导航选中项下面那块底：先垫一层纸色，选中的彩色文字才压得住背后的内容。
  static Color patch(FlowTokens t, double lift) =>
      t.surface.withValues(alpha: .62 * (1 - lift));

  /// 导航选中项的文字：比强调色深一些。
  static Color selected(FlowTokens t) => t.picked;

  static const double navHeight = 60;
  static const double navSide = 14;
  static const double navBottom = 24;
  static const double sheetSide = 8;
  static const double sheetRadius = 34;

  static Color shine(Brightness brightness) =>
      Color.fromRGBO(255, 255, 255, brightness == Brightness.dark ? .42 : .95);
  static Color shineEnd(Brightness brightness) =>
      Color.fromRGBO(255, 255, 255, brightness == Brightness.dark ? .2 : .7);
  static Color shadow(Brightness brightness) => brightness == Brightness.dark
      ? const Color(0x66000000)
      : const Color(0x33101C36);
}

/// 断点：按应用宽度，不按设备类型。
abstract final class FlowLayout {
  static const double wide = 880;

  /// 桌面顶部导航的高度。
  static const double shell = 64;

  /// 流水按上、中、下旬分三栏所需的宽度。
  static const double thirds = 1100;

  /// 桌面上记一笔那张表的宽度。
  static const double form = 676;
  static const double aside = 340;
  static const double readable = 720;

  /// 很宽的屏幕上，一页最多铺这么宽。
  static const double page = 1360;

  /// 分栏之间的空。
  static const double gap = 64;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= wide;
}

/// 花得越多，笔画越重：账单的标题和金额按这笔的大小选字重。
abstract final class FlowHeft {
  /// 0–1：8 元以下为 0，1600 元以上为 1，中间按对数走。[yuan] 是主单位金额。
  static double of(double yuan) => yuan <= 0
      ? 0
      : ((math.log(yuan) / math.ln10 - .9) / 2.3).clamp(0, 1).toDouble();

  static FontWeight title(double yuan) =>
      _steps[(of(yuan) * 2.4).round().clamp(0, 2)];
  static FontWeight amount(double yuan) => _steps[(of(yuan) * 3).round()];
  static const _steps = [
    FontWeight.w400,
    FontWeight.w500,
    FontWeight.w600,
    FontWeight.w700,
  ];
}

/// 字体规范。数字和拉丁字母用 Barlow，中文回落到 Noto Sans SC（400 / 500 / 600）。
abstract final class FlowText {
  static const family = 'Barlow';

  /// 中等和加粗的中文只收常用字，少见的字回落到完整的常规体。
  static const fallback = ['NotoSansCJKSC', 'NotoSansCJKSCFull'];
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

  /// 蓝底上的大数字；字号由放它的地方给。
  static final figure = _s(
    50,
    FontWeight.w600,
    height: 1,
  ).copyWith(letterSpacing: -.6, fontFeatures: tabular);

  /// 大数字前面的“花了”。
  static final titleTop = _s(17, FontWeight.w500);

  /// 账单行的标题、金额和日期栏的几号。字重按金额另给。
  static final bill = _s(16, FontWeight.w400, height: 1.3);
  static final figureRow = _s(
    18,
    FontWeight.w400,
    height: 1.2,
  ).copyWith(fontFeatures: tabular);
  static final day = _s(
    21,
    FontWeight.w600,
    height: 1,
  ).copyWith(fontFeatures: tabular);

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
  static final key = _s(26, FontWeight.w500);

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
