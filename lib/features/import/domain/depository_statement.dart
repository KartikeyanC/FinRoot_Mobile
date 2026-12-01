import 'holdings_import.dart';

/// An NSDL / CDSL Consolidated Account Statement — the monthly depository
/// statement listing every share and fund under a PAN: the demat accounts'
/// holdings and the mutual-fund folios — read as one row per security (web
/// `depositoryStatement.ts`).
///
/// Its tables differ between the two depositories and over the years (frozen,
/// pledged, lent and free-balance columns come and go), so a row is not read
/// by column position. Every holding line carries an ISIN and ends in numbers;
/// among those numbers are a quantity and a price whose product is the line's
/// value, and that is how they are told apart:
///
///   INE002A01018  RELIANCE INDUSTRIES LIMITED  10.000  0.000  0.000  2,945.10  29,451.00
///   INF879O01027  Parag Parikh Flexi Cap - Direct Growth  12345/67  1,000.000  85.00  60,000.00  85,000.00  25,000.00
///
/// A fund line has the amount invested between price and value; a share line
/// has no cost at all — a depository doesn't know what was paid — so shares
/// come in at today's price (no gain) until a buy price is added.
///
/// Pure: it reads text, so it is tested with text.

final _isin = RegExp(r'\b(IN[EF][A-Z0-9]{9})\b');
final _numeric = RegExp(r'^\(?-?[\d,]*\d(?:\.\d+)?\)?$');

double _num(String s) {
  final n = double.tryParse(s.replaceAll(RegExp(r'[(),]'), '')) ?? double.nan;
  return RegExp(r'^\(.*\)$').hasMatch(s) ? -n : n;
}

/// True for an NSDL / CDSL statement (and not a CAMS / KFintech one).
bool isDepositoryText(String text) =>
    RegExp(
      r'National Securities Depository|Central Depository Services|\bNSDL\b|\bCDSL\b',
      caseSensitive: false,
    ).hasMatch(text) &&
    _isin.hasMatch(text) &&
    !RegExp(r'Closing Unit Balance', caseSensitive: false).hasMatch(text);

/// "RELIANCE INDUSTRIES LIMITED#" → "RELIANCE INDUSTRIES LIMITED"; a folio number dropped.
String _cleanName(List<String> tokens) => tokens
    .where((t) => !RegExp(r'\d+/\d+').hasMatch(t))
    .join(' ')
    .replaceAll(RegExp(r'^[\s\-–|:]+|[\s\-–|:]+$'), '')
    .replaceAll(RegExp(r'[#*]+'), '')
    .replaceAll(RegExp(r'\s{2,}'), ' ')
    .trim();

/// Within a line's trailing numbers, the quantity, price and value: the latest
/// value that some earlier quantity × price makes (within 1%).
(int, int, int)? _qtyPriceValue(List<double> nums) {
  for (var k = nums.length - 1; k >= 2; k--) {
    final v = nums[k];
    if (v <= 0) continue;
    for (var j = k - 1; j >= 1; j--) {
      for (var i = j - 1; i >= 0; i--) {
        if (nums[i] > 0 &&
            nums[j] > 0 &&
            (nums[i] * nums[j] - v).abs() <= v * 0.01) {
          return (i, j, k);
        }
      }
    }
  }
  return null;
}

class _Holding {
  _Holding({
    required this.name,
    required this.quantity,
    required this.price,
    required this.isin,
    required this.ltp,
  });
  final String name;
  double quantity;
  double price;
  final String isin;
  final double ltp;
}

/// One row per ISIN found in [lines]; the same security in a second demat
/// account or folio is added into the first.
List<HoldingImportRow> parseDepositoryLines(List<String> lines) {
  final rows = <String, _Holding>{};
  for (final line in lines) {
    final m = _isin.firstMatch(line);
    if (m == null) continue;
    final isin = m[1]!;
    final tokens = line
        .substring(m.start + isin.length)
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    // The numbers the line ends in.
    var start = tokens.length;
    while (start > 0 && _numeric.hasMatch(tokens[start - 1])) {
      start--;
    }
    final tail = tokens.sublist(start).map(_num).toList();
    final hit = _qtyPriceValue(tail);
    if (hit == null) continue;
    final (i, j, k) = hit;
    // A short whole number before the quantity belongs to the name ("Nifty
    // 50"); zero columns and long ones (a folio number) don't.
    final nameTokens = [
      ...tokens.sublist(0, start),
      ...tokens
          .sublist(start, start + i)
          .where((t) => RegExp(r'^\d{1,4}$').hasMatch(t) && _num(t) != 0),
    ];
    final name = _cleanName(nameTokens);
    final qty = tail[i];
    final price = tail[j];
    final value = tail[k];
    final fund = isin.startsWith('INF');
    // A fund line's amount invested sits between its price and its value.
    final between = tail.sublist(j + 1, k).where((v) => v > 0).toList();
    final invested = fund && between.isNotEmpty ? between.last : value;

    final prev = rows[isin];
    if (prev != null) {
      // The same security in a second demat account or folio.
      final cost = prev.quantity * prev.price + invested;
      prev.quantity += qty;
      prev.price = cost / prev.quantity;
      continue;
    }
    rows[isin] = _Holding(
      name: name.isEmpty ? isin : name,
      quantity: qty,
      price: invested / qty,
      isin: isin,
      ltp: price,
    );
  }
  return [
    for (final h in rows.values)
      HoldingImportRow(
        asset: h.name,
        name: h.name,
        quantity: h.quantity,
        price: h.price,
        isin: h.isin,
        ltp: h.ltp,
        // A share is named, not symbolled: its ticker is looked up by ISIN.
        exchange: h.isin.startsWith('INF') ? null : 'NSE',
        needsTicker: h.isin.startsWith('INE'),
      ),
  ];
}
