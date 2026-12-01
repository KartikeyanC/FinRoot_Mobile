import 'package:flutter/material.dart';

/// The five colour themes. Mode (light / dark / system) is chosen separately;
/// every theme has a light and a dark [AppPalette].
enum AppColorTheme {
  finroot('FinRoot'),
  ocean('Ocean'),
  forest('Forest'),
  berry('Berry'),
  graphite('Graphite');

  const AppColorTheme(this.label);

  /// Shown under the swatch in Settings → Appearance.
  final String label;

  AppPalette palette(Brightness b) => switch ((this, b)) {
    (AppColorTheme.finroot, Brightness.light) => AppPalette.finrootLight,
    (AppColorTheme.finroot, Brightness.dark) => AppPalette.finrootDark,
    (AppColorTheme.ocean, Brightness.light) => AppPalette.oceanLight,
    (AppColorTheme.ocean, Brightness.dark) => AppPalette.oceanDark,
    (AppColorTheme.forest, Brightness.light) => AppPalette.forestLight,
    (AppColorTheme.forest, Brightness.dark) => AppPalette.forestDark,
    (AppColorTheme.berry, Brightness.light) => AppPalette.berryLight,
    (AppColorTheme.berry, Brightness.dark) => AppPalette.berryDark,
    (AppColorTheme.graphite, Brightness.light) => AppPalette.graphiteLight,
    (AppColorTheme.graphite, Brightness.dark) => AppPalette.graphiteDark,
  };

  /// Parses a stored name; anything unknown (or missing) is FinRoot.
  static AppColorTheme fromName(String? name) => AppColorTheme.values
      .firstWhere((t) => t.name == name, orElse: () => AppColorTheme.finroot);
}

/// One theme × mode's colours, from `design-system/finroot-soft-tokens.css`
/// (FinRoot Soft). Every theme shares the same surfaces; only the green family
/// (accent, accentText, tint, brandA/B) moves. Installed on [ThemeData] as an
/// extension; read with `context.palette`.
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.brightness,
    required this.page,
    required this.card,
    required this.line,
    required this.ink,
    required this.muted,
    required this.faint,
    required this.subtle,
    required this.shell,
    required this.shadow,
    required this.tint,
    required this.accent,
    required this.accentText,
    required this.brandA,
    required this.brandB,
    required this.controlLine,
    required this.inkSoft,
    required this.forest,
    required this.onForest,
    required this.forestMuted,
    required this.lime,
    required this.onLime,
  });

  final Brightness brightness;

  /// App background behind every card (`--page`).
  final Color page;

  /// Pills, cards, sheets, dialogs, menus, the toolbar (`--surface`).
  final Color card;

  /// Decorative 1px dividers only (`--line`).
  final Color line;

  /// Figures, headings and body text (`--ink`).
  final Color ink;

  /// Descriptions, captions, field labels (`--muted`).
  final Color muted;

  /// Placeholders, hints, timestamps; on page and card only (`--faint`).
  final Color faint;

  /// Quiet fills: tracks, tag chips, the close disc, segmented track (`--fill`).
  final Color subtle;

  /// The frame around content on wide layouts.
  final Color shell;

  /// Shadow tint: green-black on light, black on dark.
  final Color shadow;

  /// Green tint: active toolbar item, selection, brand pills (`--brand-soft`).
  final Color tint;

  /// Brand as a mark: indicators, focus, checked controls, charts (`--brand`).
  final Color accent;

  /// Brand as text, 4.5:1+ on tint, card and page (`--brand-text`).
  final Color accentText;

  /// Fill behind white labels: primary buttons, selected days and chips.
  /// FinRoot Soft has no gradient, so [brandA] == [brandB]. It stays
  /// white-legible in dark mode too; the lighter [accent] is for marks and text.
  final Color brandA;

  /// See [brandA].
  final Color brandB;

  /// Edges that identify a control: inputs, outline buttons, 3:1 (`--control-line`).
  final Color controlLine;

  /// Secondary text on a pastel fill (`--ink-soft`).
  final Color inkSoft;

  /// Deep green ground: the summary card, a selected filter pill (`--forest`).
  final Color forest;

  /// Text on [forest].
  final Color onForest;

  /// Eyebrows and secondary text on [forest].
  final Color forestMuted;

  /// The add button, the active segment, the confirm disc (`--lime`).
  final Color lime;

  /// Text and icons on [lime], both modes.
  final Color onLime;

  bool get isDark => brightness == Brightness.dark;

  /// The primary fill as a gradient, for widgets that take one. FinRoot Soft is
  /// flat, so both ends are the same colour.
  LinearGradient get gradient => LinearGradient(colors: [brandA, brandB]);

  /// Text/icon colour on a solid [accent] fill.
  Color get onAccent =>
      accent.computeLuminance() > 0.25 ? const Color(0xFF0F1412) : Colors.white;

  // ---- FinRoot (default): FinRoot green ----------------------------------------
  static const finrootLight = AppPalette(
    brightness: Brightness.light,
    page: Color(0xFFF2F6F3),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFDCE5E0),
    ink: Color(0xFF16241E),
    muted: Color(0xFF56635C),
    faint: Color(0xFF65726B),
    subtle: Color(0xFFE8EEEA),
    shell: Color(0xFFEAF0EC),
    shadow: Color(0xFF0F1A15),
    tint: Color(0xFFDFF2E8),
    accent: Color(0xFF0D7A5F),
    accentText: Color(0xFF0C735A),
    brandA: Color(0xFF0D7A5F),
    brandB: Color(0xFF0D7A5F),
    controlLine: Color(0xFF7D8882),
    inkSoft: Color(0xFF43514A),
    forest: Color(0xFF0F3326),
    onForest: Color(0xFFFFFFFF),
    forestMuted: Color(0xFFA9C7B8),
    lime: Color(0xFFD2F25C),
    onLime: Color(0xFF0F3326),
  );
  static const finrootDark = AppPalette(
    brightness: Brightness.dark,
    page: Color(0xFF0F1412),
    card: Color(0xFF19201C),
    line: Color(0xFF2C3731),
    ink: Color(0xFFF1F5F2),
    muted: Color(0xFFA3AFA8),
    faint: Color(0xFF93A099),
    subtle: Color(0xFF253029),
    shell: Color(0xFF141A17),
    shadow: Color(0xFF000000),
    tint: Color(0xFF173A2F),
    accent: Color(0xFF2FBF8F),
    accentText: Color(0xFF3CC896),
    brandA: Color(0xFF0D7A5F),
    brandB: Color(0xFF0D7A5F),
    controlLine: Color(0xFF6A766F),
    inkSoft: Color(0xFFCAD4CE),
    forest: Color(0xFF173B2E),
    onForest: Color(0xFFF1F5F2),
    forestMuted: Color(0xFFA9C7B8),
    lime: Color(0xFFD2F25C),
    onLime: Color(0xFF0F3326),
  );

  // ---- Ocean -------------------------------------------------------------------
  static const oceanLight = AppPalette(
    brightness: Brightness.light,
    page: Color(0xFFF2F6F3),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFDCE5E0),
    ink: Color(0xFF16241E),
    muted: Color(0xFF56635C),
    faint: Color(0xFF65726B),
    subtle: Color(0xFFE8EEEA),
    shell: Color(0xFFEAF0EC),
    shadow: Color(0xFF0F1A15),
    tint: Color(0xFFDEEAFF),
    accent: Color(0xFF1A5BEA),
    accentText: Color(0xFF1A5BEA),
    brandA: Color(0xFF1A5BEA),
    brandB: Color(0xFF1A5BEA),
    controlLine: Color(0xFF7D8882),
    inkSoft: Color(0xFF43514A),
    forest: Color(0xFF0F3326),
    onForest: Color(0xFFFFFFFF),
    forestMuted: Color(0xFFA9C7B8),
    lime: Color(0xFFD2F25C),
    onLime: Color(0xFF0F3326),
  );
  static const oceanDark = AppPalette(
    brightness: Brightness.dark,
    page: Color(0xFF0F1412),
    card: Color(0xFF19201C),
    line: Color(0xFF2C3731),
    ink: Color(0xFFF1F5F2),
    muted: Color(0xFFA3AFA8),
    faint: Color(0xFF93A099),
    subtle: Color(0xFF253029),
    shell: Color(0xFF141A17),
    shadow: Color(0xFF000000),
    tint: Color(0xFF1C305C),
    accent: Color(0xFF60A5FA),
    accentText: Color(0xFF60A5FA),
    brandA: Color(0xFF1A5BEA),
    brandB: Color(0xFF1A5BEA),
    controlLine: Color(0xFF6A766F),
    inkSoft: Color(0xFFCAD4CE),
    forest: Color(0xFF173B2E),
    onForest: Color(0xFFF1F5F2),
    forestMuted: Color(0xFFA9C7B8),
    lime: Color(0xFFD2F25C),
    onLime: Color(0xFF0F3326),
  );

  // ---- Forest ------------------------------------------------------------------
  static const forestLight = AppPalette(
    brightness: Brightness.light,
    page: Color(0xFFF2F6F3),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFDCE5E0),
    ink: Color(0xFF16241E),
    muted: Color(0xFF56635C),
    faint: Color(0xFF65726B),
    subtle: Color(0xFFE8EEEA),
    shell: Color(0xFFEAF0EC),
    shadow: Color(0xFF0F1A15),
    tint: Color(0xFFDAF2E4),
    accent: Color(0xFF157754),
    accentText: Color(0xFF157754),
    brandA: Color(0xFF157754),
    brandB: Color(0xFF157754),
    controlLine: Color(0xFF7D8882),
    inkSoft: Color(0xFF43514A),
    forest: Color(0xFF0F3326),
    onForest: Color(0xFFFFFFFF),
    forestMuted: Color(0xFFA9C7B8),
    lime: Color(0xFFD2F25C),
    onLime: Color(0xFF0F3326),
  );
  static const forestDark = AppPalette(
    brightness: Brightness.dark,
    page: Color(0xFF0F1412),
    card: Color(0xFF19201C),
    line: Color(0xFF2C3731),
    ink: Color(0xFFF1F5F2),
    muted: Color(0xFFA3AFA8),
    faint: Color(0xFF93A099),
    subtle: Color(0xFF253029),
    shell: Color(0xFF141A17),
    shadow: Color(0xFF000000),
    tint: Color(0xFF1A3E2C),
    accent: Color(0xFF56D496),
    accentText: Color(0xFF56D496),
    brandA: Color(0xFF157754),
    brandB: Color(0xFF157754),
    controlLine: Color(0xFF6A766F),
    inkSoft: Color(0xFFCAD4CE),
    forest: Color(0xFF173B2E),
    onForest: Color(0xFFF1F5F2),
    forestMuted: Color(0xFFA9C7B8),
    lime: Color(0xFFD2F25C),
    onLime: Color(0xFF0F3326),
  );

  // ---- Berry -------------------------------------------------------------------
  static const berryLight = AppPalette(
    brightness: Brightness.light,
    page: Color(0xFFF2F6F3),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFDCE5E0),
    ink: Color(0xFF16241E),
    muted: Color(0xFF56635C),
    faint: Color(0xFF65726B),
    subtle: Color(0xFFE8EEEA),
    shell: Color(0xFFEAF0EC),
    shadow: Color(0xFF0F1A15),
    tint: Color(0xFFFCE0EE),
    accent: Color(0xFFBE2469),
    accentText: Color(0xFFBE2469),
    brandA: Color(0xFFBE2469),
    brandB: Color(0xFFBE2469),
    controlLine: Color(0xFF7D8882),
    inkSoft: Color(0xFF43514A),
    forest: Color(0xFF0F3326),
    onForest: Color(0xFFFFFFFF),
    forestMuted: Color(0xFFA9C7B8),
    lime: Color(0xFFD2F25C),
    onLime: Color(0xFF0F3326),
  );
  static const berryDark = AppPalette(
    brightness: Brightness.dark,
    page: Color(0xFF0F1412),
    card: Color(0xFF19201C),
    line: Color(0xFF2C3731),
    ink: Color(0xFFF1F5F2),
    muted: Color(0xFFA3AFA8),
    faint: Color(0xFF93A099),
    subtle: Color(0xFF253029),
    shell: Color(0xFF141A17),
    shadow: Color(0xFF000000),
    tint: Color(0xFF541E38),
    accent: Color(0xFFFF80AA),
    accentText: Color(0xFFFF80AA),
    brandA: Color(0xFFBE2469),
    brandB: Color(0xFFBE2469),
    controlLine: Color(0xFF6A766F),
    inkSoft: Color(0xFFCAD4CE),
    forest: Color(0xFF173B2E),
    onForest: Color(0xFFF1F5F2),
    forestMuted: Color(0xFFA9C7B8),
    lime: Color(0xFFD2F25C),
    onLime: Color(0xFF0F3326),
  );

  // ---- Graphite ----------------------------------------------------------------
  static const graphiteLight = AppPalette(
    brightness: Brightness.light,
    page: Color(0xFFF2F6F3),
    card: Color(0xFFFFFFFF),
    line: Color(0xFFDCE5E0),
    ink: Color(0xFF16241E),
    muted: Color(0xFF56635C),
    faint: Color(0xFF65726B),
    subtle: Color(0xFFE8EEEA),
    shell: Color(0xFFEAF0EC),
    shadow: Color(0xFF0F1A15),
    tint: Color(0xFFE8E4FC),
    accent: Color(0xFF6348DC),
    accentText: Color(0xFF6348DC),
    brandA: Color(0xFF6348DC),
    brandB: Color(0xFF6348DC),
    controlLine: Color(0xFF7D8882),
    inkSoft: Color(0xFF43514A),
    forest: Color(0xFF0F3326),
    onForest: Color(0xFFFFFFFF),
    forestMuted: Color(0xFFA9C7B8),
    lime: Color(0xFFD2F25C),
    onLime: Color(0xFF0F3326),
  );
  static const graphiteDark = AppPalette(
    brightness: Brightness.dark,
    page: Color(0xFF0F1412),
    card: Color(0xFF19201C),
    line: Color(0xFF2C3731),
    ink: Color(0xFFF1F5F2),
    muted: Color(0xFFA3AFA8),
    faint: Color(0xFF93A099),
    subtle: Color(0xFF253029),
    shell: Color(0xFF141A17),
    shadow: Color(0xFF000000),
    tint: Color(0xFF342C60),
    accent: Color(0xFFB09EFF),
    accentText: Color(0xFFB09EFF),
    brandA: Color(0xFF6348DC),
    brandB: Color(0xFF6348DC),
    controlLine: Color(0xFF6A766F),
    inkSoft: Color(0xFFCAD4CE),
    forest: Color(0xFF173B2E),
    onForest: Color(0xFFF1F5F2),
    forestMuted: Color(0xFFA9C7B8),
    lime: Color(0xFFD2F25C),
    onLime: Color(0xFF0F3326),
  );

  @override
  AppPalette copyWith({
    Color? page,
    Color? card,
    Color? line,
    Color? ink,
    Color? muted,
    Color? faint,
    Color? subtle,
    Color? shell,
    Color? shadow,
    Color? tint,
    Color? accent,
    Color? accentText,
    Color? brandA,
    Color? brandB,
    Color? controlLine,
    Color? inkSoft,
    Color? forest,
    Color? onForest,
    Color? forestMuted,
    Color? lime,
    Color? onLime,
  }) => AppPalette(
    brightness: brightness,
    page: page ?? this.page,
    card: card ?? this.card,
    line: line ?? this.line,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    faint: faint ?? this.faint,
    subtle: subtle ?? this.subtle,
    shell: shell ?? this.shell,
    shadow: shadow ?? this.shadow,
    tint: tint ?? this.tint,
    accent: accent ?? this.accent,
    accentText: accentText ?? this.accentText,
    brandA: brandA ?? this.brandA,
    brandB: brandB ?? this.brandB,
    controlLine: controlLine ?? this.controlLine,
    inkSoft: inkSoft ?? this.inkSoft,
    forest: forest ?? this.forest,
    onForest: onForest ?? this.onForest,
    forestMuted: forestMuted ?? this.forestMuted,
    lime: lime ?? this.lime,
    onLime: onLime ?? this.onLime,
  );

  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    Color l(Color a, Color b) => Color.lerp(a, b, t)!;
    return AppPalette(
      brightness: t < 0.5 ? brightness : other.brightness,
      page: l(page, other.page),
      card: l(card, other.card),
      line: l(line, other.line),
      ink: l(ink, other.ink),
      muted: l(muted, other.muted),
      faint: l(faint, other.faint),
      subtle: l(subtle, other.subtle),
      shell: l(shell, other.shell),
      shadow: l(shadow, other.shadow),
      tint: l(tint, other.tint),
      accent: l(accent, other.accent),
      accentText: l(accentText, other.accentText),
      brandA: l(brandA, other.brandA),
      brandB: l(brandB, other.brandB),
      controlLine: l(controlLine, other.controlLine),
      inkSoft: l(inkSoft, other.inkSoft),
      forest: l(forest, other.forest),
      onForest: l(onForest, other.onForest),
      forestMuted: l(forestMuted, other.forestMuted),
      lime: l(lime, other.lime),
      onLime: l(onLime, other.onLime),
    );
  }
}

extension AppPaletteX on BuildContext {
  /// The active theme × mode palette. Falls back to FinRoot for widgets built
  /// under a bare [ThemeData] (tests, previews).
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ??
      (Theme.of(this).brightness == Brightness.dark
          ? AppPalette.finrootDark
          : AppPalette.finrootLight);
}
