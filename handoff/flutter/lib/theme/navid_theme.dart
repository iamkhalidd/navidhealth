// Navid ThemeData for Material 3. Needs: google_fonts.
//
// MaterialApp(
//   theme: NavidTheme.light(),
//   darkTheme: NavidTheme.dark(),
//   themeMode: ThemeMode.system, // user can override in Display settings
// )
//
// Doctor app: NavidTheme.light(doctor: true) uses the doctor background and
// 52 px Forest Pine buttons.
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'navid_tokens.dart';

/// Colours Material 3 has no role for. Read with
/// `Theme.of(context).extension<NavidColors>()!`.
@immutable
class NavidColors extends ThemeExtension<NavidColors> {
  const NavidColors({
    required this.warning,
    required this.warningContainer,
    required this.success,
    required this.successContainer,
    required this.live,
    required this.onLive,
    required this.callEnd,
    required this.ai,
    required this.onAi,
    required this.muted,
  });

  final Color warning;
  final Color warningContainer;
  final Color success;
  final Color successContainer;
  final Color live; // Lime Zest: Join call, live dot
  final Color onLive;
  final Color callEnd;
  final Color ai; // AI banner background
  final Color onAi;
  final Color muted;

  static const light = NavidColors(
    warning: NavidLight.warning,
    warningContainer: NavidLight.warningContainer,
    success: NavidLight.greenText,
    successContainer: NavidLight.indicator,
    live: NavidBrand.limeZest,
    onLive: NavidBrand.forestPine,
    callEnd: NavidLight.callEnd,
    ai: NavidBrand.forestPine,
    onAi: NavidLight.indicator,
    muted: NavidLight.muted,
  );

  static const dark = NavidColors(
    warning: NavidDark.warning,
    warningContainer: Color(0xFF3A2C10),
    success: NavidDark.primary,
    successContainer: NavidDark.tint,
    live: NavidDark.primary,
    onLive: NavidDark.onPrimary,
    callEnd: NavidLight.callEnd,
    ai: NavidDark.tint,
    onAi: NavidDark.heading,
    muted: NavidDark.muted,
  );

  @override
  NavidColors copyWith({
    Color? warning,
    Color? warningContainer,
    Color? success,
    Color? successContainer,
    Color? live,
    Color? onLive,
    Color? callEnd,
    Color? ai,
    Color? onAi,
    Color? muted,
  }) =>
      NavidColors(
        warning: warning ?? this.warning,
        warningContainer: warningContainer ?? this.warningContainer,
        success: success ?? this.success,
        successContainer: successContainer ?? this.successContainer,
        live: live ?? this.live,
        onLive: onLive ?? this.onLive,
        callEnd: callEnd ?? this.callEnd,
        ai: ai ?? this.ai,
        onAi: onAi ?? this.onAi,
        muted: muted ?? this.muted,
      );

  @override
  NavidColors lerp(NavidColors? other, double t) {
    if (other == null) return this;
    return NavidColors(
      warning: Color.lerp(warning, other.warning, t)!,
      warningContainer: Color.lerp(warningContainer, other.warningContainer, t)!,
      success: Color.lerp(success, other.success, t)!,
      successContainer: Color.lerp(successContainer, other.successContainer, t)!,
      live: Color.lerp(live, other.live, t)!,
      onLive: Color.lerp(onLive, other.onLive, t)!,
      callEnd: Color.lerp(callEnd, other.callEnd, t)!,
      ai: Color.lerp(ai, other.ai, t)!,
      onAi: Color.lerp(onAi, other.onAi, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
    );
  }
}

abstract final class NavidTheme {
  static const lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: NavidLight.primary,
    onPrimary: Colors.white,
    primaryContainer: NavidBrand.forestPine,
    onPrimaryContainer: Colors.white,
    secondary: NavidBrand.limeZest,
    onSecondary: NavidBrand.forestPine,
    secondaryContainer: NavidLight.indicator,
    onSecondaryContainer: NavidBrand.forestPine,
    tertiary: NavidBrand.forestPine,
    onTertiary: Colors.white,
    tertiaryContainer: NavidBrand.mintCream,
    onTertiaryContainer: NavidBrand.forestPine,
    error: NavidLight.danger,
    onError: Colors.white,
    errorContainer: NavidLight.dangerContainer,
    onErrorContainer: NavidLight.danger,
    surface: NavidLight.background,
    onSurface: NavidLight.text,
    onSurfaceVariant: NavidLight.muted,
    surfaceContainerLowest: NavidLight.surface,
    surfaceContainerLow: NavidLight.surface,
    surfaceContainer: NavidLight.tint,
    surfaceContainerHigh: NavidLight.tint,
    surfaceContainerHighest: NavidLight.border,
    outline: NavidLight.fieldOutline,
    outlineVariant: NavidLight.borderStrong,
    inverseSurface: NavidBrand.forestPine,
    onInverseSurface: NavidLight.indicator,
    inversePrimary: NavidDark.primary,
    shadow: Colors.black,
    scrim: Color(0x8C0E2015),
  );

  static const darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: NavidDark.primary,
    onPrimary: NavidDark.onPrimary,
    primaryContainer: NavidDark.tint,
    onPrimaryContainer: NavidDark.heading,
    secondary: NavidDark.primary,
    onSecondary: NavidDark.onPrimary,
    secondaryContainer: NavidDark.tint,
    onSecondaryContainer: NavidDark.heading,
    tertiary: NavidDark.heading,
    onTertiary: NavidDark.background,
    tertiaryContainer: NavidDark.tint,
    onTertiaryContainer: NavidDark.heading,
    error: NavidDark.danger,
    onError: NavidDark.background,
    errorContainer: Color(0xFF4A1524),
    onErrorContainer: NavidDark.danger,
    surface: NavidDark.background,
    onSurface: NavidDark.text,
    onSurfaceVariant: NavidDark.muted,
    surfaceContainerLowest: NavidDark.surface,
    surfaceContainerLow: NavidDark.surface,
    surfaceContainer: NavidDark.tint,
    surfaceContainerHigh: NavidDark.tint,
    surfaceContainerHighest: NavidDark.border,
    outline: NavidDark.fieldOutline,
    outlineVariant: NavidDark.border,
    inverseSurface: NavidDark.text,
    onInverseSurface: NavidDark.background,
    inversePrimary: NavidLight.primary,
    shadow: Colors.black,
    scrim: Color(0xB3000000),
  );

  static ThemeData light({bool doctor = false}) =>
      _build(lightScheme, NavidColors.light, doctor: doctor);

  static ThemeData dark({bool doctor = false}) =>
      _build(darkScheme, NavidColors.dark, doctor: doctor);

  /// Type scale: Headline 24/800, Title 18/700, Body 15/500, Label 12/600.
  static TextTheme _text(ColorScheme c) {
    final base = GoogleFonts.plusJakartaSansTextTheme();
    TextStyle s(double size, FontWeight w, {double h = 1.35}) =>
        TextStyle(fontSize: size, fontWeight: w, height: h, color: c.onSurface);
    return base.copyWith(
      displaySmall: base.displaySmall?.merge(s(32, FontWeight.w800, h: 1.2)),
      headlineMedium: base.headlineMedium?.merge(s(24, FontWeight.w800, h: 1.25)),
      headlineSmall: base.headlineSmall?.merge(s(20, FontWeight.w800, h: 1.3)),
      titleLarge: base.titleLarge?.merge(s(18, FontWeight.w700)),
      titleMedium: base.titleMedium?.merge(s(15, FontWeight.w700)),
      titleSmall: base.titleSmall?.merge(s(14, FontWeight.w700)),
      bodyLarge: base.bodyLarge?.merge(s(16, FontWeight.w500, h: 1.5)),
      bodyMedium: base.bodyMedium?.merge(s(15, FontWeight.w500, h: 1.5)),
      bodySmall: base.bodySmall?.merge(
          s(13, FontWeight.w500, h: 1.45).copyWith(color: c.onSurfaceVariant)),
      labelLarge: base.labelLarge?.merge(s(15, FontWeight.w700, h: 1.2)),
      labelMedium: base.labelMedium?.merge(s(13, FontWeight.w700, h: 1.2)),
      labelSmall: base.labelSmall?.merge(s(12, FontWeight.w600, h: 1.2)),
    );
  }

  static ThemeData _build(ColorScheme c, NavidColors x, {required bool doctor}) {
    final text = _text(c);
    final isDark = c.brightness == Brightness.dark;
    final btnHeight = doctor ? NavidSize.doctorButton : NavidSize.patientButton;
    final btnRadius = doctor ? NavidRadius.md : NavidRadius.button;
    final btnShape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(btnRadius));
    final btnMin = Size(64, btnHeight); // minimum: grows with text scale
    final btnPad = const EdgeInsets.symmetric(horizontal: 18, vertical: 10);
    final filledBg = doctor && !isDark ? NavidBrand.forestPine : c.primary;
    final disabledBg = isDark ? NavidDark.border : NavidLight.border;
    final disabledFg = c.onSurfaceVariant;

    OutlineInputBorder field(Color color, double width) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(NavidRadius.md),
          borderSide: BorderSide(color: color, width: width),
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: c,
      textTheme: text,
      scaffoldBackgroundColor:
          doctor && !isDark ? NavidLight.doctorBackground : c.surface,
      extensions: [x],
      // Keyboard focus: dark ring + lime halo (see S-A11y). Use FocusRing
      // decoration or rely on focusColor for ink.
      focusColor: NavidBrand.limeZest.withValues(alpha: 0.35),
      splashFactory: InkSparkle.splashFactory,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      visualDensity: VisualDensity.standard,

      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(btnMin),
          padding: WidgetStatePropertyAll(btnPad),
          shape: WidgetStatePropertyAll(btnShape),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          backgroundColor: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.disabled)) return disabledBg;
            if (s.contains(WidgetState.pressed) && !isDark) {
              return doctor ? const Color(0xFF0E2015) : NavidLight.primaryPressed;
            }
            return filledBg;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.disabled) ? disabledFg : c.onPrimary),
          side: _focusSide(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(btnMin),
          padding: WidgetStatePropertyAll(btnPad),
          shape: WidgetStatePropertyAll(btnShape),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          foregroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.disabled) ? c.outline : c.primary),
          backgroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.pressed) ? c.surfaceContainer : null),
          side: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.focused)) {
              return const BorderSide(color: NavidBrand.forestPine, width: 3);
            }
            return BorderSide(
              color: s.contains(WidgetState.disabled) ? c.outlineVariant : c.primary,
              width: 1.5,
            );
          }),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, NavidSize.touchTarget)),
          shape: WidgetStatePropertyAll(btnShape),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          foregroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.disabled) ? c.outline : c.primary),
          side: _focusSide(),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size.square(NavidSize.touchTarget)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(NavidRadius.back))),
          side: _focusSide(),
        ),
      ),

      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? NavidDark.surface : NavidLight.surface,
        constraints: const BoxConstraints(minHeight: NavidSize.field),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        labelStyle: text.labelMedium?.copyWith(color: c.tertiary),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintStyle: text.bodyLarge?.copyWith(color: c.onSurfaceVariant),
        helperStyle: text.labelSmall?.copyWith(color: c.onSurfaceVariant),
        errorStyle: text.labelSmall?.copyWith(color: c.error),
        errorMaxLines: 3,
        helperMaxLines: 3,
        border: field(c.outline, 1),
        enabledBorder: field(c.outline, 1),
        focusedBorder: field(c.primary, 2),
        errorBorder: field(c.error, 2),
        focusedErrorBorder: field(c.error, 2),
        disabledBorder: field(c.outlineVariant, 1),
      ),

      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: isDark ? NavidDark.surface : NavidLight.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(NavidRadius.lg),
          side: BorderSide(color: isDark ? NavidDark.border : NavidLight.border),
        ),
        clipBehavior: Clip.antiAlias,
      ),

      listTileTheme: ListTileThemeData(
        minTileHeight: 60,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(NavidRadius.md)),
        titleTextStyle: text.titleSmall,
        subtitleTextStyle: text.bodySmall,
        iconColor: c.tertiary,
      ),

      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.disabled)) {
            return isDark ? NavidDark.border : NavidLight.border;
          }
          if (s.contains(WidgetState.selected)) return c.primary;
          return isDark ? NavidDark.switchOff : NavidLight.switchOff;
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)),
        side: WidgetStateBorderSide.resolveWith((s) => BorderSide(
            color: s.contains(WidgetState.disabled) ? c.outlineVariant : c.outline,
            width: 2)),
        fillColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? c.primary : Colors.transparent),
        checkColor: WidgetStatePropertyAll(c.onPrimary),
      ),
      radioTheme: RadioThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) {
          if (s.contains(WidgetState.disabled)) return c.outlineVariant;
          return s.contains(WidgetState.selected) ? c.primary : c.outline;
        }),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        side: WidgetStateBorderSide.resolveWith((s) {
          if (s.contains(WidgetState.selected)) return BorderSide.none;
          return BorderSide(
              color: s.contains(WidgetState.disabled) ? c.outlineVariant : c.outline);
        }),
        color: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? c.primaryContainer : null),
        labelStyle: text.labelMedium,
        secondaryLabelStyle: text.labelMedium?.copyWith(color: c.onPrimaryContainer),
        checkmarkColor: c.onPrimaryContainer,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(Size(48, 44)),
          shape: WidgetStatePropertyAll(RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(NavidRadius.sm))),
          backgroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? c.primary : null),
          foregroundColor: WidgetStateProperty.resolveWith((s) =>
              s.contains(WidgetState.selected) ? c.onPrimary : c.onSurface),
        ),
      ),

      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: isDark ? NavidDark.surface : NavidLight.surface,
        indicatorColor: c.secondaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: WidgetStateProperty.resolveWith((s) => text.labelSmall?.copyWith(
            fontWeight: FontWeight.w700,
            color: s.contains(WidgetState.selected) ? c.tertiary : c.onSurfaceVariant)),
        iconTheme: WidgetStateProperty.resolveWith((s) => IconThemeData(
            size: 22,
            fill: s.contains(WidgetState.selected) ? 1 : 0,
            color: s.contains(WidgetState.selected)
                ? c.onSecondaryContainer
                : c.onSurfaceVariant)),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: isDark ? NavidDark.surface : NavidLight.surface,
        indicatorColor: c.secondaryContainer,
        labelType: NavigationRailLabelType.all,
      ),
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.transparent,
        foregroundColor: c.tertiary,
        titleTextStyle: text.headlineSmall?.copyWith(color: c.tertiary),
        centerTitle: false,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: isDark ? NavidDark.surface : NavidLight.surface,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isDark ? NavidDark.surface : NavidLight.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        titleTextStyle: text.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: c.tertiary),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: c.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(color: c.onInverseSurface),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(NavidRadius.md)),
      ),
      badgeTheme: BadgeThemeData(backgroundColor: x.callEnd, textColor: Colors.white),
      dividerTheme: DividerThemeData(color: c.outlineVariant, thickness: 1, space: 1),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: c.primary),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
            color: c.inverseSurface, borderRadius: BorderRadius.circular(NavidRadius.sm)),
        textStyle: text.labelSmall?.copyWith(color: c.onInverseSurface),
      ),
    );
  }

  /// 3 px Forest Pine border only while focused by keyboard.
  static WidgetStateProperty<BorderSide?> _focusSide() =>
      WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.focused)
          ? const BorderSide(color: NavidBrand.forestPine, width: 3)
          : null);
}
