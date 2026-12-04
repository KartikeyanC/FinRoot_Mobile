import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../domain/constants.dart';
import '../../merchants/domain/merchant_engine.dart';
import '../../merchants/domain/phone_categories.dart';

/// What is left of the old per-device "shop memory" (Scan & pay remembered
/// the category each UPI ID was paid under, in SharedPreferences, keyed
/// `tenantId|vpa`). Since 0.1.45 the workspace's merchant rules
/// (`merchant_rules`) do that job on both apps; this reads the old entries
/// once per workspace so they can become `vpa` rules, and nothing writes
/// them any more.
abstract final class LegacyShopMemory {
  static const prefsKey = 'finroot.upi.shop_categories';

  /// Set (per workspace) once the entries became rules.
  static String migratedKey(String tenantId) =>
      'finroot.merchants.shop_memory_migrated.$tenantId';

  /// `{vpa: category}` remembered for [tenantId] on this phone, oldest first.
  static Map<String, String> entriesFor(
    SharedPreferences? prefs,
    String tenantId,
  ) {
    final raw = prefs?.getString(prefsKey);
    if (raw == null) return const {};
    Map<Object?, Object?> all;
    try {
      all = jsonDecode(raw) as Map<Object?, Object?>;
    } on Object {
      return const {};
    }
    final prefix = '$tenantId|';
    return {
      for (final e in all.entries)
        if (e.key is String &&
            (e.key! as String).startsWith(prefix) &&
            e.value is String &&
            (e.key! as String).length > prefix.length)
          (e.key! as String).substring(prefix.length).trim().toLowerCase():
              e.value! as String,
    };
  }

  static bool isMigrated(SharedPreferences? prefs, String tenantId) =>
      prefs?.getBool(migratedKey(tenantId)) ?? false;

  static Future<void> markMigrated(SharedPreferences prefs, String tenantId) =>
      prefs.setBool(migratedKey(tenantId), true);
}

/// [rules] with a `vpa` rule for every remembered shop no rule covers yet.
/// The phone's category ("Shopping") is stored in its web form
/// ("Shopping & Personal"), like every rule.
List<MerchantRule> withShopMemory(
  List<MerchantRule> rules,
  Map<String, String> entries, {
  DateTime? now,
  String Function()? newId,
}) {
  final covered = {
    for (final r in rules)
      if (r.kind == MerchantRuleKind.vpa) ...r.patterns,
  };
  final at = (now ?? DateTime.now()).toUtc().toIso8601String();
  return trimRules([
    ...rules,
    for (final e in entries.entries)
      if (!covered.contains(e.key))
        MerchantRule(
          id: (newId ?? newMerchantRuleId)(),
          kind: MerchantRuleKind.vpa,
          patterns: [e.key],
          type: TxnType.expense,
          category: storedCategoryFor(TxnType.expense, e.value),
          updatedAt: at,
        ),
  ]);
}
