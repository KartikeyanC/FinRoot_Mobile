// Small readers for the text of a document: amounts, dates and "label: value"
// pairs, whether the value sits after the label or on the line below a row of
// labels. Shared by the policy, EPF passbook and NPS statement readers.
//
// The web app has the same code (src/lib/documents/docText.ts) and both run
// the shared vectors (test/fixtures/doc_vectors.json), so keep the two in step.

const Map<String, int> _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'sept': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
  'january': 1,
  'february': 2,
  'march': 3,
  'april': 4,
  'june': 6,
  'july': 7,
  'august': 8,
  'september': 9,
  'october': 10,
  'november': 11,
  'december': 12,
};

/// JavaScript's `Math.round`: halves go up (towards +infinity), so -2.5 → -2.
/// Dart's `round()` takes halves away from zero, which differs for negatives.
double jsRound(double x) {
  if (!x.isFinite) return x;
  final f = x.floorToDouble();
  return x - f >= 0.5 ? f + 1 : f;
}

/// `Math.round(x * 100) / 100`, as the web does it.
double round2(double x) => jsRound(x * 100) / 100;

/// A number as JavaScript's `String(n)` prints it: 12 not 12.0, 12.5, -0 → "0".
String jsNumberText(num n) {
  final d = n.toDouble();
  if (d == 0) return '0';
  if (d.isFinite && d == d.truncateToDouble() && d.abs() < 1e21) {
    return d.toInt().toString();
  }
  return d.toString();
}

/// [s].slice(a, b) with JavaScript's clamping (b may run past the end).
String _slice(String s, int a, [int? b]) {
  final len = s.length;
  final start = a.clamp(0, len);
  final end = (b ?? len).clamp(start, len);
  return s.substring(start, end);
}

final _spaceRun = RegExp(r'[\t ]+');
final _doubleSpace = RegExp(r' {2,}');
final _newline = RegExp(r'\r?\n');

/// Spaces tidied: tabs and runs of spaces become one space, ends trimmed.
String tidy(String line) =>
    line.replaceAll(_spaceRun, ' ').replaceAll(_doubleSpace, ' ').trim();

/// Every line tidied, empty ones dropped. A page's text with tabs works too.
List<String> docLines(Object input) {
  final List<String> raw;
  if (input is String) {
    raw = input.split(_newline);
  } else if (input is List) {
    raw = [for (final l in input.cast<String>()) ...l.split(_newline)];
  } else {
    throw ArgumentError.value(input, 'input', 'a String or a List<String>');
  }
  return raw.map(tidy).where((l) => l.isNotEmpty).toList();
}

final _amountRe = RegExp(
  r'(?:(?:rs\.?|inr|₹)\s*)?(\d{1,3}(?:,\d{2,3})+(?:\.\d+)?|\d+(?:\.\d+)?)(\s*(?:/-))?(?:\s*(lakhs?|lacs?|crores?|cr\b|l\b))?',
  caseSensitive: false,
);
final _moneyMark = RegExp(r'^(rs|inr|₹)', caseSensitive: false);
final _joinedBefore = RegExp(r'[/\-.\w]');
final _dateAfter = RegExp(r'^[/\-]\d');
final _percentAfter = RegExp(r'^%');
final _spacedPercentAfter = RegExp(r'^\s*%');
final _letterAfter = RegExp(r'^[A-Za-z]');
final _year = RegExp(r'^(19|20)\d{2}$');

/// One amount found in a piece of text.
class FoundAmount {
  const FoundAmount({
    required this.value,
    required this.index,
    required this.end,
    required this.hadMark,
  });

  final double value;
  final int index;
  final int end;

  /// "Rs", "₹", "/-", a lakh/crore word or Indian commas said it is money.
  final bool hadMark;
}

/// Amounts in a piece of text, in order: "1,23,456.78", "Rs. 5,000/-",
/// "₹ 12,345", "5 Lakh", "1.5 crore". A bare year, a date's parts and a
/// percentage are skipped.
List<FoundAmount> amountsIn(String text) {
  final out = <FoundAmount>[];
  for (final m in _amountRe.allMatches(text)) {
    final start = m.start;
    final end = m.end;
    final whole = m.group(0)!;
    final digits = m.group(1)!;
    final slashDash = m.group(2);
    final unitWord = m.group(3);
    final before = _slice(text, start - 1 < 0 ? 0 : start - 1, start);
    final after = _slice(text, end, end + 1);
    // Part of a date (01/04/2025, 01-04-2025, 2025-04-01) or of a code (ABC123).
    if (_joinedBefore.hasMatch(before) && !_moneyMark.hasMatch(whole)) continue;
    if (_dateAfter.hasMatch(_slice(text, end, end + 2)) && slashDash == null) {
      continue;
    }
    if (_percentAfter.hasMatch(after) ||
        _spacedPercentAfter.hasMatch(_slice(text, end, end + 3))) {
      continue;
    }
    if (_letterAfter.hasMatch(after) && unitWord == null) continue;
    var value = double.tryParse(digits.replaceAll(',', ''));
    if (value == null || !value.isFinite) continue;
    final unit = (unitWord ?? '').toLowerCase();
    if (unit.startsWith('l')) {
      value *= 100000;
    } else if (unit.startsWith('c')) {
      value *= 10000000;
    }
    final hadMark =
        _moneyMark.hasMatch(whole) ||
        slashDash != null ||
        unit.isNotEmpty ||
        digits.contains(',');
    // A lone 4-digit year with nothing to say it is money.
    if (!hadMark && _year.hasMatch(digits)) continue;
    out.add(
      FoundAmount(
        value: round2(value),
        index: start,
        end: end,
        hadMark: hadMark,
      ),
    );
  }
  return out;
}

/// A day, as yyyy-mm-dd, if the numbers make a real date.
String? _iso(int y, int m, int d) {
  if (y < 100) y += 2000;
  if (y < 1950 || y > 2150 || m < 1 || m > 12 || d < 1) return null;
  final days = DateTime.utc(y, m + 1, 0).day;
  if (d > days) return null;
  return '$y-${'$m'.padLeft(2, '0')}-${'$d'.padLeft(2, '0')}';
}

final _dateRe = RegExp(
  r'\b(\d{4})-(\d{1,2})-(\d{1,2})\b|\b(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})\b|\b(\d{1,2})(?:st|nd|rd|th)?[\s-]+([A-Za-z]{3,9})[,\s-]+(\d{2,4})\b|\b([A-Za-z]{3,9})\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(\d{4})\b',
);

/// One date found in a piece of text.
class FoundDate {
  const FoundDate({required this.iso, required this.index, required this.end});

  final String iso;
  final int index;
  final int end;
}

/// Dates in a piece of text, in order, day first (Indian style).
List<FoundDate> datesIn(String text) {
  final out = <FoundDate>[];
  int n(Match m, int g) => int.parse(m.group(g)!);
  for (final m in _dateRe.allMatches(text)) {
    String? v;
    if (m.group(1) != null) {
      v = _iso(n(m, 1), n(m, 2), n(m, 3));
    } else if (m.group(4) != null) {
      v = _iso(n(m, 6), n(m, 5), n(m, 4));
    } else if (m.group(7) != null) {
      final mon = _months[m.group(8)!.toLowerCase()];
      v = mon != null ? _iso(n(m, 9), mon, n(m, 7)) : null;
    } else if (m.group(10) != null) {
      final mon = _months[m.group(10)!.toLowerCase()];
      v = mon != null ? _iso(n(m, 12), mon, n(m, 11)) : null;
    }
    if (v != null) out.add(FoundDate(iso: v, index: m.start, end: m.end));
  }
  return out;
}

final _monthWordRe = RegExp(r'\b([A-Za-z]{3,9})[-\s/]+(\d{4})\b');
final _monthNumberRe = RegExp(r'\b(\d{1,2})[/-](\d{4})\b');

/// "Jan-2025", "January 2025", "01/2025", "012025" → "2025-01".
String? monthIn(String text) {
  final w = _monthWordRe.firstMatch(text);
  if (w != null) {
    final mon = _months[w.group(1)!.toLowerCase()];
    if (mon != null) return '${w.group(2)}-${'$mon'.padLeft(2, '0')}';
  }
  final d = _monthNumberRe.firstMatch(text);
  if (d != null) {
    final mon = int.parse(d.group(1)!);
    if (mon >= 1 && mon <= 12) {
      return '${d.group(2)}-${d.group(1)!.padLeft(2, '0')}';
    }
  }
  return null;
}

/// A label to look for: [key] names the value, [re] finds the label's words.
/// The pattern is always matched without regard to case.
class Label {
  Label(this.key, String pattern) : re = RegExp(pattern, caseSensitive: false);

  final String key;
  final RegExp re;
}

class _Span {
  const _Span(this.index, this.end);
  final int index;
  final int end;
  int get length => end - index;
}

class _Hit {
  const _Hit(this.label, this.at);
  final Label label;
  final _Span at;
}

/// Where a label sits in a line, if it does.
_Span? _labelAt(String line, Label label) {
  final m = label.re.firstMatch(line);
  return m == null ? null : _Span(m.start, m.end);
}

final _joinAfterLabel = RegExp(r'^\s*(?:\([^)]*\))?\s*(?:[:\-–=|]\s*)+');
final _noteAfterLabel = RegExp(r'^\s*(?:\([^)]*\))\s*[:\-–]?\s*');

/// The text after a label on its own line, without the ":" or "-" that joins them.
String _afterLabel(String line, int end) => _slice(
  line,
  end,
).replaceFirst(_joinAfterLabel, '').replaceFirst(_noteAfterLabel, '').trim();

/// A stable sort (JavaScript's `Array.prototype.sort` is stable; Dart's is not
/// promised to be), so ties keep the order they came in.
List<T> _stableSorted<T>(Iterable<T> items, int Function(T a, T b) compare) {
  final indexed = items.toList().asMap().entries.toList()
    ..sort((a, b) {
      final c = compare(a.value, b.value);
      return c != 0 ? c : a.key - b.key;
    });
  return [for (final e in indexed) e.value];
}

final _parenNote = RegExp(r'\([^)]*\)');
final _digit = RegExp(r'\d');

/// The value for each label. Two layouts are read:
/// - "Label: value" on one line (the value can also start the next line when
///   the label's line ends at the label);
/// - a row of two or more labels with their values on the line below, in the
///   same order ("Sum Insured  Premium  Policy Period" / "5,00,000  12,345  ...").
/// The first line that gives a label a value wins.
Map<String, String> labelledText(List<String> lines, List<Label> labels) {
  final out = <String, String>{};
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final hits = _stableSorted([
      for (final l in labels)
        if (!out.containsKey(l.key))
          if (_labelAt(line, l) case final at?) _Hit(l, at),
    ], (a, b) => a.at.index - b.at.index);
    if (hits.isEmpty) continue;
    // Drop a label found inside another (e.g. "premium" inside "total premium").
    final distinct = <_Hit>[];
    for (var k = 0; k < hits.length; k++) {
      final h = hits[k];
      var inside = false;
      for (var j = 0; j < hits.length; j++) {
        final o = hits[j];
        if (j != k &&
            o.at.index <= h.at.index &&
            o.at.end >= h.at.end &&
            o.at.length > h.at.length) {
          inside = true;
          break;
        }
      }
      if (!inside) distinct.add(h);
    }
    if (distinct.length >= 2) {
      // Is the line only labels? Then the values are on the next line.
      var rest = line;
      for (final h in _stableSorted(
        distinct,
        (a, b) => b.at.index - a.at.index,
      )) {
        rest = _slice(rest, 0, h.at.index) + _slice(rest, h.at.end);
      }
      // Dates, "(in Rs.)" and similar notes may sit among the labels.
      final bare = rest.replaceAll(_parenNote, ' ');
      var noDates = bare;
      for (final d in datesIn(bare).reversed) {
        noDates = '${_slice(noDates, 0, d.index)} ${_slice(noDates, d.end)}';
      }
      if (!_digit.hasMatch(noDates) && i + 1 < lines.length) {
        final cells = splitCells(lines[i + 1], distinct.length);
        if (cells.length == distinct.length) {
          for (var k = 0; k < distinct.length; k++) {
            if (cells[k].isNotEmpty) out[distinct[k].label.key] = cells[k];
          }
          continue;
        }
      }
    }
    for (var k = 0; k < distinct.length; k++) {
      final h = distinct[k];
      final stop = k + 1 < distinct.length
          ? distinct[k + 1].at.index
          : line.length;
      var value = _afterLabel(_slice(line, 0, stop), h.at.end);
      if (value.isEmpty &&
          k == distinct.length - 1 &&
          i + 1 < lines.length &&
          !_hasAnyLabel(lines[i + 1], labels)) {
        value = lines[i + 1];
      }
      if (value.isNotEmpty) out[h.label.key] = value;
    }
  }
  return out;
}

bool _hasAnyLabel(String line, List<Label> labels) =>
    labels.any((l) => _labelAt(line, l) != null);

class _Token {
  _Token(this.text, this.index, this.end);
  String text;
  final int index;
  int end;
}

final _percentRe = RegExp(r'\d+(?:\.\d+)?\s*%');
final _periodJoin = RegExp(r'^\s*(?:to|till|-|–)\s*$', caseSensitive: false);
final _cellSplit = RegExp(r'\s*\|\s*|\s{2,}');

/// A value row cut into [n] cells: amounts, dates, percentages and words
/// each become one cell, so "5,00,000 12,345.00 01/04/2025 to 31/03/2026"
/// gives three cells for three labels (the period keeps both dates).
List<String> splitCells(String line, int n) {
  final tokens = <_Token>[];
  final taken = <_Span>[];
  bool free(int a, int b) => !taken.any((t) => a < t.end && b > t.index);
  for (final d in datesIn(line)) {
    tokens.add(_Token(line.substring(d.index, d.end), d.index, d.end));
    taken.add(_Span(d.index, d.end));
  }
  for (final m in _percentRe.allMatches(line)) {
    if (free(m.start, m.end)) {
      tokens.add(_Token(m.group(0)!, m.start, m.end));
      taken.add(_Span(m.start, m.end));
    }
  }
  for (final a in amountsIn(line)) {
    if (free(a.index, a.end)) {
      tokens.add(_Token(line.substring(a.index, a.end).trim(), a.index, a.end));
      taken.add(_Span(a.index, a.end));
    }
  }
  final sorted = _stableSorted(tokens, (a, b) => a.index - b.index);
  // Two dates joined by "to" make one period cell.
  final merged = <_Token>[];
  for (final t in sorted) {
    final prev = merged.isEmpty ? null : merged.last;
    if (prev != null &&
        _periodJoin.hasMatch(_slice(line, prev.end, t.index)) &&
        datesIn(prev.text).isNotEmpty &&
        datesIn(t.text).isNotEmpty) {
      prev.text = _slice(line, prev.index, t.end);
      prev.end = t.end;
    } else {
      merged.add(_Token(t.text, t.index, t.end));
    }
  }
  if (merged.length == n) return [for (final t in merged) t.text];
  // Else words split on two or more spaces or a "|".
  final parts = line
      .split(_cellSplit)
      .map((p) => p.trim())
      .where((p) => p.isNotEmpty)
      .toList();
  return parts.length == n ? parts : [for (final t in merged) t.text];
}

/// The first amount in a value, or null. With [min], smaller numbers are skipped.
double? firstAmount(String? text, [double min = 0]) {
  if (text == null || text.isEmpty) return null;
  for (final a in amountsIn(text)) {
    if (a.value >= min) return a.value;
  }
  return null;
}

/// The first date in a value, or null.
String? firstDate(String? text) {
  if (text == null || text.isEmpty) return null;
  final d = datesIn(text);
  return d.isEmpty ? null : d.first.iso;
}

final _firstPercentRe = RegExp(r'(\d+(?:\.\d+)?)\s*%');

/// The first percentage in a value, or null.
double? firstPercent(String? text) {
  if (text == null || text.isEmpty) return null;
  final m = _firstPercentRe.firstMatch(text);
  return m == null ? null : double.parse(m.group(1)!);
}
