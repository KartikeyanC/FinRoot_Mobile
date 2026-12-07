import 'holding_figures.dart' show recordsOf;
import 'investment.dart';
import 'live_price.dart';
import 'returns.dart';
import 'stock_lots.dart';

/// The Investments screen's returns, per holding and together (R6) — the
/// phone twin of the web's src/lib/returns/holdingReturns.ts. The maths is in
/// returns.dart (shared vectors with the web); this file only knows records.
///
/// Figures are summed as stored, like the rest of the phone's portfolio
/// totals (INR assumption). Bonds are left out: they have their own yield to
/// maturity.

class HoldingReturn {
  const HoldingReturn({
    required this.name,
    required this.asset,
    required this.trades,
    required this.current,
    required this.figure,
    required this.estimated,
  });

  final String name;
  final String asset;

  /// Oldest first. Empty: no buy date, so no return.
  final List<Trade> trades;

  /// Today's value (the live price when there is one).
  final double current;
  final ReturnFigure? figure;

  /// A SIP added by hand: its instalments are spread evenly (an estimate).
  final bool estimated;
}

/// A fund saved as a SIP by hand, with no imported history.
bool isSipEstimate(InvestmentRecord r) =>
    r.asset == 'mutual_funds' &&
    r.mfMode == 'SIP' &&
    (r.fields['_txns'] ?? '') == '' &&
    (r.fields['_lots'] ?? '') == '';

List<Trade> _sorted(Iterable<Trade> ts) =>
    [...ts]..sort((a, b) => a.date.compareTo(b.date));

/// One list row's return: a single holding, or every purchase of a stock
/// bought more than once taken together. Null for a bond.
HoldingReturn? itemReturn(
  PortfolioItem item,
  Map<String, double> prices,
  String asOf,
) {
  final records = recordsOf(item).where((r) => r.asset != 'bonds').toList();
  if (records.isEmpty) return null;
  final trades = <Trade>[];
  var current = 0.0;
  var estimated = false;
  for (final r in records) {
    final sip = isSipEstimate(r);
    final ts = tradesOf(
      r.fields,
      r.invested.amount.toDouble(),
      sipUntil: sip ? asOf : null,
    );
    estimated = estimated || (sip && ts.length > 1);
    trades.addAll(ts);
    current += effectiveCurrent(r, prices);
  }
  final sorted = _sorted(trades);
  return HoldingReturn(
    name: switch (item) {
      SingleHolding(:final record) => record.name,
      GroupedHolding(:final group) => group.name,
    },
    asset: records.first.asset,
    trades: sorted,
    current: round2(current),
    figure: sorted.isEmpty ? null : returnOf(sorted, round2(current), asOf),
    estimated: estimated,
  );
}

class PortfolioReturns {
  const PortfolioReturns({
    required this.counted,
    required this.total,
    required this.current,
    required this.comparison,
    required this.monthly,
    required this.anyEstimated,
  });

  /// Holdings that have a return / that there are.
  final int counted;
  final int total;

  /// Of the counted holdings.
  final double current;
  final Comparison comparison;
  final List<MonthFlow> monthly;
  final bool anyEstimated;
}

/// Every holding in [items] taken together, against the same money in the
/// Nifty 50 ([series] null: not loaded, so no comparison).
PortfolioReturns portfolioReturns(
  List<HoldingReturn> items,
  IndexSeries? series,
  String asOf, {
  double? live,
}) {
  final counted = items.where((h) => h.figure != null).toList();
  final trades = _sorted(counted.expand((h) => h.trades));
  final current = round2(counted.fold<double>(0, (s, h) => s + h.current));
  final comparison = series == null
      ? Comparison(yours: returnOf(trades, current, asOf))
      : compareWithIndex(trades, current, series, asOf, live: live);
  return PortfolioReturns(
    counted: counted.length,
    total: items.length,
    current: current,
    comparison: comparison,
    monthly: monthlyFlows(_sorted(items.expand((h) => h.trades)), asOf),
    anyEstimated: counted.any((h) => h.estimated),
  );
}

/// Today's date in India (yyyy-mm-dd): the day both apps count in.
String todayInIndia([DateTime? now]) => (now ?? DateTime.now())
    .toUtc()
    .add(const Duration(minutes: 330))
    .toIso8601String()
    .substring(0, 10);
