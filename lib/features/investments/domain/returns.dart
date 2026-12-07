import 'dart:convert';
import 'dart:math' as math;

/// Returns on holdings, and the same money in the Nifty 50 (R6, Fold parity
/// #39–#41).
///
/// Pure. The web app has the TypeScript twin (src/lib/returns/returns.ts);
/// both read the same vectors, byte-identical in the two apps
/// (test/fixtures/returns_vectors.json here), so a change there is a change
/// here too.
///
/// Vocabulary:
///   * a TRADE is money into a holding (amount > 0, a buy) or out of it
///     (amount < 0, a sale's proceeds), on a date;
///   * a holding's trades come from, in order of preference: the buys and
///     sells an imported CAS or tradebook listed (fields._txns), the
///     purchases still held (fields._lots), or one buy of what it cost on its
///     buy date;
///   * its RETURN is XIRR, the yearly rate that makes those trades and
///     today's value worth nothing net — or, when the first trade is less
///     than a year old, the plain gain on what went in;
///   * the BENCHMARK is the same trades made in the Nifty 50 on the same
///     days: each buy buys index "units" at that day's close, each sale sells
///     them, and what is left is valued at today's index.
///
/// Rates and the index are doubles (they are ratios, not money); amounts come
/// in and go out rounded to the paisa exactly as the web does.

class Trade {
  const Trade(this.date, this.amount);

  /// yyyy-mm-dd.
  final String date;
  final double amount;

  @override
  bool operator ==(Object other) =>
      other is Trade && other.date == date && other.amount == amount;

  @override
  int get hashCode => Object.hash(date, amount);

  @override
  String toString() => 'Trade($date, $amount)';
}

enum ReturnKind { xirr, absolute }

class ReturnFigure {
  const ReturnFigure(this.kind, this.pct);
  final ReturnKind kind;

  /// Percent, 2 places: a yearly rate for [ReturnKind.xirr], the plain gain
  /// for [ReturnKind.absolute].
  final double pct;

  /// "+12.40% a year" or "-3.00%" — the web's figureText.
  String get text {
    final body = '${pct >= 0 ? '+' : ''}${pct.toStringAsFixed(2)}%';
    return kind == ReturnKind.xirr ? '$body a year' : body;
  }
}

/// Daily closes, stored as the first date, the day gaps between closes (the
/// first gap is 0) and the closes.
class IndexSeries {
  IndexSeries({required this.start, required this.gaps, required this.closes});

  factory IndexSeries.fromJson(Map<String, dynamic> j) => IndexSeries(
    start: j['start'] as String,
    gaps: [for (final g in j['gaps'] as List) (g as num).toInt()],
    closes: [for (final c in j['closes'] as List) (c as num).toDouble()],
  );

  final String start;
  final List<int> gaps;
  final List<double> closes;

  late final List<int> _days = () {
    final out = <int>[];
    var day = epochDay(start);
    for (var i = 0; i < gaps.length; i++) {
      day += i == 0 ? 0 : gaps[i];
      out.add(day);
    }
    return out;
  }();

  late final List<double> _closes = closes.sublist(
    0,
    math.min(closes.length, _days.length),
  );
}

final _iso = RegExp(r'^\d{4}-\d{2}-\d{2}$');
bool isIsoDate(String s) => _iso.hasMatch(s);

/// Days since 1970-01-01 for a yyyy-mm-dd date, timezone-free.
int epochDay(String iso) =>
    DateTime.parse('${iso}T00:00:00Z').millisecondsSinceEpoch ~/ 86400000;

String _isoOfDay(int day) => DateTime.fromMillisecondsSinceEpoch(
  day * 86400000,
  isUtc: true,
).toIso8601String().substring(0, 10);

/// JavaScript's Math.round(v * 100) / 100 — half up, toward +∞ — so both
/// apps land on the same paisa.
double round2(double v) => (v * 100 + 0.5).floorToDouble() / 100;

/// A date [days] after [iso].
String addDays(String iso, int days) => _isoOfDay(epochDay(iso) + days);

/// The yearly rate r (percent, 2 places) at which the flows sum to zero.
/// Money put in is negative, money out (and the value today) positive. Null
/// when there is no money both ways, or no rate between −99.99 % and
/// +10 000 % fits. Bisection, the same steps as the web.
double? xirr(List<Trade> flows) {
  final pts = [
    for (final f in flows)
      if (isIsoDate(f.date) && f.amount.isFinite && f.amount != 0)
        (day: epochDay(f.date), amount: f.amount),
  ];
  if (!pts.any((p) => p.amount < 0) || !pts.any((p) => p.amount > 0)) {
    return null;
  }
  final t0 = pts.map((p) => p.day).reduce(math.min);
  double npv(double r) {
    var s = 0.0;
    for (final p in pts) {
      s += p.amount / math.pow(1 + r, (p.day - t0) / 365);
    }
    return s;
  }

  var lo = -0.9999;
  var hi = 10.0;
  var fLo = npv(lo);
  var fHi = npv(hi);
  if (fLo * fHi > 0) {
    hi = 100;
    fHi = npv(hi);
    if (fLo * fHi > 0) return null;
  }
  for (var i = 0; i < 200; i++) {
    final mid = (lo + hi) / 2;
    final fMid = npv(mid);
    if (fMid == 0) {
      lo = hi = mid;
      break;
    }
    if (fLo * fMid < 0) {
      hi = mid;
    } else {
      lo = mid;
      fLo = fMid;
    }
  }
  return round2(((lo + hi) / 2) * 100);
}

List<List<dynamic>> _rowsOf(Object? raw) {
  if (raw is! String || raw.isEmpty) return const [];
  try {
    final v = jsonDecode(raw);
    return v is List
        ? [
            for (final r in v)
              if (r is List) r,
          ]
        : const [];
  } catch (_) {
    return const [];
  }
}

double _num(Object? v) {
  if (v is num) return v.toDouble();
  return double.tryParse('${v ?? ''}') ?? double.nan;
}

/// [iso] moved [n] calendar months on, the day kept or clamped to the
/// month's end.
String addMonths(String iso, int n) {
  final p = iso.split('-').map(int.parse).toList();
  final total = p[0] * 12 + (p[1] - 1) + n;
  final year = total ~/ 12;
  final month = total % 12 + 1;
  final last = DateTime.utc(year, month + 1, 0).day;
  final day = math.min(p[2], last);
  return '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

List<Trade> _sorted(List<Trade> ts) =>
    [...ts]..sort((a, b) => a.date.compareTo(b.date));

/// A holding's trades, oldest first. [invested] is what it cost, used only
/// for the fallback. No dated trade → [] (no return can be worked out).
///
/// [sipUntil]: the holding is a SIP added by hand, whose buy date is the
/// first instalment and whose cost is everything paid so far; its cost is
/// spread evenly over one instalment a month up to [sipUntil] (an estimate).
List<Trade> tradesOf(
  Map<String, dynamic> fields,
  double invested, {
  String? sipUntil,
}) {
  final txns =
      [
            for (final r in _rowsOf(fields['_txns']))
              Trade(
                '${r.isNotEmpty ? r[0] ?? '' : ''}',
                r.length > 2 ? _num(r[2]) : double.nan,
              ),
          ]
          .where((t) => isIsoDate(t.date) && t.amount.isFinite && t.amount != 0)
          .toList();
  if (txns.isNotEmpty) return _sorted(txns);

  final lots =
      [
            for (final r in _rowsOf(fields['_lots']))
              Trade(
                '${r.isNotEmpty ? r[0] ?? '' : ''}',
                r.length > 2 ? _num(r[1]) * _num(r[2]) : double.nan,
              ),
          ]
          .where((t) => isIsoDate(t.date) && t.amount.isFinite && t.amount > 0)
          .toList();
  if (lots.isNotEmpty) {
    return _sorted([for (final t in lots) Trade(t.date, round2(t.amount))]);
  }

  final raw = '${fields['buy_date'] ?? ''}';
  final date = raw.length >= 10 ? raw.substring(0, 10) : raw;
  if (!isIsoDate(date) || !(invested > 0)) return const [];
  if (sipUntil != null && isIsoDate(sipUntil) && date.compareTo(sipUntil) < 0) {
    final dates = <String>[];
    for (var k = 0; k < 1200; k++) {
      final d = addMonths(date, k);
      if (d.compareTo(sipUntil) > 0) break;
      dates.add(d);
    }
    if (dates.length > 1) {
      final each = round2(invested / dates.length);
      return [
        for (var i = 0; i < dates.length; i++)
          Trade(
            dates[i],
            i < dates.length - 1
                ? each
                : round2(invested - each * (dates.length - 1)),
          ),
      ];
    }
  }
  return [Trade(date, round2(invested))];
}

/// The return on [trades] now worth [current] on [asOf]. Null without a buy.
ReturnFigure? returnOf(List<Trade> trades, double current, String asOf) {
  final dated = trades
      .where(
        (t) =>
            isIsoDate(t.date) && t.date.compareTo(asOf) <= 0 && t.amount != 0,
      )
      .toList();
  final bought = dated.fold<double>(
    0,
    (s, t) => t.amount > 0 ? s + t.amount : s,
  );
  if (bought <= 0 || !(current >= 0)) return null;
  final first = dated.map((t) => epochDay(t.date)).reduce(math.min);
  if (epochDay(asOf) - first < 365) {
    final sold = dated.fold<double>(
      0,
      (s, t) => t.amount < 0 ? s - t.amount : s,
    );
    return ReturnFigure(
      ReturnKind.absolute,
      round2((current + sold - bought) / bought * 100),
    );
  }
  final pct = xirr([
    for (final t in dated) Trade(t.date, -t.amount),
    Trade(asOf, current),
  ]);
  return pct == null ? null : ReturnFigure(ReturnKind.xirr, pct);
}

/// The index on [date]: the last close on or before it. After the last
/// bundled close, a straight line to [live] on [asOf] when today's value is
/// known, else the last close. Null before the series begins.
double? indexOn(IndexSeries series, String date, {String? asOf, double? live}) {
  if (!isIsoDate(date)) return null;
  final days = series._days;
  final closes = series._closes;
  if (days.isEmpty) return null;
  final d = epochDay(date);
  if (d < days.first) return null;
  final lastDay = days.last;
  final lastClose = closes.last;
  if (d > lastDay) {
    if (live != null && live > 0 && asOf != null && isIsoDate(asOf)) {
      final end = epochDay(asOf);
      if (end > lastDay) {
        final t = math.min(1.0, (d - lastDay) / (end - lastDay));
        return lastClose + (live - lastClose) * t;
      }
    }
    return lastClose;
  }
  var lo = 0;
  var hi = days.length - 1;
  while (lo < hi) {
    final mid = (lo + hi + 1) >> 1;
    if (days[mid] <= d) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return closes[lo];
}

/// What [trades] would be worth on [asOf] had each been made in the index on
/// its own day. Null when a trade is older than the series.
double? benchmarkValue(
  List<Trade> trades,
  IndexSeries series,
  String asOf, {
  double? live,
}) {
  var units = 0.0;
  for (final t in trades) {
    if (!isIsoDate(t.date) || t.date.compareTo(asOf) > 0 || t.amount == 0) {
      continue;
    }
    final px = indexOn(series, t.date, asOf: asOf, live: live);
    if (px == null || px == 0) return null;
    units = math.max(0, units + t.amount / px);
  }
  final today = indexOn(series, asOf, asOf: asOf, live: live);
  return today == null || today == 0 ? null : round2(units * today);
}

class Comparison {
  const Comparison({this.yours, this.index, this.indexValue});
  final ReturnFigure? yours;
  final ReturnFigure? index;
  final double? indexValue;
}

/// Your return and the index's, on the same trades.
Comparison compareWithIndex(
  List<Trade> trades,
  double current,
  IndexSeries series,
  String asOf, {
  double? live,
}) {
  final yours = returnOf(trades, current, asOf);
  final indexValue = yours == null
      ? null
      : benchmarkValue(trades, series, asOf, live: live);
  return Comparison(
    yours: yours,
    index: indexValue == null ? null : returnOf(trades, indexValue, asOf),
    indexValue: indexValue,
  );
}

class MonthFlow {
  MonthFlow(this.month, {this.bought = 0, this.sold = 0});

  /// yyyy-mm.
  final String month;
  double bought;
  double sold;
}

/// Money in and out per month for the [months] months ending [asOf]'s
/// month, oldest first.
List<MonthFlow> monthlyFlows(
  List<Trade> trades,
  String asOf, {
  int months = 12,
}) {
  final p = asOf.split('-').map(int.parse).toList();
  final out = <MonthFlow>[];
  for (var i = months - 1; i >= 0; i--) {
    final total = p[0] * 12 + (p[1] - 1) - i;
    out.add(
      MonthFlow(
        '${total ~/ 12}-${(total % 12 + 1).toString().padLeft(2, '0')}',
      ),
    );
  }
  final at = {for (final f in out) f.month: f};
  for (final t in trades) {
    final f = isIsoDate(t.date) ? at[t.date.substring(0, 7)] : null;
    if (f == null) continue;
    if (t.amount > 0) {
      f.bought = round2(f.bought + t.amount);
    } else {
      f.sold = round2(f.sold - t.amount);
    }
  }
  return out;
}

class Ranked {
  const Ranked(this.id, this.figure);
  final String id;
  final ReturnFigure figure;
}

/// The best and worst holdings by return: up to [n] of each, never the same
/// holding in both. Ties go to the id, so the order never flickers.
({List<Ranked> best, List<Ranked> worst}) bestAndWorst(
  List<Ranked> items, {
  int n = 3,
}) {
  final sorted = [...items]
    ..sort((a, b) {
      final c = b.figure.pct.compareTo(a.figure.pct);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  final bestN = math.min(n, (sorted.length / 2).ceil());
  final worstN = math.min(n, sorted.length - bestN);
  return (
    best: sorted.sublist(0, bestN),
    worst: sorted.sublist(sorted.length - worstN).reversed.toList(),
  );
}
