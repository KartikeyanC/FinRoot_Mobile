/// Which holding a dividend came from, worked out from what is already saved.
///
/// A Dividend transaction's description names the company first — "Power
/// Finance Corporation · Tamilnad Mercantile Bank …6789", as a pasted or
/// shared dividend SMS is saved — and a holding has a ticker ("NSE:PFC") and
/// a name. Nothing is stored: deleting the transaction unlinks it, and
/// dividends saved before this existed link too.
///
/// The web works it out the same way (`src/lib/dividendLinks.ts`); keep the
/// two in step.
library;

import 'dart:math' as math;

import 'investment.dart';

/// Dividends received from one stock.
class DividendTotal {
  const DividendTotal({
    required this.total,
    required this.count,
    required this.last,
  });

  final double total;
  final int count;
  final DateTime last;
}

/// One Dividend-category income: what its description says, and the amount.
typedef DividendTxn = ({String description, double amount, DateTime date});

/// A held stock as [matchDividend] sees it: its key, bare ticker and name.
typedef DividendStock = ({String key, String symbol, String name});

/// Words that say nothing about which company paid.
const _filler = {
  'DIVIDEND', 'DIVIDENDS', 'DIV', 'INTERIM', 'FINAL', 'SPECIAL', 'FROM', //
  'THE', 'LTD', 'LIMITED', 'PVT', 'PRIVATE', 'RECEIVED', 'CREDITED', //
  'CREDIT', 'PAYOUT', 'NACH', 'ACH', 'ECS',
};

List<String> _words(String s) => s
    .toUpperCase()
    .replaceAll('&', ' & ')
    .replaceAll(RegExp(r'[^A-Z0-9&]+'), ' ')
    .trim()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty && !_filler.contains(w))
    .toList();

/// "NSE:PFC", "PFC.NS", "pfc" → "PFC".
String bareSymbol(String ticker) => ticker
    .trim()
    .toUpperCase()
    .replaceFirst(RegExp(r'^[A-Z]+:'), '')
    .replaceFirst(RegExp(r'\.(NS|BO|NSE|BSE)$'), '');

String _tickerOf(InvestmentRecord r) =>
    bareSymbol('${r.fields['ticker'] ?? r.fields['symbol'] ?? ''}');

/// The stock a holding is — its bare ticker, else its name — so every
/// purchase of one stock shares it. Null for anything that is not a share.
String? stockKeyOf(InvestmentRecord r) {
  if (r.asset != 'stocks') return null;
  final t = _tickerOf(r);
  if (t.isNotEmpty) return t;
  final n = _words('${r.fields['name'] ?? ''}').join(' ');
  return n.isEmpty ? null : n;
}

/// How many of the company's leading words spell [symbol], each giving a
/// prefix in order — PFC ← Power Finance Corporation (3), KARURVYSYA ← Karur
/// Vysya Bank (2), ABCAPITAL ← Aditya Birla Capital (3), ARE&M ← Amara Raja
/// Energy & Mobility (5) — or 0 when it cannot.
int symbolWordsUsed(String symbol, List<String> ws) {
  int go(int i, int w) {
    if (i == symbol.length) return w;
    if (w == ws.length) return 0;
    var best = 0;
    for (var p = math.min(ws[w].length, symbol.length - i); p >= 1; p--) {
      if (symbol.startsWith(ws[w].substring(0, p), i)) {
        best = math.max(best, go(i + p, w + 1));
      }
    }
    return best;
  }

  return symbol.length >= 2 ? go(0, 0) : 0;
}

/// The stock a dividend's description points at, or null when none or more
/// than one fits equally well. The part after " · " (the bank it reached) is
/// ignored — it would otherwise link a dividend paid into a TMB account to a
/// TMB holding.
String? matchDividend(String description, List<DividendStock> stocks) {
  final company = description.split(' · ').first;
  final ws = _words(company);
  final tokens = company.toUpperCase().split(RegExp(r'[^A-Z0-9&]+')).toSet();
  String? best;
  var bestScore = 0;
  var tie = false;
  for (final s in stocks) {
    var score = 0;
    if (s.symbol.isNotEmpty && tokens.contains(s.symbol)) {
      score = 100; // "PFC dividend"
    } else if (s.name.isNotEmpty && s.name == ws.join(' ')) {
      score = 90; // added by name
    } else if (s.symbol.isNotEmpty) {
      // Spelled from two or more words: one word alone would let
      // "Received" spell REC.
      final k = symbolWordsUsed(s.symbol, ws);
      score = k >= 2 ? k : 0;
    }
    if (score == 0) continue;
    if (score > bestScore) {
      best = s.key;
      bestScore = score;
      tie = false;
    } else if (score == bestScore && s.key != best) {
      tie = true;
    }
  }
  return tie ? null : best;
}

/// Dividends received per stock key (see [stockKeyOf]).
Map<String, DividendTotal> dividendsByStock(
  Iterable<DividendTxn> txns,
  List<InvestmentRecord> records,
) {
  final stocks = <String, DividendStock>{};
  for (final r in records) {
    final key = stockKeyOf(r);
    if (key == null || stocks.containsKey(key)) continue;
    stocks[key] = (
      key: key,
      symbol: _tickerOf(r),
      name: _words('${r.fields['name'] ?? ''}').join(' '),
    );
  }
  final out = <String, DividendTotal>{};
  if (stocks.isEmpty) return out;
  final list = stocks.values.toList();
  for (final t in txns) {
    final key = matchDividend(t.description, list);
    if (key == null) continue;
    final prev = out[key];
    out[key] = DividendTotal(
      total: (((prev?.total ?? 0) + t.amount) * 100).roundToDouble() / 100,
      count: (prev?.count ?? 0) + 1,
      last: prev != null && prev.last.isAfter(t.date) ? prev.last : t.date,
    );
  }
  return out;
}
