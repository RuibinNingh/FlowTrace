import 'package:flutter/material.dart';

import '../ui/flow_tokens.dart';
import '../ui/ft_glass.dart';

/// 由 [FlowTokens] 生成 Material 主题。
///
/// 这里给所有常用 Material 控件都配好了流迹样式，所以页面里直接用
/// `FilledButton`、`TextField`、`ListTile`、`AlertDialog` 等也会自动符合设计。
/// 新页面优先用 `lib/ui/` 里的组件；只有组件库没有覆盖的情况才直接用 Material 控件。
abstract final class AppTheme {
  static ThemeData dark() => build(FlowTokens.dark, Brightness.dark);
  static ThemeData light() => build(FlowTokens.light, Brightness.light);

  static ThemeData build(FlowTokens t, Brightness brightness) {
    // Material puts text straight on these; the light tones of the dark theme
    // need dark text.
    final onTone = brightness == Brightness.dark ? t.ground : t.onAccent;
    final colors = ColorScheme(
      brightness: brightness,
      primary: t.accent,
      onPrimary: onTone,
      primaryContainer: t.accentWash(.16),
      onPrimaryContainer: t.ink,
      secondary: t.ink,
      onSecondary: t.ground,
      secondaryContainer: t.surface2,
      onSecondaryContainer: t.ink,
      tertiary: t.income,
      onTertiary: onTone,
      error: t.danger,
      onError: onTone,
      errorContainer: t.dangerWash(),
      onErrorContainer: t.danger,
      surface: t.ground,
      onSurface: t.ink,
      onSurfaceVariant: t.ink2,
      surfaceContainerLowest: t.ground,
      surfaceContainerLow: t.surface,
      surfaceContainer: t.surface,
      surfaceContainerHigh: t.surface,
      surfaceContainerHighest: t.surface2,
      outline: t.lineStrong,
      outlineVariant: t.line,
      shadow: const Color(0xFF000000),
      scrim: t.scrim,
      inverseSurface: t.ink,
      onInverseSurface: t.ground,
      inversePrimary: t.accent,
      surfaceTint: const Color(0x00000000),
    );
    TextStyle s(TextStyle base, [Color? color]) =>
        base.copyWith(color: color ?? t.ink);
    final text = TextTheme(
      displayLarge: s(FlowText.heroWide),
      displayMedium: s(FlowText.hero),
      displaySmall: s(FlowText.heroSmall),
      headlineLarge: s(FlowText.lead),
      headlineMedium: s(FlowText.lead),
      headlineSmall: s(FlowText.leadSmall),
      titleLarge: s(FlowText.title.copyWith(fontSize: 19)),
      titleMedium: s(FlowText.section.copyWith(fontSize: 16)),
      titleSmall: s(FlowText.section),
      bodyLarge: s(FlowText.body),
      bodyMedium: s(FlowText.body.copyWith(fontSize: 14)),
      bodySmall: s(FlowText.caption, t.ink2),
      labelLarge: s(FlowText.bodyStrong),
      labelMedium: s(FlowText.label, t.ink2),
      labelSmall: s(FlowText.tag, t.ink2),
    );
    final control = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(FlowRadius.control),
    );
    final buttonText = FlowText.body.copyWith(fontWeight: FontWeight.w600);
    const pill = StadiumBorder();
    WidgetStateProperty<Color?> overlay(Color base) =>
        WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.pressed)
              ? base.withValues(alpha: .12)
              : states.contains(WidgetState.hovered) ||
                    states.contains(WidgetState.focused)
              ? base.withValues(alpha: .06)
              : null,
        );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colors,
      extensions: [t],
      fontFamily: FlowText.family,
      fontFamilyFallback: FlowText.fallback,
      textTheme: text,
      scaffoldBackgroundColor: t.ground,
      canvasColor: t.ground,
      splashFactory: InkRipple.splashFactory,
      visualDensity: VisualDensity.standard,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FtGlassTransitions(
            FadeForwardsPageTransitionsBuilder(),
          ),
          TargetPlatform.windows: FtGlassTransitions(
            FadeForwardsPageTransitionsBuilder(),
          ),
          TargetPlatform.linux: FtGlassTransitions(
            FadeForwardsPageTransitionsBuilder(),
          ),
          TargetPlatform.macOS: FtGlassTransitions(
            CupertinoPageTransitionsBuilder(),
          ),
          TargetPlatform.iOS: FtGlassTransitions(
            CupertinoPageTransitionsBuilder(),
          ),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: t.top,
        foregroundColor: t.onTop,
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: s(FlowText.title, t.onTop),
        iconTheme: IconThemeData(color: t.onTop, size: 22),
      ),
      iconTheme: IconThemeData(color: t.ink, size: 22),
      dividerTheme: DividerThemeData(color: t.line, thickness: 1, space: 1),
      cardTheme: CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: t.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FlowRadius.control),
          side: BorderSide(color: t.line),
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: t.ink2,
        textColor: t.ink,
        titleTextStyle: s(FlowText.body),
        subtitleTextStyle: s(FlowText.captionSmall, t.ink2),
        selectedColor: t.ink,
        selectedTileColor: t.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FlowRadius.segment + 1),
        ),
        minVerticalPadding: 10,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.surface2,
        hintStyle: s(FlowText.body, t.ink3),
        labelStyle: s(FlowText.body, t.ink2),
        floatingLabelStyle: s(FlowText.caption, t.ink2),
        helperStyle: s(FlowText.captionSmall, t.ink2),
        errorStyle: s(FlowText.captionSmall, t.danger),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: FlowSpace.x4,
          vertical: FlowSpace.x3,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FlowRadius.control),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FlowRadius.control),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FlowRadius.control),
          borderSide: BorderSide(color: t.accent, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(FlowRadius.control),
          borderSide: BorderSide(color: t.danger),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 22),
          ),
          shape: const WidgetStatePropertyAll(pill),
          elevation: const WidgetStatePropertyAll(0),
          textStyle: WidgetStatePropertyAll(buttonText),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? t.fill.withValues(alpha: .4)
                : t.fill,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled)
                ? t.onAccent.withValues(alpha: .8)
                : t.onAccent,
          ),
          overlayColor: overlay(t.onAccent),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
          shape: WidgetStatePropertyAll(control),
          elevation: const WidgetStatePropertyAll(0),
          textStyle: WidgetStatePropertyAll(buttonText),
          backgroundColor: WidgetStatePropertyAll(t.surface2),
          foregroundColor: WidgetStatePropertyAll(t.ink),
          overlayColor: overlay(t.ink),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, 40)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 18),
          ),
          shape: const WidgetStatePropertyAll(pill),
          textStyle: WidgetStatePropertyAll(buttonText),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.disabled) ? t.ink3 : t.picked,
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled) ? t.cell : t.pick,
          ),
          side: const WidgetStatePropertyAll(BorderSide.none),
          overlayColor: overlay(t.accent),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(40, 40)),
          shape: const WidgetStatePropertyAll(pill),
          textStyle: WidgetStatePropertyAll(buttonText),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.disabled) ? t.ink3 : t.accent,
          ),
          overlayColor: overlay(t.accent),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.disabled) ? t.ink3 : t.ink,
          ),
          overlayColor: overlay(t.ink),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: t.fill,
        foregroundColor: t.onAccent,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FlowRadius.fab),
        ),
        extendedTextStyle: buttonText,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStatePropertyAll(FlowText.caption),
          side: WidgetStatePropertyAll(BorderSide(color: t.line)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(FlowRadius.control - 2),
            ),
          ),
          backgroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? t.ink : t.ground,
          ),
          foregroundColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? t.ground : t.ink2,
          ),
          iconColor: WidgetStateProperty.resolveWith(
            (states) =>
                states.contains(WidgetState.selected) ? t.ground : t.ink2,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: t.ground,
        selectedColor: t.ink,
        disabledColor: t.surface2,
        checkmarkColor: t.ground,
        labelStyle: s(FlowText.caption, t.ink2),
        secondaryLabelStyle: s(FlowText.caption, t.ground),
        side: BorderSide(color: t.line),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? t.onAccent : t.ink2,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? t.fill : t.surface2,
        ),
        trackOutlineColor: WidgetStatePropertyAll(t.line),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? t.fill : null,
        ),
        checkColor: WidgetStatePropertyAll(t.onAccent),
        side: BorderSide(color: t.lineStrong, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? t.accent : t.lineStrong,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: t.accent,
        linearTrackColor: t.line,
        circularTrackColor: const Color(0x00000000),
        linearMinHeight: 3,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: t.ink,
        unselectedLabelColor: t.ink2,
        labelStyle: s(FlowText.section),
        unselectedLabelStyle: s(FlowText.body),
        indicatorColor: t.accent,
        dividerColor: t.line,
        indicatorSize: TabBarIndicatorSize.label,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: t.ground,
        indicatorColor: t.surface2,
        elevation: 0,
        surfaceTintColor: const Color(0x00000000),
        labelTextStyle: WidgetStatePropertyAll(s(FlowText.captionSmall)),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: t.ground,
        surfaceTintColor: const Color(0x00000000),
        shape: const RoundedRectangleBorder(),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.surface,
        modalBackgroundColor: t.surface,
        surfaceTintColor: const Color(0x00000000),
        showDragHandle: true,
        dragHandleColor: t.lineStrong,
        dragHandleSize: const Size(36, 4),
        modalBarrierColor: t.scrim,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(FlowRadius.sheet),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: t.surface,
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        barrierColor: t.scrim,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FlowRadius.dialog),
        ),
        titleTextStyle: s(FlowText.title.copyWith(fontSize: 18)),
        contentTextStyle: s(FlowText.body.copyWith(fontSize: 14), t.ink2),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: t.surface,
        surfaceTintColor: const Color(0x00000000),
        elevation: 8,
        shadowColor: const Color(0x33000000),
        textStyle: s(FlowText.body.copyWith(fontSize: 14)),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FlowRadius.control + 2),
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(t.surface),
          surfaceTintColor: const WidgetStatePropertyAll(Color(0x00000000)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(FlowRadius.control + 2),
            ),
          ),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: s(FlowText.body),
        menuStyle: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(t.surface),
          surfaceTintColor: const WidgetStatePropertyAll(Color(0x00000000)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: t.ink,
        contentTextStyle: s(
          FlowText.caption.copyWith(fontSize: 13.5),
          t.ground,
        ),
        actionTextColor: t.ground,
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FlowRadius.control + 2),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: t.ink,
          borderRadius: BorderRadius.circular(FlowRadius.segment),
        ),
        textStyle: s(FlowText.captionSmall, t.ground),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        iconColor: t.ink3,
        collapsedIconColor: t.ink3,
        textColor: t.ink,
        collapsedTextColor: t.ink,
        shape: const Border(),
        collapsedShape: const Border(),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: t.surface,
        surfaceTintColor: const Color(0x00000000),
        headerBackgroundColor: t.surface,
        headerForegroundColor: t.ink,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FlowRadius.dialog),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(t.lineStrong),
        thickness: const WidgetStatePropertyAll(4),
        radius: const Radius.circular(2),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: t.accent,
        selectionColor: t.accent.withValues(alpha: .25),
        selectionHandleColor: t.accent,
      ),
    );
  }
}
