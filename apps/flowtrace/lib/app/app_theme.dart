import 'package:flutter/material.dart';

abstract final class AppTheme {
  static ThemeData dark() => _build(Brightness.dark);
  static ThemeData light() => _build(Brightness.light);

  static ThemeData _build(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    final colors = ColorScheme.fromSeed(
      seedColor: const Color(0xFF3574D6),
      brightness: brightness,
      primary: dark ? const Color(0xFF9EC3FF) : const Color(0xFF2864BE),
      surface: dark ? const Color(0xFF182230) : Colors.white,
    );
    return ThemeData(
      useMaterial3: true,
      fontFamilyFallback: const ['NotoSansCJKSC'],
      colorScheme: colors,
      scaffoldBackgroundColor: dark
          ? const Color(0xFF101722)
          : const Color(0xFFF3F6FA),
      appBarTheme: AppBarTheme(
        backgroundColor: dark
            ? const Color(0xFF101722)
            : const Color(0xFFF3F6FA),
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: colors.onSurface,
          fontSize: 20,
          fontWeight: FontWeight.w600,
          fontFamilyFallback: const ['NotoSansCJKSC'],
        ),
      ),
      cardTheme: CardThemeData(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: .45)),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.outlineVariant.withValues(alpha: .5),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        selectedTileColor: colors.primaryContainer.withValues(alpha: .55),
        selectedColor: colors.primary,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        elevation: 2,
      ),
    );
  }
}
