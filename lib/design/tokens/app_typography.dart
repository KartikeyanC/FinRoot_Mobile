import 'package:flutter/material.dart';

/// Type scale — FinRoot Soft: Nunito for everything, headings and figures
/// heavy (800–900) with tight tracking, tabular figures on money.
///
/// Soft scale (sp, size/line-height) and the Material slots it fills:
/// - display 30/36 800    → display*, headlineLarge, headlineMedium
/// - title 20/26 800      → headlineSmall, titleLarge
/// - section 16/22 800    → titleMedium
/// - body-strong 14/20 700 → titleSmall, labelLarge (buttons)
/// - body 14/20 500       → bodyMedium; bodyLarge is 16/24 500
/// - label 12/16 700      → labelMedium
/// - caption 12/16 600    → bodySmall
/// - micro 11/14 800      → labelSmall (eyebrows, nav labels)
abstract final class AppTypography {
  /// Nunito, bundled in `assets/fonts` (Google Fonts static instances 400–900).
  static const String fontFamily = 'Nunito';

  /// Headings and figures use the same face; kept as a name so call sites that
  /// ask for "the display face" stay meaningful.
  static const String displayFamily = fontFamily;

  /// Heading letter-spacing as a fraction of font size (-0.02em).
  static const double headingTracking = -0.02;

  static TextStyle _style(
    double size,
    double lineHeight,
    FontWeight weight, {
    double tracking = 0,
  }) => TextStyle(
    fontFamily: fontFamily,
    fontSize: size,
    height: lineHeight / size,
    fontWeight: weight,
    letterSpacing: size * tracking,
  );

  static final TextStyle display = _style(
    30,
    36,
    FontWeight.w800,
    tracking: headingTracking,
  );
  static final TextStyle title = _style(
    20,
    26,
    FontWeight.w800,
    tracking: -0.01,
  );
  static final TextStyle section = _style(16, 22, FontWeight.w800);
  static final TextStyle bodyLarge = _style(16, 24, FontWeight.w500);
  static final TextStyle body = _style(14, 20, FontWeight.w500);
  static final TextStyle bodyStrong = _style(14, 20, FontWeight.w700);
  static final TextStyle label = _style(12, 16, FontWeight.w700);
  static final TextStyle caption = _style(12, 16, FontWeight.w600);
  static final TextStyle micro = _style(11, 14, FontWeight.w800);

  /// Applied on top of the Material 3 baseline text theme (keeps its colours
  /// and decorations, replaces family, size, height, weight and tracking).
  static TextTheme applyTo(TextTheme base) {
    TextStyle? m(TextStyle? b, TextStyle s) => b?.merge(s) ?? s;
    return base.copyWith(
      displayLarge: m(base.displayLarge, display),
      displayMedium: m(base.displayMedium, display),
      displaySmall: m(base.displaySmall, display),
      headlineLarge: m(base.headlineLarge, display),
      headlineMedium: m(base.headlineMedium, display),
      headlineSmall: m(base.headlineSmall, title),
      titleLarge: m(base.titleLarge, title),
      titleMedium: m(base.titleMedium, section),
      titleSmall: m(base.titleSmall, bodyStrong),
      bodyLarge: m(base.bodyLarge, bodyLarge),
      bodyMedium: m(base.bodyMedium, body),
      bodySmall: m(base.bodySmall, caption),
      labelLarge: m(base.labelLarge, bodyStrong),
      labelMedium: m(base.labelMedium, label),
      labelSmall: m(base.labelSmall, micro),
    );
  }

  /// The eyebrow: a small upper-case card heading with a little tracking.
  static const TextStyle sectionLabel = TextStyle(
    fontFamily: fontFamily,
    fontSize: 11,
    height: 14 / 11,
    fontWeight: FontWeight.w800,
    letterSpacing: 0.66,
  );

  static const List<FontFeature> _tabular = [FontFeature.tabularFigures()];

  /// Inline money, e.g. a transaction row amount.
  static const TextStyle money = TextStyle(
    fontFamily: fontFamily,
    fontWeight: FontWeight.w800,
    fontFeatures: _tabular,
    letterSpacing: -0.2,
  );

  /// A section total, e.g. account balance in a list.
  static const TextStyle moneyLarge = TextStyle(
    fontFamily: fontFamily,
    fontSize: 22,
    fontWeight: FontWeight.w900,
    fontFeatures: _tabular,
    letterSpacing: -0.44,
    height: 1.1,
  );

  /// The one big number on a screen — Home "Available", Quick Add amount.
  static const TextStyle moneyHero = TextStyle(
    fontFamily: fontFamily,
    fontSize: 44,
    fontWeight: FontWeight.w900,
    fontFeatures: _tabular,
    letterSpacing: -1.32,
    height: 1.05,
  );
}
