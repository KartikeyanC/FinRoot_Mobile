import 'package:flutter/widgets.dart';

/// FinRoot Soft elevation: shadow only, never a border. [tint] is the
/// palette's `shadow` colour (green-black on light, black on dark). Light
/// shadows are nearly invisible on purpose; dark mode uses black at the same
/// alphas, which reads as a gentle lift on the dark page.
abstract final class AppShadows {
  /// Pills and small white things on the page: 0 1 3 /.06.
  static List<BoxShadow> pill(Color tint) => [
    BoxShadow(
      color: tint.withValues(alpha: 0.06),
      offset: const Offset(0, 1),
      blurRadius: 3,
    ),
  ];

  /// Cards and list rows at rest: 0 1 2 /.04, 0 4 12 /.04.
  static List<BoxShadow> soft(Color tint) => [
    BoxShadow(
      color: tint.withValues(alpha: 0.04),
      offset: const Offset(0, 1),
      blurRadius: 2,
    ),
    BoxShadow(
      color: tint.withValues(alpha: 0.04),
      offset: const Offset(0, 4),
      blurRadius: 12,
    ),
  ];

  /// The floating toolbar, round icon buttons, menus: 0 1 3 /.04, 0 4 20 /.08.
  static List<BoxShadow> lift(Color tint) => [
    BoxShadow(
      color: tint.withValues(alpha: 0.04),
      offset: const Offset(0, 1),
      blurRadius: 3,
    ),
    BoxShadow(
      color: tint.withValues(alpha: 0.08),
      offset: const Offset(0, 4),
      blurRadius: 20,
    ),
  ];

  /// Sheets and dialogs: 0 10 10 -5 /.04, 0 20 25 -5 /.10.
  static List<BoxShadow> modal(Color tint) => [
    BoxShadow(
      color: tint.withValues(alpha: 0.04),
      offset: const Offset(0, 10),
      blurRadius: 10,
      spreadRadius: -5,
    ),
    BoxShadow(
      color: tint.withValues(alpha: 0.10),
      offset: const Offset(0, 20),
      blurRadius: 25,
      spreadRadius: -5,
    ),
  ];

  /// The lime add button's glow: 0 6 16, lime-olive at 28%.
  static const List<BoxShadow> fab = [
    BoxShadow(color: Color(0x476F8F1A), offset: Offset(0, 6), blurRadius: 16),
  ];
}
