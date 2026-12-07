import 'package:decimal/decimal.dart';

import 'import_rows.dart' show parseImportAmount, parseImportDate;

/// Holdings import, the phone half of the web's `importParsers.ts` /
/// `holdingColumns.ts` / `importHoldings.ts`: any broker's holdings export, a
/// tradebook, or a sheet typed by hand, as the holdings the Investments page
/// lists. Pure Dart, unit-tested on its own
/// (`test/features/import/holdings_import_test.dart`).
///
/// A file's columns are read by meaning, not by exact name — brokers call
/// the same thing "Qty.", "Quantity Available", "Units" or "No. of shares" —
/// with the SAME rules as the web, so a file reads alike in both apps. Each
/// holding is saved as the web saves it, under the same id, so importing a
/// file again (on either app) updates the holdings it made.

/// What a holdings file's column means.
enum HoldingColumn {
  symbol,
  name,
  isin,
  exchange,
  date,
  action,
  kind,
  quantity,
  price,
  ltp,
  invested,
  value,
}

/// Header text as plain words: lower case, no brackets, currency marks or
/// punctuation (web `headerWords`).
String holdingHeaderWords(Object? v) => '${v ?? ''}'
    .toLowerCase()
    .replaceAll(RegExp(r'\([^)]*\)'), ' ')
    .replaceAll(RegExp(r'₹|\binr\b|\brs\b'), ' ')
    .replaceAll(RegExp(r'[^a-z0-9%&]+'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

final _skip = RegExp(
  r'%|\b(p&l|pnl|p l|gain|gains|loss|losses|profit|returns?|chg|change|xirr|'
  r'cagr|unreali[sz]ed|reali[sz]ed|pledged?|discrepant|collateral|margin|'
  r'weight|weightage|allocation|t1|client|ucc|folio|account|boid|pan|sector|'
  r'industry)\b|\b(order|trade|dp|demat) (id|no|number)\b',
);
final _kind = RegExp(
  r'\b(asset|instrument|security|holding|investment|product) '
  r'(type|class|category)\b|^asset class$',
);
final _action = RegExp(
  r'^(trade |transaction |txn |order )?(type|side|action)$|^buy sell$|^b s$|'
  r'^transaction$',
);
final _quantity = RegExp(
  r'\b(qty|quantity|quantities|units?|shares|nos)\b|\bno of share|'
  r'\b(free|current|curr|available|net) (bal|balance)\b',
);

/// What a header cell means, or null for a column the importer ignores
/// (profit, change, folio, pledged units). Web `holdingColumnOf`.
HoldingColumn? holdingColumnOf(Object? header) {
  final w = holdingHeaderWords(header);
  if (w.isEmpty || _skip.hasMatch(w)) return null;
  bool has(String re) => RegExp(re).hasMatch(w);
  if (has(r'\bisin\b')) return HoldingColumn.isin;
  if (has(r'\bname\b')) return HoldingColumn.name;
  if (has(r'\b(exchange|exch)\b')) return HoldingColumn.exchange;
  if (_kind.hasMatch(w)) return HoldingColumn.kind;
  if (has(r'\b(date|dt)\b')) return HoldingColumn.date;
  if (_action.hasMatch(w)) return HoldingColumn.action;
  if (has(r'\b(avg|average|wac)\b')) return HoldingColumn.price;
  if (has(r'invest')) return HoldingColumn.invested;
  if (has(r'\b(buy|purchase|acquisition|book|cost)\b') &&
      has(r'\b(value|amount|amt|val|basis)\b')) {
    return HoldingColumn.invested;
  }
  if (has(r'^(total cost|holding cost|total amount|amount|amt)$')) {
    return HoldingColumn.invested;
  }
  if (has(
        r'\b(current|market|mkt|present|closing|cur|latest|total|holding|'
        r'portfolio|live)\b',
      ) &&
      has(r'\b(value|val|valuation|worth)\b')) {
    return HoldingColumn.value;
  }
  if (has(r'^(value|valuation)$')) return HoldingColumn.value;
  if (has(r'\b(buy|purchase|acquisition|entry|trade|execution|unit|cost)\b') &&
      has(r'\b(price|rate|nav|cost)\b')) {
    return HoldingColumn.price;
  }
  if (has(r'\b(ltp|cmp)\b')) return HoldingColumn.ltp;
  if (has(
        r'\b(last|current|market|mkt|closing|close|live|latest|prev|previous|'
        r'today|present)\b',
      ) &&
      has(r'\b(price|rate|nav|traded|close)\b')) {
    return HoldingColumn.ltp;
  }
  if (has(r'^(nav|close|closing)$')) return HoldingColumn.ltp;
  if (has(r'^(price|rate|cost)$')) return HoldingColumn.price;
  if (_quantity.hasMatch(w)) return HoldingColumn.quantity;
  if (has(r'\b(symbol|ticker|tradingsymbol|instrument|code)\b')) {
    return HoldingColumn.symbol;
  }
  if (has(
    r'\b(stock|company|scheme|fund|security|scrip|script|asset|holding|share|'
    r'equity)\b',
  )) {
    return HoldingColumn.name;
  }
  return null;
}

/// Whether a row is a holdings table's header: what is held (a symbol or a
/// name), how much (a quantity) and one figure for it. A bank statement has
/// no quantity, so it can't pass. Web `isHoldingsHeader`.
bool isHoldingsHeader(Iterable<Object?> cells) {
  final kinds = {for (final c in cells) holdingColumnOf(c)};
  return (kinds.contains(HoldingColumn.symbol) ||
          kinds.contains(HoldingColumn.name)) &&
      kinds.contains(HoldingColumn.quantity) &&
      (kinds.contains(HoldingColumn.price) ||
          kinds.contains(HoldingColumn.invested) ||
          kinds.contains(HoldingColumn.value) ||
          kinds.contains(HoldingColumn.ltp));
}

/// A trading symbol as written ("RELIANCE", "M&M", "BAJAJ-AUTO").
bool looksLikeTicker(String s) =>
    RegExp(r'^[A-Z0-9][A-Z0-9&.\-_]{0,19}$').hasMatch(s.trim());

/// A header that says the file lists mutual funds ("Scheme Name", "NAV").
bool isFundHeader(Object? header) =>
    RegExp(r'\b(scheme|fund|funds|nav|folio|amc)\b')
        .hasMatch('${header ?? ''}'.toLowerCase());

/// A mutual fund's name, as a fund house writes it.
bool looksLikeFundName(String s) => RegExp(
  r'\b(fund|scheme|idcw)\b|\b(direct|regular)\b.*\b(plan|growth)\b|'
  r'\bgrowth option\b',
  caseSensitive: false,
).hasMatch(s);

/// What an "Asset type" cell says the holding is: `stock`, `fund` or null.
String? holdingKindOf(Object? v) {
  final s = '${v ?? ''}'.toLowerCase();
  if (RegExp(r'mutual|\bfunds?\b|\bmf\b|scheme|\bsip\b').hasMatch(s)) {
    return 'fund';
  }
  if (RegExp(r'stock|equity|share|\betf\b|bond|reit|invit').hasMatch(s)) {
    return 'stock';
  }
  return null;
}

/// A line under the table that adds it up, not a holding.
bool isTotalLine(String s) => RegExp(
  r'^(grand\s+)?total\b|^sub\s*-?\s*total\b|^summary\b',
  caseSensitive: false,
).hasMatch(s.trim());

/// One purchase still held: its day (yyyy-mm-dd), units and unit cost.
class HoldingLot {
  const HoldingLot({required this.date, required this.qty, required this.cost});
  final String date;
  final double qty;
  final double cost;
}

/// One buy (units and amount above zero) or sale (both below: what it
/// brought in) of a holding, its day yyyy-mm-dd — the history XIRR is worked
/// out from (web `Txn`, R6).
class HoldingTxn {
  const HoldingTxn({
    required this.date,
    required this.units,
    required this.amount,
  });
  final String date;
  final double units;
  final Decimal amount;
}

/// [txns] oldest first; those on one day keep their order, as JavaScript's
/// (stable) sort leaves them.
List<HoldingTxn> txnsByDate(Iterable<HoldingTxn> txns) {
  final indexed = [...txns.indexed]
    ..sort((a, b) {
      final c = a.$2.date.compareTo(b.$2.date);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
  return [for (final (_, t) in indexed) t];
}

/// One line of a holdings table or tradebook (web `ImportedRow`).
class HoldingImportRow {
  const HoldingImportRow({
    required this.asset,
    required this.quantity,
    required this.price,
    this.date = '',
    this.sell = false,
    this.name,
    this.ltp,
    this.invested,
    this.isin,
    this.exchange,
    this.kind,
    this.lots,
    this.txns,
    this.needsTicker = false,
    this.currency = 'INR',
  });

  /// The trading symbol, or the name when the file gives no symbol
  /// ([needsTicker]).
  final String asset;
  final double quantity;

  /// The (average) price paid per unit.
  final double price;

  /// yyyy-mm-dd, or '' when the file doesn't say.
  final String date;

  /// A sell (tradebook) rather than a buy or a holding.
  final bool sell;

  /// The company / scheme name, when the file gives one beside the symbol.
  final String? name;

  /// The last / closing price or NAV, when the file gives it.
  final double? ltp;

  /// What the holding cost in all, when the file prints it.
  final double? invested;
  final String? isin;

  /// `NSE` / `BSE` when the file says.
  final String? exchange;

  /// `stock` / `fund` when the file says (else an INF… ISIN marks a fund).
  final String? kind;

  /// The purchases this row stands for, oldest first (a CAS lists them).
  final List<HoldingLot>? lots;

  /// Every purchase and redemption this row stands for (a CAS lists them).
  final List<HoldingTxn>? txns;

  /// [asset] is a name, not a symbol: look the symbol up before saving.
  final bool needsTicker;
  final String currency;

  bool get isFund =>
      kind != null ? kind == 'fund' : (isin ?? '').startsWith('INF');

  /// The same row with its symbol found ([asset] becomes the symbol).
  HoldingImportRow withTicker(String symbol, String exchange, {String? name}) =>
      HoldingImportRow(
        asset: symbol,
        quantity: quantity,
        price: price,
        date: date,
        sell: sell,
        name: this.name ?? name,
        ltp: ltp,
        invested: invested,
        isin: isin,
        exchange: exchange,
        kind: kind,
        lots: lots,
        txns: txns,
        currency: currency,
      );
}

double _figure(Object? v) => parseImportAmount(v)?.toDouble() ?? 0;

String _isoDay(Object? v) {
  final d = parseImportDate(v);
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

String _cellText(Object? v) {
  if (v == null) return '';
  if (v is double && v == v.truncateToDouble()) return v.toInt().toString();
  return '$v'.trim();
}

/// One line under the header, as `{header text: cell}` in column order, as a
/// row; null for a line that is not a holding (a total, a footer, a blank).
/// A figure the file leaves out is worked out from those it gives: the buy
/// price from what was invested, the last price from what it is worth now.
/// Web `toRow`.
HoldingImportRow? holdingRowFrom(List<(String, Object?)> cells) {
  final norm = <HoldingColumn, Object?>{};
  var fundFile = false;
  for (final (header, value) in cells) {
    if (isFundHeader(header)) fundFile = true;
    final key = holdingColumnOf(header);
    if (key != null && _cellText(norm[key]).isEmpty) norm[key] = value;
  }
  final symbol = _cellText(norm[HoldingColumn.symbol]);
  final name = _cellText(norm[HoldingColumn.name]);
  final asset = symbol.isNotEmpty ? symbol : name;
  final quantity = _figure(norm[HoldingColumn.quantity]);
  final invested = _figure(norm[HoldingColumn.invested]);
  final value = _figure(norm[HoldingColumn.value]);
  var price = _figure(norm[HoldingColumn.price]);
  var ltp = _figure(norm[HoldingColumn.ltp]);
  if (price == 0 && invested != 0 && quantity != 0) price = invested / quantity;
  if (ltp == 0 && value != 0 && quantity != 0) ltp = value / quantity;
  if (asset.isEmpty || isTotalLine(asset) || (quantity == 0 && price == 0)) {
    return null;
  }
  final isin = _cellText(norm[HoldingColumn.isin]).toUpperCase();
  final exchange = _cellText(norm[HoldingColumn.exchange]).toUpperCase();
  final action = _cellText(norm[HoldingColumn.action]);
  final tradeWord = RegExp(
    r'^(buy|sell|b|s|bought|sold|purchase|redeem|redemption)\b',
    caseSensitive: false,
  ).hasMatch(action);
  final kind =
      holdingKindOf(norm[HoldingColumn.kind]) ??
      (tradeWord ? null : holdingKindOf(action)) ??
      (isin.startsWith('INE')
          ? 'stock'
          : isin.isEmpty &&
                symbol.isEmpty &&
                (fundFile || looksLikeFundName(name))
          ? 'fund'
          : null);
  return HoldingImportRow(
    asset: asset,
    quantity: quantity,
    price: price,
    date: _isoDay(norm[HoldingColumn.date]),
    sell: RegExp(r'sell|sold|debit|out|withdraw|redeem|redemption|^s$')
        .hasMatch(action.toLowerCase()),
    name: name.isNotEmpty && name != symbol ? name : null,
    ltp: ltp > 0 ? ltp : null,
    invested: invested > 0 ? invested : null,
    isin: isin.isEmpty ? null : isin,
    exchange: exchange.isEmpty ? null : exchange,
    kind: kind,
    needsTicker: symbol.isEmpty && kind != 'fund' && !isin.startsWith('INF'),
  );
}

/// A holdings table or tradebook found anywhere in [table] (title rows and
/// account details above it are skipped), its rows read under its header.
/// Empty when no row reads as a holdings header.
List<HoldingImportRow> holdingRowsFromTable(List<List<Object?>> table) {
  final at = table.indexWhere(isHoldingsHeader);
  if (at < 0) return const [];
  final header = [for (final c in table[at]) _cellText(c)];
  final headerKey = header.map(holdingHeaderWords).join('|');
  final rows = <HoldingImportRow>[];
  for (final r in table.skip(at + 1)) {
    if (r.isEmpty) continue;
    // The header again (a second page, a second table) is not a row.
    if ([for (final c in r) holdingHeaderWords(_cellText(c))].join('|') ==
        headerKey) {
      continue;
    }
    final row = holdingRowFrom([
      for (var i = 0; i < header.length; i++)
        if (header[i].isNotEmpty) (header[i], i < r.length ? r[i] : null),
    ]);
    if (row != null) rows.add(row);
  }
  return rows;
}

/// The header cells FinRoot understood in [table], with what it took each
/// to mean, so the preview can say how the file was read.
List<(String, HoldingColumn)> holdingColumnsRead(List<List<Object?>> table) {
  final at = table.indexWhere(isHoldingsHeader);
  if (at < 0) return const [];
  final seen = <HoldingColumn>{};
  return [
    for (final c in table[at])
      if (holdingColumnOf(c) case final k? when seen.add(k)) (_cellText(c), k),
  ];
}

/// One holding: one per stock or fund, its quantity and average buy price
/// (web `ImportedHolding`).
class ImportedHolding {
  const ImportedHolding({
    required this.key,
    required this.isFund,
    required this.name,
    required this.qty,
    required this.avg,
    required this.invested,
    this.ticker,
    this.isin,
    this.ltp,
    this.since,
    this.lots,
    this.txns,
    this.currency = 'INR',
  });

  /// "NSE:ITC" for a share; the ISIN (or name) for a fund.
  final String key;
  final bool isFund;
  final String name;

  /// "NSE:ITC" — what live prices look up. Shares only.
  final String? ticker;
  final String? isin;
  final double qty;
  final double avg;
  final double invested;
  final double? ltp;

  /// When the open position was first bought (yyyy-mm-dd).
  final String? since;
  final List<HoldingLot>? lots;

  /// Every buy and sale of the open position, oldest first; only when every
  /// one has a date. Saved as fields._txns.
  final List<HoldingTxn>? txns;
  final String currency;

  /// What it is worth at the file's last price (else at cost).
  double get current => _round(qty * (ltp ?? avg), 2);
}

double _round(double v, [int dp = 4]) {
  var p = 1.0;
  for (var i = 0; i < dp; i++) {
    p *= 10;
  }
  return (v * p).round() / p;
}

String _keyOf(HoldingImportRow r) => r.isFund
    ? ((r.isin ?? '').isNotEmpty ? r.isin! : r.asset.trim().toUpperCase())
    : '${(r.exchange ?? 'NSE').isEmpty ? 'NSE' : (r.exchange ?? 'NSE').toUpperCase()}:'
          '${r.asset.trim().toUpperCase()}';

/// What a buy cost: the file's own total when it prints one (Kite's
/// "Invested" is exact where quantity × a 2-decimal average drifts by
/// paise), unless it is far from quantity × price.
double _costOf(HoldingImportRow r) {
  final calc = r.quantity * r.price;
  final inv = r.invested;
  if (inv == null || inv == 0) return calc;
  final near = (inv - calc).abs() <= (inv * 0.01 > 1 ? inv * 0.01 : 1);
  return r.price == 0 || near ? inv : calc;
}

final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Rows as the holdings they add up to (web `rowsToHoldings`): average
/// cost, oldest trade first — a buy adds quantity and cost, a sell takes
/// quantity off at the running average; a position sold to zero is closed.
List<ImportedHolding> rowsToHoldings(List<HoldingImportRow> rows) {
  final indexed = [for (var i = 0; i < rows.length; i++) (i, rows[i])];
  indexed.sort((a, b) {
    final x = a.$2.date, y = b.$2.date;
    if (x.isNotEmpty && y.isNotEmpty && x != y) return x.compareTo(y);
    return a.$1.compareTo(b.$1);
  });

  final order = <String>[];
  final acc = <String, _Acc>{};
  for (final (_, r) in indexed) {
    if (r.asset.trim().isEmpty || r.quantity <= 0) continue;
    final k = _keyOf(r);
    final a = acc.putIfAbsent(k, () {
      order.add(k);
      return _Acc(r);
    });
    if (r.sell) {
      final avg = a.qty > 0 ? a.cost / a.qty : 0.0;
      a.qty = (a.qty - r.quantity) < 0 ? 0 : a.qty - r.quantity;
      a.cost = avg * a.qty;
      a.txns.add(
        HoldingTxn(
          date: r.date,
          units: -r.quantity,
          amount: -jsDecimal(_round(r.quantity * r.price, 2)),
        ),
      );
      // Sold down to nothing: a later buy starts a new position and history.
      if (a.qty == 0) {
        a.since = null;
        a.txns = [];
      }
      var out = r.quantity;
      while (out > 1e-9 && a.queue.isNotEmpty) {
        final first = a.queue.first;
        final take = out < first.qty ? out : first.qty;
        out -= take;
        if (first.qty - take <= 1e-9) {
          a.queue.removeAt(0);
        } else {
          a.queue[0] = HoldingLot(
            date: first.date,
            qty: first.qty - take,
            cost: first.cost,
          );
        }
      }
    } else {
      if (a.qty == 0) a.since = r.date.isEmpty ? null : r.date;
      a.qty += r.quantity;
      a.cost += _costOf(r);
      a.queue.addAll(
        r.lots ?? [HoldingLot(date: r.date, qty: r.quantity, cost: r.price)],
      );
      a.txns.addAll(
        r.txns ??
            [
              HoldingTxn(
                date: r.date,
                units: r.quantity,
                amount: jsDecimal(_round(_costOf(r), 2)),
              ),
            ],
      );
    }
    if (r.ltp != null && r.ltp! > 0) a.ltp = r.ltp;
  }

  return [
    for (final k in order)
      if (acc[k]!.qty > 0) acc[k]!.toHolding(k),
  ];
}

class _Acc {
  _Acc(this.first);
  final HoldingImportRow first;
  double qty = 0;
  double cost = 0;
  double? ltp;
  String? since;
  final queue = <HoldingLot>[];
  var txns = <HoldingTxn>[];

  ImportedHolding toHolding(String key) {
    final fund = first.isFund;
    final cur = first.currency;
    return ImportedHolding(
      key: key,
      isFund: fund,
      name: (first.name ?? first.asset).trim(),
      ticker: fund ? null : key,
      isin: first.isin,
      qty: _round(qty),
      avg: _round(cost / qty),
      invested: _round(cost, 2),
      ltp: ltp,
      since: since,
      lots: queue.isNotEmpty && queue.every((l) => _isoDate.hasMatch(l.date))
          ? [
              for (final l in queue)
                HoldingLot(
                  date: l.date,
                  qty: _round(l.qty),
                  cost: _round(l.cost),
                ),
            ]
          : null,
      txns: txns.isNotEmpty && txns.every((t) => _isoDate.hasMatch(t.date))
          ? txnsByDate(txns)
          : null,
      currency: cur == 'USD' || cur == 'AED' ? cur : 'INR',
    );
  }
}

/// A UUID that is the same for the same text, byte for byte the web's
/// `stableUuid` (four FNV-1a passes, version 5) — so a file imported again,
/// on either app, updates the holdings it made instead of adding copies.
String stableUuid(String text) {
  final hex = StringBuffer();
  for (final seed in const [0x811c9dc5, 0x01000193, 0x9e3779b9, 0x85ebca6b]) {
    var h = seed;
    for (var i = 0; i < text.length; i++) {
      h ^= text.codeUnitAt(i);
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    hex.write(h.toRadixString(16).padLeft(8, '0'));
  }
  final s = hex.toString();
  final v = '5${s.substring(13, 16)}';
  final variant =
      ((int.parse(s[16], radix: 16) & 0x3) | 0x8).toRadixString(16) +
      s.substring(17, 20);
  return '${s.substring(0, 8)}-${s.substring(8, 12)}-$v-$variant-'
      '${s.substring(20, 32)}';
}

/// The brokers a holding can be filed under (web `BROKERS`).
const kHoldingBrokers = [
  'Zerodha',
  'Groww',
  'INDmoney',
  'Angel One',
  'Upstox',
  'Kuvera',
  'CoinSwitch',
  'Binance',
  'WazirX',
  'Other / Direct Holding',
];

/// The broker a file's name gives away (web `detectBrokerFromFilename`).
String? brokerFromFileName(String name) {
  final n = name.toLowerCase();
  if (n.contains('zerodha') || n.contains('kite')) return 'Zerodha';
  if (n.contains('groww')) return 'Groww';
  if (n.contains('indmoney') || n.contains('ind money')) return 'INDmoney';
  if (n.contains('angel')) return 'Angel One';
  if (n.contains('upstox')) return 'Upstox';
  if (n.contains('kuvera')) return 'Kuvera';
  if (n.contains('coinswitch')) return 'CoinSwitch';
  if (n.contains('binance')) return 'Binance';
  if (n.contains('wazirx')) return 'WazirX';
  return null;
}

/// The broker a header gives away: Kite's holdings download ("Instrument,
/// Qty., Avg. cost, … Cur. val") and Console's ("Quantity Available") are
/// Zerodha's.
String? brokerFromHeader(List<List<Object?>> table) {
  final at = table.indexWhere(isHoldingsHeader);
  if (at < 0) return null;
  final words = {for (final c in table[at]) holdingHeaderWords(_cellText(c))};
  if (words.containsAll(const ['instrument', 'qty', 'avg cost', 'cur val'])) {
    return 'Zerodha';
  }
  if (words.contains('quantity available')) return 'Zerodha';
  return null;
}

/// A number as JavaScript's `String(n)` writes it ("10", "2450.5"), so the
/// phone saves the same text the web does.
String jsNumber(double v) =>
    v == v.truncateToDouble() ? v.toInt().toString() : v.toString();

/// Money worked out as the web works it out, as the Decimal of exactly the
/// digits the web saves for it ([jsNumber]); kept exact from here on.
Decimal jsDecimal(double v) => Decimal.parse(jsNumber(v));

/// The `investments` row the web's `holdingToRecord` + `recordToRow` would
/// write for [h] — same id, fields and derived figures — so the web list,
/// this app and live prices read it like any other holding.
Map<String, dynamic> holdingToInvestmentRow(
  ImportedHolding h, {
  required String tenantId,
  String? broker,
  required String now,
}) {
  final filed = kHoldingBrokers.firstWhere(
    (b) => b.toLowerCase() == (broker ?? '').toLowerCase(),
    orElse: () => 'Other / Direct Holding',
  );
  // The web's `lotsField`, character for character. `_lots`: [date, qty,
  // unit cost] per purchase still held (the tax-harvest planner). `_txns`:
  // [date, units, amount] per buy (+) and sale (−), for XIRR (R6).
  final lots = <String, String>{
    if (h.lots?.isNotEmpty ?? false)
      '_lots':
          '[${[for (final l in h.lots!) '["${l.date}",${jsNumber(l.qty)},${jsNumber(l.cost)}]'].join(',')}]',
    if (h.txns?.isNotEmpty ?? false)
      '_txns':
          '[${[for (final t in h.txns!) '["${t.date}",${jsNumber(t.units)},${t.amount}]'].join(',')}]',
  };
  final base = <String, dynamic>{
    'id': stableUuid('import|$tenantId|$filed|${h.key}'),
    'tenant_id': tenantId,
    'currency': h.currency,
    'goal': null,
    'broker': filed,
    'mf_mode': null,
    'gold_type': null,
    'bond_freq': null,
    'saved_at': now,
  };
  if (h.isFund) {
    final nav = h.ltp ?? h.avg;
    return {
      ...base,
      'asset': 'mutual_funds',
      'fields': {
        'name': h.name,
        'scheme': h.name,
        'units': jsNumber(h.qty),
        'invested': jsNumber(h.invested),
        'nav': jsNumber(nav),
        if (h.isin != null) 'isin': h.isin,
        ...lots,
        '_import': '1',
      },
      'derived': {'avgNav': h.avg, 'currentValue': _round(h.qty * nav, 2)},
    };
  }
  return {
    ...base,
    'asset': 'stocks',
    'fields': {
      'name': h.name,
      'ticker': h.ticker ?? h.name,
      'qty': jsNumber(h.qty),
      'buy': jsNumber(h.avg),
      if (h.since != null) 'buy_date': h.since,
      if (h.ltp != null) 'current': jsNumber(_round(h.qty * h.ltp!, 2)),
      if (h.isin != null) 'isin': h.isin,
      ...lots,
      '_import': '1',
    },
    'derived': {'total': h.invested, 'avg': h.avg},
  };
}

/// A listing a symbol search found: `NSE:RELIANCE` and its company name.
typedef ShareHit = ({String ticker, String name});

/// Looks a share up by ISIN or by name. Empty when nothing is found (or
/// offline).
typedef ShareSearch = Future<List<ShareHit>> Function(String query);

/// A company name's first real word ("THE TATA POWER CO LTD" → "tata").
String _firstWord(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9& ]+'), ' ')
    .split(RegExp(r'\s+'))
    .firstWhere((w) => w.isNotEmpty && w != 'the', orElse: () => '');

/// Shares a file names but gives no symbol for (Groww's "Stock Name", a
/// depository statement) get their trading symbol, so live prices find
/// them — web `resolveIsinTickers` + `resolveNameTickers`. By ISIN when the
/// row has one, else by name, and then only a listing whose name starts with
/// the same word, so a near-miss never renames a holding. NSE first, then
/// BSE. A share that can't be found keeps its name; it can be edited later.
Future<List<HoldingImportRow>> resolveTickers(
  List<HoldingImportRow> rows,
  ShareSearch search,
) async {
  final out = [...rows];
  final todo = [
    for (var i = 0; i < out.length; i++)
      if (out[i].needsTicker &&
          ((out[i].isin ?? '').startsWith('INE') || out[i].isin == null))
        i,
  ];
  // A few at a time: one statement can hold dozens of shares.
  for (var k = 0; k < todo.length; k += 4) {
    await Future.wait([
      for (final i in todo.skip(k).take(4))
        () async {
          final r = out[i];
          final byIsin = r.isin != null;
          final query = byIsin ? r.isin! : (r.name ?? r.asset);
          final word = _firstWord(r.name ?? r.asset);
          if (!byIsin && word.isEmpty) return;
          var hits = await search(query);
          if (!byIsin) {
            hits = [
              for (final h in hits)
                if (_firstWord(h.name) == word) h,
            ];
          }
          final hit =
              hits.where((h) => h.ticker.startsWith('NSE:')).firstOrNull ??
              hits.where((h) => h.ticker.startsWith('BSE:')).firstOrNull;
          if (hit == null) return;
          final colon = hit.ticker.indexOf(':');
          out[i] = r.withTicker(
            hit.ticker.substring(colon + 1),
            hit.ticker.substring(0, colon),
            name: hit.name,
          );
        }(),
    ]);
  }
  return out;
}
