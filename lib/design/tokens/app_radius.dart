import 'package:flutter/widgets.dart';

/// Corner radii — FinRoot Soft "Shape": 6 for tag chips, 12 for inputs and
/// square icon buttons, 16 for tiles and bars, 24 for cards, 32 for sheets and
/// dialogs, and fully round for anything you tap (buttons, pills, tabs,
/// segmented controls, the toolbar).
abstract final class AppRadius {
  static const double xs = 6; // radius-xs: tag chips, weekday badge
  static const double sm = 12; // radius-sm: inputs, square icon buttons
  static const double md = 16; // radius-md: emoji/icon tiles, budget bars
  static const double lg = 24; // radius-lg: cards
  static const double xl = 32; // radius-xl: sheets, dialogs
  static const double pill = 999; // radius-full

  static const BorderRadius card = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius dialog = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius tile = BorderRadius.all(Radius.circular(md));
  static const BorderRadius field = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius sheet = BorderRadius.vertical(
    top: Radius.circular(xl),
  );
  static const BorderRadius chip = BorderRadius.all(Radius.circular(pill));
}
