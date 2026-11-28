import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Both apps share one look; [doctor] is kept for the few places that
/// still differ.
ThemeData buildNavidTheme({bool doctor = false}) {
  const scheme = ColorScheme(
    brightness: Brightness.light,
    primary: NavidColors.forest,
    onPrimary: Colors.white,
    primaryContainer: NavidColors.mint,
    onPrimaryContainer: NavidColors.forest,
    secondary: NavidColors.lime,
    onSecondary: NavidColors.forest,
    secondaryContainer: NavidColors.mintStrong,
    onSecondaryContainer: NavidColors.forest,
    tertiary: NavidColors.warn,
    onTertiary: Colors.white,
    tertiaryContainer: NavidColors.warnSoft,
    onTertiaryContainer: NavidColors.warn,
    error: NavidColors.danger,
    onError: Colors.white,
    errorContainer: NavidColors.dangerSoft,
    onErrorContainer: NavidColors.danger,
    surface: Colors.white,
    onSurface: NavidColors.ink,
    onSurfaceVariant: NavidColors.muted,
    outline: NavidColors.lineStrong,
    outlineVariant: NavidColors.line,
    surfaceContainerLowest: Colors.white,
    surfaceContainerLow: NavidColors.bg,
    surfaceContainer: NavidColors.surfaceAlt,
    surfaceContainerHigh: NavidColors.mint,
    surfaceContainerHighest: NavidColors.mintStrong,
    inverseSurface: NavidColors.forest,
    onInverseSurface: Colors.white,
    inversePrimary: NavidColors.lime,
    shadow: Colors.black,
    scrim: Colors.black,
    surfaceTint: Colors.transparent,
  );

  final text = TextTheme(
    displaySmall: jakarta(
      32,
      FontWeight.w600,
      color: NavidColors.forest,
      height: 1.15,
    ),
    headlineMedium: jakarta(
      26,
      FontWeight.w600,
      color: NavidColors.forest,
      height: 1.2,
    ),
    headlineSmall: jakarta(
      22,
      FontWeight.w600,
      color: NavidColors.forest,
      height: 1.25,
    ),
    titleLarge: jakarta(20, FontWeight.w600, color: NavidColors.forest),
    titleMedium: jakarta(16, FontWeight.w600, color: NavidColors.forest),
    titleSmall: jakarta(14, FontWeight.w600, color: NavidColors.forest),
    bodyLarge: jakarta(
      16,
      FontWeight.w500,
      color: NavidColors.ink,
      height: 1.5,
    ),
    bodyMedium: jakarta(
      14,
      FontWeight.w500,
      color: NavidColors.ink,
      height: 1.45,
    ),
    bodySmall: jakarta(
      12,
      FontWeight.w500,
      color: NavidColors.muted,
      height: 1.4,
    ),
    labelLarge: jakarta(15, FontWeight.w600),
    labelMedium: jakarta(13, FontWeight.w600),
    labelSmall: jakarta(12, FontWeight.w600),
  );

  const buttonShape = StadiumBorder();

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'PlusJakartaSans',
    textTheme: text,
    scaffoldBackgroundColor: NavidColors.bg,
    visualDensity: VisualDensity.standard,
    materialTapTargetSize: MaterialTapTargetSize.padded,
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: NavidColors.forest,
        minimumSize: const Size(64, 56),
        shape: buttonShape,
        textStyle: jakarta(16, FontWeight.w700),
        disabledBackgroundColor: NavidColors.line,
        disabledForegroundColor: NavidColors.muted,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 56),
        shape: buttonShape,
        foregroundColor: NavidColors.forest,
        side: const BorderSide(color: NavidColors.forest, width: 1.5),
        textStyle: jakarta(16, FontWeight.w700),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: NavidColors.green,
        textStyle: jakarta(14, FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      hintStyle: jakarta(15, FontWeight.w500, color: NavidColors.faint),
      labelStyle: jakarta(14, FontWeight.w600, color: NavidColors.muted),
      errorStyle: jakarta(13, FontWeight.w600, color: NavidColors.danger),
      border: _border(NavidColors.lineStrong),
      enabledBorder: _border(NavidColors.lineStrong),
      focusedBorder: _border(NavidColors.dot, 2),
      errorBorder: _border(NavidColors.danger),
      focusedErrorBorder: _border(NavidColors.danger, 2),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? NavidColors.forest : null,
      ),
      side: const BorderSide(color: NavidColors.faint, width: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? NavidColors.forest
            : NavidColors.faint,
      ),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected)
            ? NavidColors.forest
            : NavidColors.lineStrong,
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      thumbIcon: const WidgetStatePropertyAll(null),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 3,
      shadowColor: NavidColors.ink.withValues(alpha: 0.18),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(NavidRadius.card),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: NavidColors.forest,
      checkmarkColor: Colors.white,
      side: const BorderSide(color: NavidColors.lineStrong),
      labelStyle: jakarta(13, FontWeight.w600, color: NavidColors.forest),
      secondaryLabelStyle: jakarta(13, FontWeight.w600, color: Colors.white),
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: NavidColors.night,
      indicatorColor: NavidColors.lime.withValues(alpha: 0.16),
      indicatorShape: const StadiumBorder(),
      surfaceTintColor: Colors.transparent,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => jakarta(
          12,
          s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w600,
          color: s.contains(WidgetState.selected)
              ? NavidColors.lime
              : NavidColors.onDarkMuted,
        ),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          size: 22,
          color: s.contains(WidgetState.selected)
              ? NavidColors.lime
              : NavidColors.onDarkMuted,
        ),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        minimumSize: const Size(0, 48),
        backgroundColor: NavidColors.track,
        selectedBackgroundColor: NavidColors.forest,
        selectedForegroundColor: NavidColors.lime,
        foregroundColor: NavidColors.muted,
        side: const BorderSide(color: NavidColors.track),
        textStyle: jakarta(14, FontWeight.w700),
        shape: const StadiumBorder(),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: NavidColors.forest,
      contentTextStyle: jakarta(14, FontWeight.w600, color: Colors.white),
      actionTextColor: NavidColors.lime,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(32)),
      titleTextStyle: jakarta(20, FontWeight.w600, color: NavidColors.forest),
      contentTextStyle: jakarta(
        15,
        FontWeight.w500,
        color: NavidColors.ink,
        height: 1.5,
      ),
    ),
    focusColor: NavidColors.lime.withValues(alpha: 0.35),
  );
}

OutlineInputBorder _border(Color color, [double width = 1]) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(NavidRadius.field),
      borderSide: BorderSide(color: color, width: width),
    );
