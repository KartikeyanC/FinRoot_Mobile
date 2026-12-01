import 'package:flutter/material.dart';

import 'app_colors.dart';

/// The nine category pastels of FinRoot Soft (`--cat-*`). One category, one
/// pastel, everywhere: budget bars, emoji tiles, category pills. Text on them
/// is `palette.ink`; secondary text `palette.inkSoft`.
enum CategoryPastel {
  cream(AppColors.catCreamLight, AppColors.catCreamDark),
  peach(AppColors.catPeachLight, AppColors.catPeachDark),
  pink(AppColors.catPinkLight, AppColors.catPinkDark),
  sky(AppColors.catSkyLight, AppColors.catSkyDark),
  lavender(AppColors.catLavenderLight, AppColors.catLavenderDark),
  aqua(AppColors.catAquaLight, AppColors.catAquaDark),
  mint(AppColors.catMintLight, AppColors.catMintDark),
  lime(AppColors.catLimeLight, AppColors.catLimeDark),
  stone(AppColors.catStoneLight, AppColors.catStoneDark);

  const CategoryPastel(this.light, this.dark);

  final Color light;
  final Color dark;

  /// The pastel for the current mode.
  Color of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

/// How a category or budget jar looks: its emoji and its pastel.
@immutable
class CategoryLook {
  const CategoryLook(this.emoji, this.pastel);

  final String emoji;
  final CategoryPastel pastel;

  static const other = CategoryLook('🧾', CategoryPastel.stone);

  /// The look for an expense or income category, or a budget jar, by name
  /// (case and surrounding spaces ignored). Anything unknown is [other].
  static CategoryLook of(String? name) =>
      _byName[name?.trim().toLowerCase()] ?? other;

  // The design system's category map (design-system README, "Category map"),
  // plus the budget jars (kBudgetBuckets). Keep it in step with the web's
  // src/lib/categoryLook.ts.
  static const Map<String, CategoryLook> _byName = {
    // Expense categories
    'food & dining': CategoryLook('🍔', CategoryPastel.peach),
    'groceries': CategoryLook('🥑', CategoryPastel.peach),
    'transport': CategoryLook('🛺', CategoryPastel.sky),
    'travel & transport': CategoryLook('🛺', CategoryPastel.sky),
    'shopping': CategoryLook('🛍️', CategoryPastel.pink),
    'personal care': CategoryLook('🧴', CategoryPastel.pink),
    'utilities': CategoryLook('💡', CategoryPastel.cream),
    'bills': CategoryLook('💡', CategoryPastel.cream),
    'rent': CategoryLook('🏠', CategoryPastel.stone),
    'healthcare': CategoryLook('💊', CategoryPastel.aqua),
    'travel': CategoryLook('✈️', CategoryPastel.aqua),
    'education': CategoryLook('📚', CategoryPastel.sky),
    'subscriptions': CategoryLook('📺', CategoryPastel.lavender),
    'entertainment': CategoryLook('🎮', CategoryPastel.lavender),
    'other': CategoryLook('🧾', CategoryPastel.stone),
    'transfer': CategoryLook('🔁', CategoryPastel.sky),
    // Income categories
    'salary': CategoryLook('💼', CategoryPastel.lime),
    'freelance': CategoryLook('💼', CategoryPastel.lime),
    'business': CategoryLook('💼', CategoryPastel.lime),
    'investment': CategoryLook('🌱', CategoryPastel.mint),
    'dividend': CategoryLook('🌱', CategoryPastel.mint),
    'interest': CategoryLook('🌱', CategoryPastel.mint),
    'rental': CategoryLook('🌱', CategoryPastel.mint),
    // Budget jars
    'needs': CategoryLook('🧺', CategoryPastel.cream),
    'play': CategoryLook('🎮', CategoryPastel.lavender),
    'giving': CategoryLook('🎁', CategoryPastel.pink),
    'agri': CategoryLook('🌾', CategoryPastel.lime),
    'financial freedom': CategoryLook('🌱', CategoryPastel.mint),
    'long-term savings': CategoryLook('🏦', CategoryPastel.aqua),
  };
}
