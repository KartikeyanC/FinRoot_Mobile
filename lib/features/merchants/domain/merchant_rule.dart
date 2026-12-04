import 'dart:convert';

import '../../../domain/constants.dart';

/// The shapes of the merchant engine (R2, Fold-parity #13–#18). The web twin
/// is `src/lib/merchant/merchant.ts`; the stored setting is shared, so keep
/// the JSON keys identical.

/// Workspace setting (`tenant_settings`) holding `{rules: MerchantRule[]}`.
const merchantRulesSettingKey = 'merchant_rules';

/// The most rules kept; the oldest go first.
const kMaxMerchantRules = 500;

/// Bank charges are filed here (a built-in subcategory in both apps).
const kChargesCategory = 'Debt & Shared Tabs';
const kChargesSub = 'Bank Charges';

enum MerchantRuleKind {
  vpa,
  contains,
  payee;

  static MerchantRuleKind? tryParse(Object? v) {
    for (final k in values) {
      if (k.name == v) return k;
    }
    return null;
  }
}

TxnType? _kindType(Object? v) => switch (v) {
  'expense' => TxnType.expense,
  'income' => TxnType.income,
  _ => null,
};

/// One of the workspace's own rules: these patterns go to this category.
class MerchantRule {
  const MerchantRule({
    required this.id,
    required this.kind,
    required this.patterns,
    required this.category,
    required this.updatedAt,
    this.name,
    this.type,
    this.subcategory,
    this.hits = 0,
  });

  final String id;
  final MerchantRuleKind kind;

  /// Lower-case. Several per rule: one rule can cover several shops.
  final List<String> patterns;

  /// The payee to show; null keeps the cleaned one.
  final String? name;

  /// Only this type (expense or income); null for either.
  final TxnType? type;

  /// The stored category: an expense group name ("Food & Dining") or an
  /// income category ("Salary").
  final String category;
  final String? subcategory;
  final int hits;

  /// ISO time.
  final String updatedAt;

  MerchantRule copyWith({
    List<String>? patterns,
    String? Function()? name,
    TxnType? Function()? type,
    String? category,
    String? Function()? subcategory,
    String? updatedAt,
  }) => MerchantRule(
    id: id,
    kind: kind,
    patterns: patterns ?? this.patterns,
    name: name == null ? this.name : name(),
    type: type == null ? this.type : type(),
    category: category ?? this.category,
    subcategory: subcategory == null ? this.subcategory : subcategory(),
    hits: hits,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind.name,
    'patterns': patterns,
    'name': name,
    'type': type?.name,
    'category': category,
    'subcategory': subcategory,
    'hits': hits,
    'updatedAt': updatedAt,
  };

  /// Null when [raw] is not a usable rule (same test as the web's
  /// `parseRules`: an id, a known kind, a list of patterns, a category).
  static MerchantRule? tryParse(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final kind = MerchantRuleKind.tryParse(raw['kind']);
    final patterns = raw['patterns'];
    final category = raw['category'];
    if (id is! String || kind == null || patterns is! List) return null;
    if (category is! String) return null;
    final name = raw['name'];
    final sub = raw['subcategory'];
    final hits = raw['hits'];
    final updatedAt = raw['updatedAt'];
    return MerchantRule(
      id: id,
      kind: kind,
      patterns: [
        for (final p in patterns)
          if (p is String) p,
      ],
      name: name is String ? name : null,
      type: _kindType(raw['type']),
      category: category,
      subcategory: sub is String ? sub : null,
      hits: hits is num ? hits.toInt() : 0,
      updatedAt: updatedAt is String ? updatedAt : '',
    );
  }
}

/// The stored setting read safely: anything malformed is dropped.
List<MerchantRule> parseMerchantRules(Object? raw) {
  var v = raw;
  if (v is String) {
    try {
      v = jsonDecode(v);
    } on Object {
      return const [];
    }
  }
  if (v is! Map) return const [];
  final list = v['rules'];
  if (list is! List) return const [];
  return [for (final r in list) ?MerchantRule.tryParse(r)];
}

/// The value to store for [rules].
Map<String, dynamic> merchantRulesToJson(List<MerchantRule> rules) => {
  'rules': [for (final r in rules) r.toJson()],
};

/// A built-in merchant (`seed_merchants.json`, shared with the web).
class SeedMerchant {
  const SeedMerchant({
    required this.name,
    required this.match,
    required this.vpa,
    required this.type,
    required this.category,
    this.subcategory,
    this.logo,
  });

  final String name;

  /// Words looked for in the description, lower-case.
  final List<String> match;

  /// UPI IDs, lower-case.
  final List<String> vpa;

  /// [TxnType.expense] or [TxnType.income].
  final TxnType type;
  final String category;
  final String? subcategory;
  final String? logo;
}

enum SuggestionSource { rule, seed, special }

enum SpecialKind { salary, interest, charges }

/// A category the engine proposes for a new transaction.
class Suggestion {
  const Suggestion({
    required this.payee,
    required this.category,
    required this.source,
    this.subcategory,
    this.ruleId,
    this.special,
  });

  final String payee;
  final String category;
  final String? subcategory;
  final SuggestionSource source;
  final String? ruleId;
  final SpecialKind? special;
}
