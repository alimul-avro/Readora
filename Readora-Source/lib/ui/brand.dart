import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Readora **Concept A — Lumina Fold** + Apple Liquid Glass brand tokens and
/// Light/Dark themes for Windows and Android.
abstract final class Brand {
  // Approved Liquid Glass & Lumina Fold palette.
  static const Color primaryLight = Color(0xFF2563EB);
  static const Color primaryDark = Color(0xFF4F8BFF);
  static const Color primary = primaryLight;
  static const Color primaryDeep = Color(0xFF1A43A8);
  static const Color secondary = Color(0xFF60A5FA);

  static const Color accentLight = Color(0xFFFF3B30);
  static const Color accentDark = Color(0xFFFF453A);
  static const Color accent = accentLight;

  static const Color ink = Color(0xFF10151C);
  static const Color neutral = Color(0xFF9BA6B8);
  static const Color white = Color(0xFFFFFFFF);

  // Light theme surfaces (cool alabaster canvas behind unblurred sharp PDFs).
  static const Color lightBackground = Color(0xFFE9EEF5);
  static const Color lightSurface = Color(0xFFF7FAFE);
  static const Color lightElevated = Color(0xFFFFFFFF);
  static const Color lightBorder = Color(0xFFD5DFEE);
  static const Color lightTextPrimary = Color(0xFF10151C);
  static const Color lightTextSecondary = Color(0xFF5A6577);

  // Dark theme surfaces (obsidian slate canvas behind unblurred sharp PDFs).
  static const Color darkBackground = Color(0xFF090C12);
  static const Color darkSurface = Color(0xFF121823);
  static const Color darkElevated = Color(0xFF192231);
  static const Color darkBorder = Color(0xFF283446);
  static const Color darkTextPrimary = Color(0xFFF4F7FC);
  static const Color darkTextSecondary = Color(0xFF9BA6B8);

  // Semantic states.
  static const Color success = Color(0xFF22C55E);
  static const Color warning = Color(0xFFEAB308);
  static const Color error = accentLight;
  static const Color focus = primaryLight;

  /// Platform-appropriate UI font family: Segoe UI Variable on Windows,
  /// Roboto on Android.
  static String? get uiFontFamily =>
      Platform.isWindows ? 'Segoe UI Variable' : null;

  static List<String> get uiFontFallback => Platform.isWindows
      ? const ['Segoe UI', 'Roboto', 'sans-serif']
      : const ['Roboto', 'sans-serif'];

  static ThemeData light() => _theme(Brightness.light);
  static ThemeData dark() => _theme(Brightness.dark);

  static ThemeData _theme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final activePrimary = isDark ? primaryDark : primaryLight;
    final activeAccent = isDark ? accentDark : accentLight;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: activePrimary,
      onPrimary: white,
      primaryContainer: isDark
          ? const Color(0xFF1B335F)
          : const Color(0xFFDCE8FF),
      onPrimaryContainer: isDark
          ? const Color(0xFFE5EEFF)
          : const Color(0xFF12327E),
      secondary: secondary,
      onSecondary: isDark ? ink : white,
      secondaryContainer: isDark
          ? const Color(0xFF1B273A)
          : const Color(0xFFE5EEFB),
      onSecondaryContainer: isDark
          ? const Color(0xFFD8E4FA)
          : const Color(0xFF193C8E),
      tertiary: activeAccent,
      onTertiary: white,
      tertiaryContainer: isDark
          ? const Color(0xFF471615)
          : const Color(0xFFFFE4E2),
      onTertiaryContainer: isDark
          ? const Color(0xFFFFD8D6)
          : const Color(0xFF8B1611),
      error: activeAccent,
      onError: white,
      errorContainer: isDark
          ? const Color(0xFF471615)
          : const Color(0xFFFFE4E2),
      onErrorContainer: isDark
          ? const Color(0xFFFFD8D6)
          : const Color(0xFF8B1611),
      surface: isDark ? darkSurface : lightSurface,
      onSurface: isDark ? darkTextPrimary : lightTextPrimary,
      surfaceContainerHighest: isDark ? darkElevated : lightElevated,
      onSurfaceVariant: isDark ? darkTextSecondary : lightTextSecondary,
      outline: isDark ? darkBorder : lightBorder,
      outlineVariant: isDark
          ? const Color(0xFF212B3B)
          : const Color(0xFFE1E8F2),
      shadow: const Color(0xFF000000),
      scrim: const Color(0xFF000000),
      inverseSurface: isDark ? lightElevated : const Color(0xFF161E2B),
      onInverseSurface: isDark ? lightTextPrimary : white,
      inversePrimary: isDark ? primaryLight : primaryDark,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: uiFontFamily,
      fontFamilyFallback: uiFontFallback,
      colorScheme: scheme,
      scaffoldBackgroundColor: isDark ? darkBackground : lightBackground,
      canvasColor: isDark ? darkSurface : lightSurface,
      dividerColor: isDark ? darkBorder : lightBorder,
      splashColor: activePrimary.withValues(alpha: .14),
      highlightColor: activePrimary.withValues(alpha: .08),
    );

    return base.copyWith(
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark
            ? const Color(0xE817202E)
            : const Color(0xF2FAFCFF),
        surfaceTintColor: Colors.transparent,
        elevation: 24,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: isDark ? const Color(0x33FFFFFF) : const Color(0xCCFFFFFF),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: isDark ? const Color(0xEB151E2C) : const Color(0xF5F8FBFF),
        surfaceTintColor: Colors.transparent,
        elevation: 18,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: isDark ? const Color(0x2EFFFFFF) : const Color(0xD9FFFFFF),
          ),
        ),
        textStyle: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
          color: scheme.onSurface,
        ),
      ),
      tooltipTheme: TooltipThemeData(
        waitDuration: const Duration(milliseconds: 420),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xEB182232) : const Color(0xF2FFFFFF),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isDark ? const Color(0x38FFFFFF) : const Color(0xCCDAE3F0),
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
              blurRadius: 14,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        textStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: scheme.onSurface,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark
            ? const Color(0xF01A2434)
            : const Color(0xF0151E2C),
        contentTextStyle: const TextStyle(color: white, fontSize: 13),
        actionTextColor: const Color(0xFF93C5FD),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0x2EFFFFFF)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        focusedBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: activePrimary, width: 2),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(color: isDark ? darkBorder : lightBorder),
        ),
        hintStyle: TextStyle(
          color: isDark ? darkTextSecondary : lightTextSecondary,
        ),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: activePrimary,
        selectionColor: activePrimary.withValues(alpha: .28),
        selectionHandleColor: activePrimary,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: activePrimary),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? activePrimary : null,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected) ? white : null,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? activePrimary : null,
        ),
      ),
    );
  }
}
