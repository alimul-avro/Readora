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

  static ThemeData light({
    ReadoraPalette palette = ReadoraPalette.readora,
    bool contrast = false,
  }) => _theme(Brightness.light, palette, contrast: contrast);

  /// [black] is for OLED screens, where black pixels use no power.
  static ThemeData dark({
    ReadoraPalette palette = ReadoraPalette.readora,
    bool black = false,
    bool contrast = false,
  }) => _theme(Brightness.dark, palette, black: black, contrast: contrast);

  static ThemeData _theme(
    Brightness brightness,
    ReadoraPalette palette, {
    bool black = false,
    bool contrast = false,
  }) {
    final isDark = brightness == Brightness.dark;
    final tone = palette.tone(isDark);
    final activePrimary = contrast
        ? (isDark ? const Color(0xFF9CC2FF) : const Color(0xFF0B3BA8))
        : tone.primary;
    final white = activePrimary.computeLuminance() > .45 ? ink : Brand.white;
    final background = contrast || black && isDark
        ? (isDark ? const Color(0xFF000000) : Brand.white)
        : tone.background;
    final surface = contrast
        ? background
        : black && isDark
        ? Color.alphaBlend(const Color(0x8C000000), tone.surface)
        : tone.surface;
    final elevated = contrast
        ? (isDark ? const Color(0xFF101010) : Brand.white)
        : tone.elevated;
    final border = contrast
        ? (isDark ? const Color(0xFFBFC7D5) : const Color(0xFF3A4352))
        : tone.border;
    final text = contrast
        ? (isDark ? Brand.white : const Color(0xFF000000))
        : isDark
        ? darkTextPrimary
        : lightTextPrimary;
    final quiet = contrast
        ? (isDark ? const Color(0xFFE2E8F2) : const Color(0xFF20262F))
        : isDark
        ? darkTextSecondary
        : lightTextSecondary;
    Color wash(double strength) =>
        Color.alphaBlend(activePrimary.withValues(alpha: strength), surface);
    final activeAccent = isDark ? accentDark : accentLight;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: activePrimary,
      onPrimary: white,
      primaryContainer: wash(isDark ? .28 : .15),
      onPrimaryContainer: text,
      secondary: Color.lerp(activePrimary, neutral, .35)!,
      onSecondary: isDark ? ink : white,
      secondaryContainer: wash(isDark ? .14 : .09),
      onSecondaryContainer: text,
      tertiary: activeAccent,
      onTertiary: Brand.white,
      tertiaryContainer: isDark
          ? const Color(0xFF471615)
          : const Color(0xFFFFE4E2),
      onTertiaryContainer: isDark
          ? const Color(0xFFFFD8D6)
          : const Color(0xFF8B1611),
      error: activeAccent,
      onError: Brand.white,
      errorContainer: isDark
          ? const Color(0xFF471615)
          : const Color(0xFFFFE4E2),
      onErrorContainer: isDark
          ? const Color(0xFFFFD8D6)
          : const Color(0xFF8B1611),
      surface: surface,
      onSurface: text,
      surfaceContainerHighest: elevated,
      onSurfaceVariant: quiet,
      outline: border,
      outlineVariant: contrast ? border : Color.lerp(border, surface, .35)!,
      shadow: const Color(0xFF000000),
      scrim: const Color(0xFF000000),
      inverseSurface: isDark ? lightElevated : const Color(0xFF161E2B),
      onInverseSurface: isDark ? lightTextPrimary : Brand.white,
      inversePrimary: palette.tone(!isDark).primary,
    );

    final base = ThemeData(
      useMaterial3: true,
      brightness: brightness,
      fontFamily: uiFontFamily,
      fontFamilyFallback: uiFontFallback,
      colorScheme: scheme,
      scaffoldBackgroundColor: background,
      canvasColor: surface,
      dividerColor: border,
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
        backgroundColor: contrast
            ? surface
            : Color.lerp(surface, elevated, .6)!.withValues(alpha: .95),
        surfaceTintColor: Colors.transparent,
        elevation: 24,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(
            color: contrast
                ? border
                : isDark
                ? const Color(0x33FFFFFF)
                : const Color(0xCCFFFFFF),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: Color.lerp(surface, elevated, .5)!.withValues(alpha: .96),
        surfaceTintColor: Colors.transparent,
        elevation: 18,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(
            color: contrast
                ? border
                : isDark
                ? const Color(0x2EFFFFFF)
                : const Color(0xD9FFFFFF),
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
          color: elevated.withValues(alpha: .96),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: isDark ? const Color(0x38FFFFFF) : border),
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
        contentTextStyle: const TextStyle(color: Brand.white, fontSize: 13),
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
          borderSide: BorderSide(color: border),
        ),
        hintStyle: TextStyle(color: quiet),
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

/// The colors of a theme in light or dark mode.
class PaletteTone {
  const PaletteTone({
    required this.primary,
    required this.background,
    required this.surface,
    required this.elevated,
    required this.border,
  });

  final Color primary;
  final Color background;
  final Color surface;
  final Color elevated;
  final Color border;
}

/// The color themes. Each works in light and in dark mode.
enum ReadoraPalette {
  readora(
    'Readora blue',
    PaletteTone(
      primary: Brand.primaryLight,
      background: Brand.lightBackground,
      surface: Brand.lightSurface,
      elevated: Brand.lightElevated,
      border: Brand.lightBorder,
    ),
    PaletteTone(
      primary: Brand.primaryDark,
      background: Brand.darkBackground,
      surface: Brand.darkSurface,
      elevated: Brand.darkElevated,
      border: Brand.darkBorder,
    ),
  ),
  paper(
    'Warm paper',
    PaletteTone(
      primary: Color(0xFF9A5B1E),
      background: Color(0xFFF1E8D8),
      surface: Color(0xFFFBF5E9),
      elevated: Color(0xFFFFFCF5),
      border: Color(0xFFE3D5BD),
    ),
    PaletteTone(
      primary: Color(0xFFE0A45C),
      background: Color(0xFF14100B),
      surface: Color(0xFF1F1912),
      elevated: Color(0xFF2A2219),
      border: Color(0xFF3E3325),
    ),
  ),
  forest(
    'Forest',
    PaletteTone(
      primary: Color(0xFF1F7A4A),
      background: Color(0xFFE6EFE8),
      surface: Color(0xFFF5FAF6),
      elevated: Color(0xFFFFFFFF),
      border: Color(0xFFCFE0D4),
    ),
    PaletteTone(
      primary: Color(0xFF5CC48A),
      background: Color(0xFF08100C),
      surface: Color(0xFF111B15),
      elevated: Color(0xFF18261E),
      border: Color(0xFF27392E),
    ),
  ),
  ocean(
    'Ocean',
    PaletteTone(
      primary: Color(0xFF0B7285),
      background: Color(0xFFE3EFF2),
      surface: Color(0xFFF3FAFB),
      elevated: Color(0xFFFFFFFF),
      border: Color(0xFFC9DFE4),
    ),
    PaletteTone(
      primary: Color(0xFF4FC3D9),
      background: Color(0xFF061014),
      surface: Color(0xFF0E1B21),
      elevated: Color(0xFF15272F),
      border: Color(0xFF233B45),
    ),
  ),
  lavender(
    'Lavender',
    PaletteTone(
      primary: Color(0xFF6D4AC8),
      background: Color(0xFFEDE9F6),
      surface: Color(0xFFF9F7FE),
      elevated: Color(0xFFFFFFFF),
      border: Color(0xFFDCD4EE),
    ),
    PaletteTone(
      primary: Color(0xFFA48BF2),
      background: Color(0xFF0D0A15),
      surface: Color(0xFF171225),
      elevated: Color(0xFF211A34),
      border: Color(0xFF342A4D),
    ),
  ),
  rose(
    'Rose',
    PaletteTone(
      primary: Color(0xFFB8326B),
      background: Color(0xFFF6E9EE),
      surface: Color(0xFFFDF6F9),
      elevated: Color(0xFFFFFFFF),
      border: Color(0xFFEBD3DD),
    ),
    PaletteTone(
      primary: Color(0xFFF0769F),
      background: Color(0xFF130A0E),
      surface: Color(0xFF201218),
      elevated: Color(0xFF2C1A22),
      border: Color(0xFF432833),
    ),
  ),
  sunset(
    'Sunset',
    PaletteTone(
      primary: Color(0xFFC2481C),
      background: Color(0xFFF7EAE3),
      surface: Color(0xFFFEF7F3),
      elevated: Color(0xFFFFFFFF),
      border: Color(0xFFEDD5C9),
    ),
    PaletteTone(
      primary: Color(0xFFFF8A5C),
      background: Color(0xFF140B07),
      surface: Color(0xFF21140E),
      elevated: Color(0xFF2E1D15),
      border: Color(0xFF462D21),
    ),
  ),
  nord(
    'Nord',
    PaletteTone(
      primary: Color(0xFF4C6A96),
      background: Color(0xFFE5E9F0),
      surface: Color(0xFFF2F4F8),
      elevated: Color(0xFFFFFFFF),
      border: Color(0xFFD0D7E3),
    ),
    PaletteTone(
      primary: Color(0xFF88C0D0),
      background: Color(0xFF242933),
      surface: Color(0xFF2E3440),
      elevated: Color(0xFF3B4252),
      border: Color(0xFF4C566A),
    ),
  ),
  solarized(
    'Solarized',
    PaletteTone(
      primary: Color(0xFF1F78B4),
      background: Color(0xFFEEE8D5),
      surface: Color(0xFFFDF6E3),
      elevated: Color(0xFFFFFDF5),
      border: Color(0xFFDDD6C1),
    ),
    PaletteTone(
      primary: Color(0xFF4AA3DF),
      background: Color(0xFF00212B),
      surface: Color(0xFF002B36),
      elevated: Color(0xFF073642),
      border: Color(0xFF1D4B57),
    ),
  ),
  graphite(
    'Graphite',
    PaletteTone(
      primary: Color(0xFF4A5568),
      background: Color(0xFFECEDEF),
      surface: Color(0xFFF8F8F9),
      elevated: Color(0xFFFFFFFF),
      border: Color(0xFFD8DADF),
    ),
    PaletteTone(
      primary: Color(0xFFB4BCC9),
      background: Color(0xFF0B0B0C),
      surface: Color(0xFF161618),
      elevated: Color(0xFF202023),
      border: Color(0xFF333338),
    ),
  );

  const ReadoraPalette(this.label, this._light, this._dark);
  final String label;
  final PaletteTone _light;
  final PaletteTone _dark;

  PaletteTone tone(bool dark) => dark ? _dark : _light;

  static ReadoraPalette fromName(String? name) =>
      values.asNameMap()[name] ?? readora;
}
