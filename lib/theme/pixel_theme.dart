import 'package:flutter/material.dart';

/// Semantic color and typography tokens for EduQuest's 16-bit Cozy Classroom RPG
/// theme, supporting both Daylight Scroll (light) and Dungeon Night (dark).
@immutable
class PixelThemeTokens extends ThemeExtension<PixelThemeTokens> {
  const PixelThemeTokens({
    required this.canvas,
    required this.surface,
    required this.surfaceAlt,
    required this.ink,
    required this.mutedInk,
    required this.border,
    required this.shadow,
    required this.primary,
    required this.onPrimary,
    required this.gold,
    required this.onGold,
    required this.success,
    required this.danger,
    required this.flame,
    required this.isDark,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceAlt;
  final Color ink;
  final Color mutedInk;
  final Color border;
  final Color shadow;
  final Color primary;
  final Color onPrimary;
  final Color gold;
  final Color onGold;
  final Color success;
  final Color danger;
  final Color flame;
  final bool isDark;

  static const daylight = PixelThemeTokens(
    canvas: Color(0xFFF6F1DF),
    surface: Color(0xFFFFFDF5),
    surfaceAlt: Color(0xFFEDE6CE),
    ink: Color(0xFF1E1B2E),
    mutedInk: Color(0xFF5A5570),
    border: Color(0xFF1E1B2E),
    shadow: Color(0xFF1E1B2E),
    primary: Color(0xFF3B4CCA),
    onPrimary: Color(0xFFFFFFFF),
    gold: Color(0xFFF2B705),
    onGold: Color(0xFF1E1B2E),
    success: Color(0xFF2D9B59),
    danger: Color(0xFFD64545),
    flame: Color(0xFFEA6A20),
    isDark: false,
  );

  static const dungeon = PixelThemeTokens(
    canvas: Color(0xFF121212),
    surface: Color(0xFF222222),
    surfaceAlt: Color(0xFF2C2C2C),
    ink: Color(0xFFE0E0E0),
    mutedInk: Color(0xFFA0A0A0),
    border: Color(0xFF3E3E3E),
    shadow: Color(0xFF000000),
    primary: Color(0xFF2673DD),
    onPrimary: Color(0xFFFFFFFF),
    gold: Color(0xFFD9A814),
    onGold: Color(0xFF121212),
    success: Color(0xFF309053),
    danger: Color(0xFFD1434B),
    flame: Color(0xFFE66E3E),
    isDark: true,
  );

  @override
  PixelThemeTokens copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceAlt,
    Color? ink,
    Color? mutedInk,
    Color? border,
    Color? shadow,
    Color? primary,
    Color? onPrimary,
    Color? gold,
    Color? onGold,
    Color? success,
    Color? danger,
    Color? flame,
    bool? isDark,
  }) {
    return PixelThemeTokens(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      ink: ink ?? this.ink,
      mutedInk: mutedInk ?? this.mutedInk,
      border: border ?? this.border,
      shadow: shadow ?? this.shadow,
      primary: primary ?? this.primary,
      onPrimary: onPrimary ?? this.onPrimary,
      gold: gold ?? this.gold,
      onGold: onGold ?? this.onGold,
      success: success ?? this.success,
      danger: danger ?? this.danger,
      flame: flame ?? this.flame,
      isDark: isDark ?? this.isDark,
    );
  }

  @override
  PixelThemeTokens lerp(ThemeExtension<PixelThemeTokens>? other, double t) {
    if (other is! PixelThemeTokens) return this;
    return PixelThemeTokens(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      mutedInk: Color.lerp(mutedInk, other.mutedInk, t)!,
      border: Color.lerp(border, other.border, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      primary: Color.lerp(primary, other.primary, t)!,
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
      onGold: Color.lerp(onGold, other.onGold, t)!,
      success: Color.lerp(success, other.success, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      flame: Color.lerp(flame, other.flame, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

extension PixelThemeContext on BuildContext {
  PixelThemeTokens get pixel =>
      Theme.of(this).extension<PixelThemeTokens>() ?? PixelThemeTokens.daylight;
}

class PixelTheme {
  static const String displayFont = 'Silkscreen';
  static const String bodyFont = 'PlusJakartaSans';

  static TextStyle displayStyle(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w400,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: displayFont,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
      letterSpacing: letterSpacing,
    );
  }

  static TextStyle bodyStyle(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w500,
    double? height,
  }) {
    return TextStyle(
      fontFamily: bodyFont,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
    );
  }

  static ThemeData light() => _build(PixelThemeTokens.daylight, Brightness.light);

  static ThemeData dark() => _build(PixelThemeTokens.dungeon, Brightness.dark);

  static ThemeData _build(PixelThemeTokens tokens, Brightness brightness) {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: tokens.primary,
      brightness: brightness,
      primary: tokens.primary,
      onPrimary: tokens.onPrimary,
      secondary: tokens.gold,
      onSecondary: tokens.onGold,
      surface: tokens.surface,
      onSurface: tokens.ink,
      error: tokens.danger,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: baseScheme,
      scaffoldBackgroundColor: tokens.canvas,
      fontFamily: bodyFont,
      extensions: [tokens],
      textTheme: TextTheme(
        headlineMedium: displayStyle(22, color: tokens.ink),
        titleLarge: displayStyle(18, color: tokens.ink),
        titleMedium: bodyStyle(16, color: tokens.ink, weight: FontWeight.w700),
        bodyLarge: bodyStyle(16, color: tokens.ink, height: 1.45),
        bodyMedium: bodyStyle(14, color: tokens.ink, height: 1.4),
        bodySmall: bodyStyle(12, color: tokens.mutedInk),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: tokens.isDark ? const Color(0xFF1E1E1E) : tokens.primary,
        foregroundColor: tokens.onPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: displayStyle(18, color: tokens.onPrimary),
        shape: Border(bottom: BorderSide(color: tokens.border, width: 2)),
      ),
      dividerTheme: DividerThemeData(color: tokens.border.withValues(alpha: 0.35), thickness: 2),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: tokens.surface,
        labelStyle: bodyStyle(14, color: tokens.mutedInk),
        hintStyle: bodyStyle(14, color: tokens.mutedInk),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: tokens.border, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: tokens.primary, width: 3),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: tokens.danger, width: 2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: tokens.danger, width: 3),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: tokens.surface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: displayStyle(16, color: tokens.ink, weight: FontWeight.w700),
        contentTextStyle: bodyStyle(14, color: tokens.ink, height: 1.45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: tokens.border, width: 2),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.zero)),
          foregroundColor: WidgetStatePropertyAll(tokens.primary),
          textStyle: WidgetStatePropertyAll(displayStyle(12, weight: FontWeight.w700)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: tokens.ink,
        contentTextStyle: bodyStyle(14, color: tokens.surface),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.zero,
          side: BorderSide(color: tokens.gold, width: 2),
        ),
        behavior: SnackBarBehavior.floating,
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: tokens.primary,
        unselectedLabelColor: tokens.mutedInk,
        labelStyle: displayStyle(13),
        unselectedLabelStyle: displayStyle(13),
        indicatorColor: tokens.primary,
        indicatorSize: TabBarIndicatorSize.tab,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          textStyle: WidgetStatePropertyAll(displayStyle(12, weight: FontWeight.w700)),
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.zero)),
          side: WidgetStatePropertyAll(BorderSide(color: tokens.border, width: 2)),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return tokens.primary;
            return tokens.surfaceAlt;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return tokens.onPrimary;
            return tokens.ink;
          }),
        ),
      ),
    );
  }
}
