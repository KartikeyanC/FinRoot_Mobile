import 'package:decimal/decimal.dart';

import '../../../core/money/money.dart';
import 'net_worth_shares.dart';

/// Where a synced (read-only) net-worth row comes from.
enum NetWorthSource {
  account('/accounts', 'from Accounts'),
  investment('/investments', 'from Investments'),
  debt('/debts', 'from Debts');

  const NetWorthSource(this.route, this.label);

  /// The screen that owns the row.
  final String route;
  final String label;
}

/// A net-worth line item: one the person added (`net_worth_entries`), or a
/// synced one built from accounts, investments or loans
/// (`net_worth_synced.dart`) — the same balance sheet as the web's Net Worth
/// page.
class NetWorthEntry {
  const NetWorthEntry({
    required this.id,
    required this.kind,
    required this.group,
    required this.name,
    required this.amount,
    this.createdAt,
    this.source,
    this.sourceId,
    this.ownershipPct,
  });

  final String id;
  final String kind; // asset | liability
  final String group;
  final String name;

  /// The whole item's value.
  final Money amount;
  final DateTime? createdAt;

  /// Null for a row the person added; set for a synced, read-only one.
  final NetWorthSource? source;

  /// The account, holding or loan a synced row comes from (its id there).
  final String? sourceId;

  /// R6: the share of the item that is yours, 0 < x <= 100 (a flat owned
  /// with a spouse: 50). Null = 100: synced rows, and every row while the
  /// database lacks the column.
  final Decimal? ownershipPct;

  bool get isAsset => kind == 'asset';
  bool get synced => source != null;

  /// Your share, in percent.
  Decimal get share => ownershipPct ?? kFullShare;
  bool get partlyOwned => share < kFullShare;

  /// What net worth counts: the value × your share.
  Money get counted => partlyOwned ? countedAmount(amount, share) : amount;

  factory NetWorthEntry.fromRow(Map<String, dynamic> r) => NetWorthEntry(
    id: r['id'] as String,
    kind: (r['kind'] as String?) ?? 'asset',
    group: (r['grp'] as String?) ?? 'other_asset',
    name: (r['name'] as String?) ?? '',
    amount: Money(Decimal.parse((r['amount'] ?? 0).toString())),
    createdAt: DateTime.tryParse((r['created_at'] as String?) ?? ''),
    ownershipPct: shareFromRow(r['ownership_pct']),
  );
}

class NetWorthDraft {
  const NetWorthDraft({
    required this.kind,
    required this.group,
    required this.name,
    required this.amount,
    this.ownershipPct,
  });

  final String kind;
  final String group;
  final String name;
  final Money amount;

  /// R6: your share in percent; null = 100.
  final Decimal? ownershipPct;

  Decimal get share => ownershipPct ?? kFullShare;
}

/// What a save of a manual item did.
enum NetWorthSaved {
  saved,

  /// Saved at 100 %: the database has no ownership share yet.
  savedAtFullShare,
}

/// A point on the net-worth trend, from `net_worth_snapshots`.
class NetWorthPoint {
  const NetWorthPoint({
    required this.capturedOn,
    required this.assets,
    required this.liabilities,
  });

  final DateTime capturedOn;
  final Money assets;
  final Money liabilities;

  Money get netWorth => assets - liabilities;

  factory NetWorthPoint.fromRow(Map<String, dynamic> r) => NetWorthPoint(
    capturedOn: DateTime.parse(r['captured_on'] as String),
    assets: Money(Decimal.parse((r['assets'] ?? 0).toString())),
    liabilities: Money(Decimal.parse((r['liabilities'] ?? 0).toString())),
  );
}

const List<({String id, String label})> kAssetGroups = [
  (id: 'liquid', label: 'Liquid Cash'),
  (id: 'bank', label: 'Bank Accounts'),
  (id: 'mutual_funds', label: 'Mutual Funds'),
  (id: 'stocks', label: 'Stock Brokerages'),
  (id: 'other_asset', label: 'Other Assets'),
];

const List<({String id, String label})> kLiabilityGroups = [
  (id: 'credit_card', label: 'Credit Card Outstanding'),
  (id: 'car_loan', label: 'Car Loans'),
  (id: 'home_loan', label: 'Home EMI'),
  (id: 'personal_loan', label: 'Personal Loans'),
  (id: 'other_liability', label: 'Other Liabilities'),
];

String groupLabel(String id) {
  for (final g in [...kAssetGroups, ...kLiabilityGroups]) {
    if (g.id == id) return g.label;
  }
  return id;
}

class NetWorthTotals {
  const NetWorthTotals({required this.assets, required this.liabilities});

  final Money assets;
  final Money liabilities;

  Money get netWorth => assets - liabilities;

  factory NetWorthTotals.of(Iterable<NetWorthEntry> entries) {
    var assets = Money.zero();
    var liabilities = Money.zero();
    for (final e in entries) {
      // R6: an item owned in part counts at your share.
      if (e.isAsset) {
        assets = assets + Money(e.counted.amount);
      } else {
        liabilities = liabilities + Money(e.counted.amount);
      }
    }
    return NetWorthTotals(assets: assets, liabilities: liabilities);
  }
}

abstract final class NetWorthValidators {
  static String? name(String? v) {
    final t = v?.trim() ?? '';
    if (t.isEmpty) return 'Name this item';
    if (t.length > 100) return 'That name is too long';
    return null;
  }

  static String? amount(String? v) {
    final m = Money.tryParse(v ?? '');
    if (m == null) return 'Enter an amount';
    if (!m.isPositive) return 'Enter an amount above zero';
    if (m > Money.parse('999999999999.99')) return 'That amount is too large';
    return null;
  }

  static String? share(String? v) => validateShare(v);
}
