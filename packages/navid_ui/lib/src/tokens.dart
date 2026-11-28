import 'package:material_ui/material_ui.dart';

/// Colour tokens from the Navid design canvas (Foundations board).
/// Lime is a fill only: put forest text on it. Use [green] for accent text
/// and links on white.
abstract final class NavidColors {
  static const forest = Color(0xFF123222);

  /// A raised surface on forest (white at 10% over forest).
  static const forest2 = Color(0xFF2A4638);
  static const forestLine = Color(0xFF3D5E4C);

  /// Darkest green: the floating nav bar and the call stage.
  static const night = Color(0xFF0C2016);
  static const lime = Color(0xFFB5EA6B);
  static const limeSoft = Color(0xFFC9E6A6);
  static const mint = Color(0xFFE8F4E1);
  static const mintStrong = Color(0xFFE0F5BE);
  static const green = Color(0xFF2F6B1C);
  static const greenDark = Color(0xFF1F4A12);

  /// "Online" and "new" dots on white.
  static const dot = Color(0xFF5FA82B);
  static const bg = Color(0xFFF3F5EF);
  static const surfaceAlt = Color(0xFFF3F5EF);

  /// Background of segmented tabs.
  static const track = Color(0xFFE4EADD);
  static const ink = Color(0xFF0C2016);
  static const muted = Color(0xFF4B5B4F);
  static const faint = Color(0xFF7F9479);

  /// Labels on dark surfaces that aren't selected.
  static const onDarkMuted = Color(0xFFA9BFAE);
  static const line = Color(0xFFE1E7DB);
  static const lineStrong = Color(0xFFDCE3D6);
  static const danger = Color(0xFFA3162F);
  static const dangerSoft = Color(0xFFFFE3E8);
  static const dangerBright = Color(0xFFE5334F);
  static const warn = Color(0xFF7A4A00);
  static const warnSoft = Color(0xFFFFF1D6);

  /// Hero panels: forest with a lighter top-left.
  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF1F5238), forest, Color(0xFF0A1B12)],
    stops: [0, 0.55, 1],
  );

  /// Soft card shadow used instead of borders.
  static const cardShadow = [
    BoxShadow(color: Color(0x0D0C2016), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x120C2016), blurRadius: 24, offset: Offset(0, 10)),
  ];
}

abstract final class NavidRadius {
  static const button = 999.0;
  static const field = 16.0;
  static const card = 24.0;
  static const sheet = 28.0;
}

/// Plus Jakarta Sans is bundled as a variable font, so the weight is also set
/// on the `wght` axis to make sure every platform draws the right weight.
/// Text at 20 px and up is a heading or a big figure: it uses Bricolage
/// Grotesque with tighter spacing, falling back to Jakarta if that font
/// isn't bundled.
TextStyle jakarta(
  double size,
  FontWeight weight, {
  Color? color,
  double? height,
  TextDecoration? decoration,
}) {
  if (size >= 20) {
    return display(size, weight, color: color, height: height);
  }
  return TextStyle(
    fontFamily: 'PlusJakartaSans',
    fontSize: size,
    fontWeight: weight,
    fontVariations: [FontVariation('wght', weight.value.toDouble())],
    color: color,
    height: height,
    decoration: decoration,
  );
}

/// Headings and big numbers.
TextStyle display(
  double size,
  FontWeight weight, {
  Color? color,
  double? height,
}) {
  // Headings sit one step bolder than body text in the design.
  final w = FontWeight.values[((weight.value ~/ 100) + 1).clamp(0, 8)];
  return TextStyle(
    fontFamily: 'BricolageGrotesque',
    fontFamilyFallback: const ['PlusJakartaSans'],
    fontSize: size,
    fontWeight: w,
    fontVariations: [FontVariation('wght', w.value.toDouble())],
    letterSpacing: -size * 0.025,
    color: color,
    height: height,
  );
}
