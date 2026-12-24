import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Ana's colours: a marigold character on sage paper with bottle-green ink.
@immutable
class AnaColors extends ThemeExtension<AnaColors> {
  const AnaColors({
    required this.paper,
    required this.card,
    required this.ink,
    required this.faint,
    required this.tint,
  });

  static const marigold = Color(0xFFFFB627);
  static const coral = Color(0xFFFF7A6B);
  static const bottle = Color(0xFF16302B);

  static const light = AnaColors(
    paper: Color(0xFFEDF2EA),
    card: Color(0xFFFFFFFF),
    ink: bottle,
    faint: Color(0xFF5B706A),
    tint: Color(0xFFD7E3D6),
  );
  static const dark = AnaColors(
    paper: Color(0xFF0F1F1C),
    card: Color(0xFF1A2F2A),
    ink: Color(0xFFEAF2EC),
    faint: Color(0xFF9DB3AB),
    tint: Color(0xFF28423B),
  );

  final Color paper, card, ink, faint, tint;

  static AnaColors of(BuildContext context) =>
      Theme.of(context).extension<AnaColors>()!;

  @override
  AnaColors copyWith() => this;

  @override
  AnaColors lerp(AnaColors? other, double t) => other == null
      ? this
      : AnaColors(
          paper: Color.lerp(paper, other.paper, t)!,
          card: Color.lerp(card, other.card, t)!,
          ink: Color.lerp(ink, other.ink, t)!,
          faint: Color.lerp(faint, other.faint, t)!,
          tint: Color.lerp(tint, other.tint, t)!,
        );
}

/// Dictionary text is set in the device's serif face, like the book beside it.
final serif = switch (defaultTargetPlatform) {
  TargetPlatform.iOS || TargetPlatform.macOS => 'Charter',
  _ => 'serif',
};

/// What to call pressing something on screen.
final tap = defaultTargetPlatform == TargetPlatform.macOS ? 'click' : 'tap';

ThemeData anaTheme(Brightness brightness) {
  final colors = brightness == Brightness.light
      ? AnaColors.light
      : AnaColors.dark;
  return ThemeData(
    brightness: brightness,
    scaffoldBackgroundColor: colors.paper,
    colorScheme: ColorScheme.fromSeed(
      seedColor: AnaColors.marigold,
      brightness: brightness,
      surface: colors.paper,
      onSurface: colors.ink,
      primary: colors.ink,
      onPrimary: colors.paper,
    ),
    extensions: [colors],
    appBarTheme: AppBarTheme(
      backgroundColor: colors.paper,
      foregroundColor: colors.ink,
      scrolledUnderElevation: 0,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      backgroundColor: colors.ink,
      contentTextStyle: TextStyle(color: colors.paper, fontSize: 15),
      actionTextColor: brightness == Brightness.light
          ? AnaColors.marigold
          : const Color(0xFF8A5A00),
    ),
  );
}
