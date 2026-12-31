import 'package:flutter/material.dart';
import 'slate_tokens.dart';

class SlateTypography {
  static const String sans = 'Inter';
  static const String mono = 'JetBrainsMono';

  // Box drawing, blocks, and math symbols use the bundled mono face. Android
  // supplies locale-specific CJK glyphs, joined scripts and color emoji.
  static const fallback = [
    mono, 'Noto Color Emoji', 'Noto Sans Symbols 2', 'Noto Sans Symbols',
    'Noto Naskh Arabic', 'Noto Sans Hebrew', 'Noto Sans Devanagari',
    'sans-serif', 'Noto Sans CJK SC', 'Noto Sans CJK JP', 'Noto Sans CJK KR',
  ];
  static const monoFallback = [sans, ...fallback];

  static TextStyle title(SlateColors c, {double size = 22}) => TextStyle(
        fontFamily: sans,
        fontFamilyFallback: fallback,
        fontSize: size,
        height: 1.25,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.025 * size,
        color: c.text,
      );

  static TextStyle section(SlateColors c) => TextStyle(
        fontFamily: mono,
        fontFamilyFallback: monoFallback,
        fontSize: 12,
        height: 16 / 12,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.85,
        color: c.text3,
      );

  static TextStyle body(SlateColors c, {FontWeight weight = FontWeight.w400}) =>
      TextStyle(
        fontFamily: sans,
        fontFamilyFallback: fallback,
        fontSize: 14,
        height: 20 / 14,
        fontWeight: weight,
        color: c.text,
      );

  static TextStyle body2(SlateColors c) => TextStyle(
        fontFamily: sans,
        fontFamilyFallback: fallback,
        fontSize: 13,
        height: 18 / 13,
        fontWeight: FontWeight.w400,
        color: c.text2,
      );

  static TextStyle data(SlateColors c,
          {double size = 12, Color? color, FontWeight weight = FontWeight.w400}) =>
      TextStyle(
        fontFamily: mono,
        fontFamilyFallback: monoFallback,
        fontSize: size < 11.5 ? 11.5 : size,
        height: 1.32,
        fontWeight: weight,
        fontFeatures: const [FontFeature.tabularFigures()],
        color: color ?? c.text3,
      );
}

class SlateTheme {
  static ThemeData build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final c = isDark ? SlateColors.dark : SlateColors.light;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: c.accent,
      onPrimary: c.onAccent,
      primaryContainer: Color.alphaBlend(c.accentTint, c.window),
      onPrimaryContainer: c.accentText,
      secondary: c.accent,
      onSecondary: c.onAccent,
      secondaryContainer: Color.alphaBlend(c.selected, c.window),
      onSecondaryContainer: c.text,
      error: c.failed,
      onError: c.onAccent,
      surface: c.window,
      onSurface: c.text,
      onSurfaceVariant: c.text2,
      surfaceContainerLowest: c.inset,
      surfaceContainerLow: c.sheet,
      surfaceContainer: c.raised,
      surfaceContainerHigh: c.menu,
      surfaceTint: Colors.transparent,
      outline: c.line,
      outlineVariant: c.lineSubtle,
      surfaceContainerHighest: c.raised,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: c.window,
      canvasColor: c.window,
      cardColor: c.raised,
      dividerColor: c.lineSubtle,
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: c.accentText),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: c.accentText,
        selectionColor: c.accent.withValues(alpha: 0.28),
        selectionHandleColor: c.accentText,
      ),
      splashFactory: InkRipple.splashFactory,
      splashColor: c.hover,
      highlightColor: c.active,
      fontFamily: SlateTypography.sans,
      fontFamilyFallback: SlateTypography.fallback,
      extensions: [c],
      appBarTheme: AppBarTheme(
        backgroundColor: c.window,
        foregroundColor: c.text,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: c.overlay,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: c.overlay,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: c.lineStrong),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: c.menu,
        contentTextStyle: SlateTypography.body(c),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: c.lineStrong),
        ),
      ),
    );
  }
}
