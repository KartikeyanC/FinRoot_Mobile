import 'dart:math' as math;

import '../../../core/money/currency.dart';
import 'dividend_links.dart';
import 'investment.dart';
import 'live_price.dart';

/// Portfolio Allocation figures — the phone port of the web's
/// `src/lib/portfolioAllocation.ts`, same rules and same tests: every holding
/// with its share of the whole portfolio and of its own type, the types
/// themselves, and the short list the Holdings flow draws. Pure.
///
/// Amounts are in rupees: a USD or AED holding is converted with [toInr].

class AllocationHolding {
  AllocationHolding({
    required this.key,
    required this.name,
    required this.asset,
    required this.ids,
    required this.current,
    required this.invested,
  });

  /// Stable key: the stock's bare ticker for stocks, else asset + name.
  final String key;
  final String name;

  /// The asset code ('stocks'); [type] is its label.
  final String asset;
  String get type => assetLabel(asset);

  /// Ids of the merged records (two purchases of TMB → 2).
  final List<String> ids;
  int get records => ids.length;

  double current;
  double invested;
  double get gain => current - invested;

  /// Return on invested, in percent; 0 when nothing was invested.
  double get returnPct => _pct(gain, invested);

  /// Share of the whole portfolio's current value, in percent.
  double share = 0;

  /// Share of its own type's current value, in percent.
  double shareOfType = 0;

  /// 1 = biggest by current value.
  int rank = 0;
}

class AllocationType {
  AllocationType(this.asset);
  final String asset;
  String get type => assetLabel(asset);
  int count = 0;
  double current = 0;
  double invested = 0;
  double get gain => current - invested;
  double get returnPct => _pct(gain, invested);
  double share = 0;
}

class Allocation {
  const Allocation({
    required this.holdings,
    required this.types,
    required this.current,
    required this.invested,
  });

  final List<AllocationHolding> holdings;
  final List<AllocationType> types;
  final double current;
  final double invested;
  double get gain => current - invested;
  double get returnPct => _pct(gain, invested);
}

double _pct(double part, double whole) => whole > 0 ? part / whole * 100 : 0;

String _holdingKey(InvestmentRecord r) {
  final stock = stockKeyOf(r);
  return stock != null
      ? 'stocks|$stock'
      : '${r.asset}|${r.name.trim().toLowerCase()}';
}

/// Merges records of the same holding and works out every share. [prices]
/// are live prices: a priced holding counts at its live value.
Allocation buildAllocation(
  List<InvestmentRecord> records, [
  Map<String, double> prices = const {},
]) {
  final byKey = <String, AllocationHolding>{};
  for (final r in records) {
    final current = toInr(effectiveCurrent(r, prices), r.currency);
    final invested = toInr(r.invested.amount.toDouble(), r.currency);
    if (current <= 0 && invested <= 0) continue;
    final key = _holdingKey(r);
    final row = byKey[key];
    if (row != null) {
      row
        ..current += current
        ..invested += invested
        ..ids.add(r.id);
    } else {
      byKey[key] = AllocationHolding(
        key: key,
        name: r.name,
        asset: r.asset,
        ids: [r.id],
        current: current,
        invested: invested,
      );
    }
  }

  final holdings = byKey.values.toList()
    ..sort((a, b) {
      final c = b.current.compareTo(a.current);
      return c != 0 ? c : a.name.compareTo(b.name);
    });
  final current = holdings.fold(0.0, (s, h) => s + h.current);
  final invested = holdings.fold(0.0, (s, h) => s + h.invested);

  final typeMap = <String, AllocationType>{};
  for (final h in holdings) {
    final t = typeMap.putIfAbsent(h.asset, () => AllocationType(h.asset));
    t
      ..count += 1
      ..current += h.current
      ..invested += h.invested;
  }
  final types = typeMap.values.toList()
    ..sort((a, b) => b.current.compareTo(a.current));
  for (final t in types) {
    t.share = _pct(t.current, current);
  }
  for (final (i, h) in holdings.indexed) {
    h
      ..share = _pct(h.current, current)
      ..shareOfType = _pct(h.current, typeMap[h.asset]?.current ?? 0)
      ..rank = i + 1;
  }
  return Allocation(
    holdings: holdings,
    types: types,
    current: current,
    invested: invested,
  );
}

/// One bar on the right of the Holdings flow: a holding, or "N other …".
class FlowNode {
  const FlowNode({
    required this.asset,
    required this.value,
    required this.label,
    this.holding,
    this.others,
  });
  final String asset;
  final double value;
  final String label;
  final AllocationHolding? holding;

  /// How many holdings an "others" node stands for.
  final int? others;
}

/// The Holdings flow shows the biggest holdings of each type by name and
/// folds the rest into one "N other …" node, so the chart keeps its size
/// however many holdings there are. A lone leftover is shown by name.
List<FlowNode> flowNodes(Allocation alloc, [int budget = 12]) {
  if (alloc.types.isEmpty) return const [];
  // Each type gets at least 1 named slot; the rest go by share, biggest first.
  final slots = {for (final t in alloc.types) t.asset: 1};
  final spare = budget - alloc.types.length;
  var left = math.max(0, spare);
  for (final t in alloc.types) {
    final extra = math.max(
      0,
      [left, (spare * t.share / 100).round(), t.count - 1].reduce(math.min),
    );
    slots[t.asset] = slots[t.asset]! + extra;
    left -= extra;
  }
  final nodes = <FlowNode>[];
  for (final t in alloc.types) {
    final list = [
      for (final h in alloc.holdings)
        if (h.asset == t.asset) h,
    ];
    var k = math.min(slots[t.asset]!, list.length);
    if (list.length - k == 1) k += 1;
    for (final h in list.take(k)) {
      nodes.add(
        FlowNode(asset: t.asset, value: h.current, label: h.name, holding: h),
      );
    }
    final rest = list.skip(k).toList();
    if (rest.isNotEmpty) {
      nodes.add(
        FlowNode(
          asset: t.asset,
          value: rest.fold(0.0, (s, h) => s + h.current),
          label: '${rest.length} other ${t.type.toLowerCase()}',
          others: rest.length,
        ),
      );
    }
  }
  return nodes;
}

enum AllocationSort {
  rank,
  name,
  share,
  shareOfType,
  current,
  invested,
  gain,
  returnPct,
}

/// Filters by search text and type (an asset code; null is all), then sorts.
List<AllocationHolding> filterHoldings(
  List<AllocationHolding> holdings, {
  String query = '',
  String? asset,
  AllocationSort sort = AllocationSort.share,
  bool asc = false,
}) {
  final q = query.trim().toLowerCase();
  final list = [
    for (final h in holdings)
      if ((asset == null || h.asset == asset) &&
          (q.isEmpty || h.name.toLowerCase().contains(q)))
        h,
  ];
  final dir = asc ? 1 : -1;
  double value(AllocationHolding h) => switch (sort) {
    AllocationSort.rank => h.rank.toDouble(),
    AllocationSort.share || AllocationSort.current => h.current,
    AllocationSort.shareOfType => h.shareOfType,
    AllocationSort.invested => h.invested,
    AllocationSort.gain => h.gain,
    AllocationSort.returnPct => h.returnPct,
    AllocationSort.name => 0,
  };
  return list..sort((a, b) {
    if (sort == AllocationSort.name) return a.name.compareTo(b.name) * dir;
    final c = value(a).compareTo(value(b)) * dir;
    return c != 0 ? c : a.rank - b.rank;
  });
}
