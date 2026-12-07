import 'holdings_import.dart';
import 'import_rows.dart' show parseImportDate;

/// A CAMS / KFintech Consolidated Account Statement (CAS) — the one PDF that
/// lists every mutual fund a PAN holds, whichever app or AMC it was bought
/// through — read as one row per fund (web `casStatement.ts`).
///
/// Each scheme in the statement is a block:
///
///   H03 - HDFC Flexi Cap Fund - Direct Plan - Growth - ISIN: INF179K01UT0(Advisor: DIRECT) …
///   01-Jan-2024  Purchase - via Internet  5,000.00  4.762  1,050.00  4.762
///   …
///   Closing Unit Balance: 120.345  NAV on 31-Oct-2026: INR 1,800.50
///   Total Cost Value: 1,50,000.00  Market Value on 31-Oct-2026: INR 2,16,682.05
///
/// so a fund is found by its ISIN and read up to the next one: the closing
/// units, the NAV, and what it cost. The row is shaped like a single buy of
/// the closing units at the average cost, which is exactly what
/// rowsToHoldings needs to make the holding — the INF ISIN marks it a fund.
///
/// Pure: it reads text, so it is tested with text; the PDF reader supplies it.

double _num(String? s) {
  final n = double.tryParse((s ?? '').replaceAll(RegExp(r'[,\s]'), ''));
  return n == null || n.isNaN ? 0 : n;
}

const _numP = r'(-?[\d,]+(?:\.\d+)?)';
const _dateP = r'(\d{1,2}-[A-Za-z]{3}-\d{4})';

String _isoDay(String s) {
  final d = parseImportDate(s);
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}';
}

/// True when the text reads as a CAS rather than a broker statement.
bool isCasText(String text) =>
    RegExp(
      r'Consolidated Account Statement',
      caseSensitive: false,
    ).hasMatch(text) ||
    (RegExp(r'ISIN\s*:\s*INF', caseSensitive: false).hasMatch(text) &&
        RegExp(r'Closing Unit Balance', caseSensitive: false).hasMatch(text));

/// "H03 - HDFC Flexi Cap Fund - Direct Plan - Growth (formerly …) -" → the plain name.
String _cleanName(String raw) => raw
    .replaceAll(RegExp(r'\(\s*formerly[^)]*\)', caseSensitive: false), '')
    .replaceAll(
      RegExp(r'\(\s*(?:non[- ]?demat|demat)\s*\)', caseSensitive: false),
      '',
    )
    // the scheme code
    .replaceFirst(RegExp(r'^\s*[A-Z0-9]{1,10}\s*-\s*(?=[A-Za-z])'), '')
    .replaceFirst(RegExp(r'[\s-]+$'), '')
    .replaceAll(RegExp(r'\s{2,}'), ' ')
    .trim();

final _isinRe = RegExp(r'ISIN\s*:\s*(INF[A-Z0-9]{9})', caseSensitive: false);
final _isinAt = RegExp(r'-?\s*ISIN\s*:', caseSensitive: false);
final _periodRe = RegExp('$_dateP${r'\s+To\s+'}$_dateP', caseSensitive: false);
final _closingRe = RegExp(
  '${r'Closing\s+Unit\s+Balance\s*:?\s*'}$_numP',
  caseSensitive: false,
);
final _navRe = RegExp(
  '${r'NAV\s+on\s+'}$_dateP${r'\s*:?\s*(?:INR|Rs\.?|₹)?\s*'}$_numP',
  caseSensitive: false,
);
final _costRe = RegExp(
  '${r'Cost\s+Value\s*:?\s*(?:INR|Rs\.?|₹)?\s*'}$_numP',
  caseSensitive: false,
);
final _marketRe = RegExp(
  '${r'(?:Market\s+Value|Valuation)\s+on\s+'}$_dateP'
  '${r'\s*:?\s*(?:INR|Rs\.?|₹)?\s*'}$_numP',
  caseSensitive: false,
);
final _firstDateRe = RegExp('${r'^\s*'}$_dateP', multiLine: true);
final _openingRe = RegExp(
  r'Opening\s+Unit\s+Balance\s*:?\s*([\d,]+(?:\.\d+)?)',
  caseSensitive: false,
);
final _headerRe = RegExp(
  r'Folio|PAN\s*:|Mutual Fund$|Balance|Value',
  caseSensitive: false,
);
final _nameWordRe = RegExp(r'fund|plan|scheme|etf|fof', caseSensitive: false);

class _Fund {
  _Fund({
    required this.date,
    required this.asset,
    required this.quantity,
    required this.price,
    required this.ltp,
    required this.lots,
    required this.txns,
    required this.isin,
  });
  String date;
  final String asset;
  double quantity;
  double price;
  final double? ltp;
  List<HoldingLot>? lots;
  List<HoldingTxn>? txns;
  final String isin;
}

/// [lines] is the statement's text one line per entry, in reading order.
/// Funds with no units left (redeemed in full) are left out.
List<HoldingImportRow> parseCasLines(List<String> lines) {
  final rows = <String, _Fund>{};
  // "01-Apr-2024 To 31-Oct-2026": units held before the period began were
  // bought before its first day — the date their opening balance is given.
  var periodStart = '';
  for (final l in lines) {
    final p = _periodRe.firstMatch(l);
    if (p != null) {
      periodStart = _isoDay(p[1]!);
      break;
    }
  }

  // Where each scheme starts: the line carrying its ISIN.
  final starts = [
    for (var i = 0; i < lines.length; i++)
      if (_isinRe.hasMatch(lines[i])) i,
  ];
  for (var n = 0; n < starts.length; n++) {
    final start = starts[n];
    final end = n + 1 < starts.length ? starts[n + 1] : lines.length;
    final line = lines[start];
    final isin = _isinRe.firstMatch(line)![1]!.toUpperCase();

    // The name sits before "ISIN:"; a long one wraps, leaving only its tail
    // ("Direct Growth") here — that borrows the line above, unless the line
    // above is a header (folio, the AMC's name) or the previous fund's figures.
    var name = line.substring(0, _isinAt.firstMatch(line)!.start);
    final above = start >= 1 ? lines[start - 1].trim() : '';
    final wrapped = above.endsWith('-') || !_nameWordRe.hasMatch(name);
    if (wrapped && above.isNotEmpty && !_headerRe.hasMatch(above)) {
      name = '$above $name';
    }
    name = _cleanName(name);

    final body = lines.sublist(start + 1, end).join('\n');
    final units = _num(_closingRe.firstMatch(body)?[1]);
    if (units <= 0) continue;

    final nav = _num(_navRe.firstMatch(body)?[2]);
    final cost = _num(_costRe.firstMatch(body)?[1]);
    final market = _num(_marketRe.firstMatch(body)?[2]);
    final ltp = nav != 0 ? nav : (market != 0 ? market / units : 0.0);
    // An older statement may give no cost: the fund then shows at today's
    // value, no gain, rather than not at all.
    final invested = cost != 0
        ? cost
        : market != 0
        ? market
        : units * ltp;

    // The first transaction's date is when the holding began.
    final first = _firstDateRe.firstMatch(body)?[1];
    final history = _purchaseLots(body, periodStart, units, invested);
    final lots = history?.lots;
    final txns = history?.txns;

    final prev = rows[isin];
    if (prev != null) {
      // The same fund in a second folio: one holding, units and cost added.
      final totalCost = prev.quantity * prev.price + invested;
      prev.quantity += units;
      prev.price = totalCost / prev.quantity;
      // Each folio is its own queue; together they are kept only when both are known.
      prev.lots = prev.lots != null && lots != null
          ? [...prev.lots!, ...lots]
          : null;
      prev.txns = prev.txns != null && txns != null
          ? txnsByDate([...prev.txns!, ...txns])
          : null;
      if (first != null &&
          (prev.date.isEmpty || _isoDay(first).compareTo(prev.date) < 0)) {
        prev.date = _isoDay(first);
      }
      continue;
    }
    rows[isin] = _Fund(
      date: first != null ? _isoDay(first) : '',
      asset: name.isEmpty ? isin : name,
      quantity: units,
      price: invested / units,
      ltp: ltp != 0 ? ltp : null,
      lots: lots,
      txns: txns,
      isin: isin,
    );
  }
  return [
    for (final f in rows.values)
      HoldingImportRow(
        asset: f.asset,
        quantity: f.quantity,
        price: f.price,
        date: f.date,
        ltp: f.ltp,
        isin: f.isin,
        lots: f.lots,
        txns: f.txns,
      ),
  ];
}

class _Lot {
  _Lot(this.date, this.qty, this.cost);
  final String date;
  double qty;
  double cost;
}

/// "1,600.00" → 1600; "(1,600.00)" and "-1,600.00" → -1600.
double _signed(String s) {
  final n = _num(s.replaceAll(RegExp(r'[()]'), ''));
  return RegExp(r'^\(.*\)$').hasMatch(s.trim()) ? -n.abs() : n;
}

const _amtP = r'(\(?-?[\d,]+\.\d+\)?)';

/// DATE  description  amount  units  price  unit-balance
final _txRe = RegExp(
  '${r'^\s*'}$_dateP${r'\s+.*?\s'}$_amtP${r'\s+'}$_amtP'
  '${r'\s+[\d,]+\.\d+\s+'}$_amtP${r'\s*$'}',
  caseSensitive: false,
);

/// The purchases still held, oldest first — what the tax-harvest planner needs.
/// Units below zero on a line are a redemption or switch-out, taken from the
/// oldest purchase first, as the law requires. Units held when the period
/// began are one lot dated its first day, costed as whatever the statement's
/// cost value leaves over. Null when the lots don't come back to the closing
/// balance: a statement read wrong is better left without them.
///
/// Also every purchase and redemption, in statement order (R6): what XIRR
/// needs. The opening balance is one purchase on the period's first day, at
/// the cost the lots worked out for it.
({List<HoldingLot> lots, List<HoldingTxn>? txns})? _purchaseLots(
  String body,
  String periodStart,
  double closing,
  double cost,
) {
  final queue = <_Lot>[];
  // (day, units, amount): units and amount below zero for a redemption.
  final txns = <(String, double, double)>[];
  final opening = _num(_openingRe.firstMatch(body)?[1]);
  if (opening > 0) {
    if (periodStart.isEmpty) return null;
    queue.add(_Lot(periodStart, opening, double.nan));
  }
  for (final line in body.split('\n')) {
    final m = _txRe.firstMatch(line);
    if (m == null) continue;
    final units = _signed(m[3]!);
    final amount = _signed(m[2]!).abs();
    if (units > 0) {
      queue.add(_Lot(_isoDay(m[1]!), units, amount / units));
      txns.add((_isoDay(m[1]!), units, amount));
      continue;
    }
    txns.add((_isoDay(m[1]!), units, -amount));
    var out = -units;
    while (out > 1e-6 && queue.isNotEmpty) {
      final take = out < queue[0].qty ? out : queue[0].qty;
      queue[0].qty -= take;
      out -= take;
      if (queue[0].qty <= 1e-6) queue.removeAt(0);
    }
  }
  final held = queue.fold<double>(0, (s, l) => s + l.qty);
  final tol = 0.002 > closing * 0.001 ? 0.002 : closing * 0.001;
  if (queue.isEmpty || (held - closing).abs() > tol) return null;
  final opener = queue.where((l) => l.cost.isNaN).firstOrNull;
  if (opener != null) {
    final left =
        cost -
        queue.fold<double>(
          0,
          (s, l) => identical(l, opener) ? s : s + l.qty * l.cost,
        );
    if (!(left >= 0)) return null;
    opener.cost = left / opener.qty;
  }
  final lots = [
    for (final l in queue)
      HoldingLot(
        date: l.date,
        qty: (l.qty * 1000).round() / 1000,
        cost: l.cost,
      ),
  ];
  if (opening > 0) {
    // Opening units all redeemed since: what they cost is nowhere in the
    // statement, and a sale with no purchase would make the return look far
    // better than it was. Keep the lots; the return falls back to them.
    if (opener == null) return (lots: lots, txns: null);
    // The opening units at the cost per unit the lots left them.
    txns.insert(0, (
      periodStart,
      opening,
      (opening * opener.cost * 100).round() / 100,
    ));
  }
  return (
    lots: lots,
    txns: [
      for (final (date, units, amount) in txns)
        HoldingTxn(
          date: date,
          units: (units * 1000).round() / 1000,
          amount: jsDecimal(amount),
        ),
    ],
  );
}
