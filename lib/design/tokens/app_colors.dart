import 'package:flutter/material.dart';

/// Raw colour values. Together with `app_palette.dart` this is the only place
/// literal colours live.
///
/// Source of truth: `design-system/finroot-soft-tokens.css` (FinRoot Soft).
/// Surface colours vary by mode and are in `AppPalette`. This file holds what
/// every theme shares: the pastel tint pairs, the category pastels, the danger
/// fill and the chart decks.
abstract final class AppColors {
  // ---- Brand ----------------------------------------------------------------
  /// FinRoot green (#0D7A5F). Seeds the Material 3 scheme.
  static const seed = Color(0xFF0D7A5F);

  /// The far end of the net-worth figure's gradient text (web `--chart-6`).
  static const gradientEnd = Color(0xFF26B5D9);

  /// Destructive buttons in every theme and mode (`--danger`, 5:1 under white).
  static const dangerFill = Color(0xFFC93B34);

  // ---- Pastel tint pairs: background tint + its matching darker text --------
  // Light values first, then dark. Every `*Fg` reaches 4.5:1 on its tint, the
  // card and the page.
  static const mintLight = Color(0xFFD3F1DE);
  static const mintFgLight = Color(0xFF1C7742);
  static const mintDark = Color(0xFF204430);
  static const mintFgDark = Color(0xFF5CCF8C);

  static const coralLight = Color(0xFFFDE0DD);
  static const coralFgLight = Color(0xFFC2362F);
  static const coralDark = Color(0xFF542828);
  static const coralFgDark = Color(0xFFFF8A82);

  static const skyLight = Color(0xFFD5E9FF);
  static const skyFgLight = Color(0xFF0A5DE3);
  static const skyDark = Color(0xFF24394F);
  static const skyFgDark = Color(0xFF7DACFF);

  static const butterLight = Color(0xFFFFEDB8);
  static const butterFgLight = Color(0xFF87660F);
  static const butterDark = Color(0xFF4B4128);
  static const butterFgDark = Color(0xFFF0C44A);

  static const violetLight = Color(0xFFE4DDFF);
  static const violetFgLight = Color(0xFF6243E4);
  static const violetDark = Color(0xFF38314F);
  static const violetFgDark = Color(0xFFB09EFF);

  static const roseLight = Color(0xFFFFD3E5);
  static const roseFgLight = Color(0xFFC0275C);
  static const roseDark = Color(0xFF58313F);
  static const roseFgDark = Color(0xFFFF80AA);

  static const tealLight = Color(0xFFCFF0EA);
  static const tealFgLight = Color(0xFF0D7577);
  static const tealDark = Color(0xFF1F4441);
  static const tealFgDark = Color(0xFF4ED0D2);

  // ---- Category pastels (`--cat-*`): one category, one pastel ---------------
  // Bars, emoji tiles and category pills. Text on them is `ink`, secondary
  // text `inkSoft`. Light value first, then dark.
  static const catCreamLight = Color(0xFFFFEDB8);
  static const catCreamDark = Color(0xFF4B4128);
  static const catPeachLight = Color(0xFFFDDAB0);
  static const catPeachDark = Color(0xFF563B24);
  static const catPinkLight = Color(0xFFFFD3E5);
  static const catPinkDark = Color(0xFF58313F);
  static const catSkyLight = Color(0xFFD5E9FF);
  static const catSkyDark = Color(0xFF24394F);
  static const catLavenderLight = Color(0xFFE4DDFF);
  static const catLavenderDark = Color(0xFF38314F);
  static const catAquaLight = Color(0xFFCFF0EA);
  static const catAquaDark = Color(0xFF1F4441);
  static const catMintLight = Color(0xFFD3F1DE);
  static const catMintDark = Color(0xFF204430);
  static const catLimeLight = Color(0xFFE8F5B4);
  static const catLimeDark = Color(0xFF3E4A1F);
  static const catStoneLight = Color(0xFFDFE3E0);
  static const catStoneDark = Color(0xFF38403B);

  /// The web's chart decks (`src/lib/chartColors.ts`), first eight.
  static const chartLight = [
    Color(0xFF27AE6E), Color(0xFF3B82D9), Color(0xFF3AA640), Color(0xFFDDA516),
    Color(0xFF2BA192), Color(0xFFE2603C), Color(0xFF6BA63A), Color(0xFF9466D6),
  ];
  static const chartDark = [
    Color(0xFF5AD69B), Color(0xFF6BA8EE), Color(0xFF6ED472), Color(0xFFEBC759),
    Color(0xFF55D3C3), Color(0xFFF28A6B), Color(0xFF9AD266), Color(0xFFC1A3F2),
  ];
}
