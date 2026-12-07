// Reads an NPS statement (Protean CRA or KFintech CRA transaction statement /
// holding statement) into the figures FinRoot keeps. Pure.
//
// The web app has the same reader (src/lib/retirement/npsStatement.ts); both
// run the shared vectors (test/fixtures/doc_vectors.json).

import '../../documents/domain/doc_text.dart';

class NpsRead {
  const NpsRead({
    required this.pran,
    required this.name,
    required this.value,
    required this.tier1,
    required this.tier2,
    required this.contribution,
    required this.withdrawal,
    required this.xirr,
    required this.asOf,
  });

  final String? pran;
  final String? name;

  /// Value of the holdings (all tiers) as at [asOf].
  final double? value;
  final double? tier1;
  final double? tier2;

  /// What was paid in, less what was taken out.
  final double? contribution;
  final double? withdrawal;
  final double? xirr;
  final String? asOf;

  /// The same shape as the web's NpsRead.
  Map<String, Object?> toJson() => {
    'pran': pran,
    'name': name,
    'value': value,
    'tier1': tier1,
    'tier2': tier2,
    'contribution': contribution,
    'withdrawal': withdrawal,
    'xirr': xirr,
    'asOf': asOf,
  };
}

final List<Label> _labels = [
  Label(
    'value',
    r'(?:total\s+)?value\s+of\s+(?:your\s+)?holdings?|(?:total\s+)?holding\s+value|current\s+(?:valuation|value)|market\s+value',
  ),
  Label('contribution', r'total\s+contributions?'),
  Label('withdrawal', r'total\s+withdrawals?'),
  Label('gain', r'notional\s+gain\s*/?\s*loss|gain\s*/\s*loss'),
  Label('xirr', r'return\s+on\s+investment|\bxirr\b'),
];

final _pranRe = RegExp(
  r'\bPRAN\b\s*(?:no\.?|number)?\s*[:\-]?\s*(\d{12})\b',
  caseSensitive: false,
);
final _nameRe = RegExp(
  r"subscriber(?:'s)?\s+name\s*[:\-]\s*([A-Za-z][A-Za-z .]+?)\s*(?:$|\bPRAN\b)",
  caseSensitive: false,
  multiLine: true,
);
final _tierRe = RegExp(r'\btier[\s-]*(ii|2|i|1)\b', caseSensitive: false);
final _tierValueWords = RegExp(r'value|holding|total', caseSensitive: false);
final _secondTier = RegExp(r'^(ii|2)$', caseSensitive: false);
final _percent = RegExp(r'\d+(?:\.\d+)?\s*%');
final _asOn = RegExp(r'as\s+on', caseSensitive: false);
final _asOnWhat = RegExp(
  r'holding|value|valuation|contribution',
  caseSensitive: false,
);
final _statementDate = RegExp(
  r'statement\s+date|as\s+on',
  caseSensitive: false,
);

/// Reads an NPS statement's text ([input] is a String or a List of lines).
NpsRead readNpsStatement(Object input) {
  final lines = docLines(input);
  final all = lines.join('\n');
  final pran = _pranRe.firstMatch(all)?.group(1);
  final name = _nameRe.firstMatch(all)?.group(1)?.trim();

  // Tier values: "Tier I ... 4,56,789.00" / "Tier II ... 12,000.00".
  double? tier1;
  double? tier2;
  for (final line in lines) {
    final m = _tierRe.firstMatch(line);
    if (m == null || !_tierValueWords.hasMatch(line)) continue;
    final big = amountsIn(line.substring(m.end)).where((a) => a.value >= 1);
    if (big.isEmpty) continue;
    final money = big.last.value;
    if (_secondTier.hasMatch(m.group(1)!)) {
      tier2 ??= money;
    } else {
      tier1 ??= money;
    }
  }

  final found = labelledText(lines, _labels);
  double? money(String key) {
    final v = found[key];
    if (v == null || v.isEmpty) return null;
    for (final a in amountsIn(v.replaceAll(_percent, ' '))) {
      if (a.value >= 0) return a.value;
    }
    return null;
  }

  // Tier values, when given, add up to the whole; else the summary's value.
  final value = tier1 != null || tier2 != null
      ? round2((tier1 ?? 0) + (tier2 ?? 0))
      : money('value');

  // The date the values are "as on".
  String? asOnLine;
  for (final l in lines) {
    if (_asOn.hasMatch(l) && _asOnWhat.hasMatch(l)) {
      asOnLine = l;
      break;
    }
  }
  if (asOnLine == null) {
    for (final l in lines) {
      if (_statementDate.hasMatch(l)) {
        asOnLine = l;
        break;
      }
    }
  }
  final asOnDates = asOnLine == null ? const <FoundDate>[] : datesIn(asOnLine);
  final asOf = asOnDates.isEmpty ? null : asOnDates.last.iso;

  return NpsRead(
    pran: pran,
    name: name,
    value: value,
    tier1: tier1,
    tier2: tier2,
    contribution: money('contribution'),
    withdrawal: money('withdrawal'),
    xirr: firstPercent(found['xirr']),
    asOf: asOf,
  );
}

final _pranWord = RegExp(r'\bPRAN\b', caseSensitive: false);
final _npsWords = RegExp(
  r'\bNPS\b|national\s+pension|tier\s*(?:i|1)\b|central\s+recordkeeping|\bCRA\b',
  caseSensitive: false,
);

/// True when the text looks like an NPS statement.
bool isNpsStatementText(String text) =>
    _pranWord.hasMatch(text) && _npsWords.hasMatch(text);
