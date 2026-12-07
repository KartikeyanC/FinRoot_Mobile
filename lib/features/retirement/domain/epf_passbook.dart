// Reads an EPF member passbook: the PDF from passbook.epfindia.gov.in, or the
// text of that page as the phone's in-app browser shows it. Pure.
//
// The web app has the same reader (src/lib/retirement/epfPassbook.ts); both
// run the shared vectors (test/fixtures/doc_vectors.json).

import '../../documents/domain/doc_text.dart';

class EpfContribution {
  const EpfContribution({
    required this.month,
    required this.employee,
    required this.employer,
    required this.pension,
  });

  /// yyyy-mm.
  final String month;
  final double employee;
  final double employer;
  final double pension;

  Map<String, Object?> toJson() => {
    'month': month,
    'employee': employee,
    'employer': employer,
    'pension': pension,
  };
}

/// How the balance was found.
enum EpfSource { closing, summed, none }

class EpfRead {
  const EpfRead({
    required this.uan,
    required this.memberId,
    required this.memberName,
    required this.establishment,
    required this.employee,
    required this.employer,
    required this.pension,
    required this.balance,
    required this.asOf,
    required this.source,
    required this.contributions,
    required this.lastContribution,
  });

  final String? uan;
  final String? memberId;
  final String? memberName;
  final String? establishment;

  /// Employee share, employer share and pension (EPS), as at [asOf].
  final double employee;
  final double employer;
  final double pension;

  /// Employee + employer: what can be withdrawn. Pension is separate.
  final double balance;
  final String? asOf;
  final EpfSource source;
  final List<EpfContribution> contributions;
  final EpfContribution? lastContribution;

  /// The same shape as the web's EpfRead.
  Map<String, Object?> toJson() => {
    'uan': uan,
    'memberId': memberId,
    'memberName': memberName,
    'establishment': establishment,
    'employee': employee,
    'employer': employer,
    'pension': pension,
    'balance': balance,
    'asOf': asOf,
    'source': source.name,
    'contributions': [for (final c in contributions) c.toJson()],
    'lastContribution': lastContribution?.toJson(),
  };
}

typedef _Three = (double, double, double);

final _bracketYear = RegExp(r'\[\s*\d{4}\s*\]');
final _bareYear = RegExp(r'\b(?:19|20)\d{2}\b');

/// The last three amounts on a line: employee, employer, pension.
_Three? _threeAmounts(String line) {
  // Drop the dates first so "31/03/2025" never reads as money.
  var t = line;
  for (final d in datesIn(line).reversed) {
    t = '${t.substring(0, d.index)} ${t.substring(d.end)}';
  }
  t = t.replaceAll(_bracketYear, ' ').replaceAll(_bareYear, ' ');
  final a = [for (final x in amountsIn(t)) x.value];
  if (a.length < 2) return null;
  if (a.length == 2) return (a[0], a[1], 0);
  return (a[a.length - 3], a[a.length - 2], a[a.length - 1]);
}

_Three _sum3(_Three x, _Three y, [int sign = 1]) =>
    (x.$1 + sign * y.$1, x.$2 + sign * y.$2, x.$3 + sign * y.$3);

String? _lastIso(String line) {
  final d = datesIn(line);
  return d.isEmpty ? null : d.last.iso;
}

final _uanRe = RegExp(
  r'\bUAN\b\s*(?:no\.?|number)?\s*[:\-]?\s*(\d{12})\b',
  caseSensitive: false,
);
final _memberIdRe = RegExp(
  r'member\s*id(?:\s*/\s*name)?\s*[:\-]?\s*([A-Z]{5}\d{17}|[A-Z]{2}[A-Z]{3}\d{7}\d{3}\d{7})',
  caseSensitive: false,
);
final _memberNameSlashRe = RegExp(
  r'member\s*id\s*/\s*name\s*[:\-]?\s*[A-Z0-9]+\s*/\s*([A-Za-z][A-Za-z .]+?)\s*$',
  caseSensitive: false,
  multiLine: true,
);
final _memberNameRe = RegExp(
  r'member\s*name\s*[:\-]\s*([A-Za-z][A-Za-z .]+?)\s*$',
  caseSensitive: false,
  multiLine: true,
);
final _establishmentSlashRe = RegExp(
  r'establishment\s*id\s*/\s*name\s*[:\-]?\s*[A-Z0-9]+\s*/\s*(.+?)\s*$',
  caseSensitive: false,
  multiLine: true,
);
final _establishmentRe = RegExp(
  r'establishment\s*name\s*[:\-]\s*(.+?)\s*$',
  caseSensitive: false,
  multiLine: true,
);
final _contributionRow = RegExp(
  r'\bcont(?:ribution)?\.?\s+for\b|\bCR\b',
  caseSensitive: false,
);
final _notContributionRow = RegExp(
  r'total|closing|opening|\bOB\b|int\.?\s+updated',
  caseSensitive: false,
);
final _closingRow = RegExp(r'closing\s+balance', caseSensitive: false);
final _openingRow = RegExp(r'\bOB\b|opening\s+balance', caseSensitive: false);
final _obMark = RegExp(r'\bOB\b', caseSensitive: false);
final _yearContribRow = RegExp(
  r'total\s+contributions?\s+for\s+the\s+year',
  caseSensitive: false,
);
final _transferInRow = RegExp(
  r'total\s+transfer[-\s]?ins?',
  caseSensitive: false,
);
final _withdrawalRow = RegExp(r'total\s+withdrawals?', caseSensitive: false);
final _interestRow = RegExp(
  r'^int\.?\s+updated|interest\s+(?:credited|updated)',
  caseSensitive: false,
);

String? _group1(RegExp re, String text) => re.firstMatch(text)?.group(1);

String? _firstWhere(List<String> lines, bool Function(String l) test) {
  for (final l in lines) {
    if (test(l)) return l;
  }
  return null;
}

/// Reads a passbook's text ([input] is a String or a List of lines).
EpfRead readEpfPassbook(Object input) {
  final lines = docLines(input);
  final all = lines.join('\n');

  final uan = _group1(_uanRe, all);
  final memberId = _group1(_memberIdRe, all)?.toUpperCase();
  final memberName =
      _group1(_memberNameSlashRe, all)?.trim() ??
      _group1(_memberNameRe, all)?.trim();
  final establishment =
      _group1(_establishmentSlashRe, all)?.trim() ??
      _group1(_establishmentRe, all)?.trim();

  // Monthly contribution rows: "Jan-2025 15-02-2025 CR Cont. For Due-Month 022025 15,000 15,000 1,800 550 1,250".
  final contributions = <EpfContribution>[];
  for (final line in lines) {
    if (!_contributionRow.hasMatch(line)) continue;
    if (_notContributionRow.hasMatch(line)) continue;
    final month = monthIn(line);
    final three = _threeAmounts(line);
    if (month == null || three == null) continue;
    contributions.add(
      EpfContribution(
        month: month,
        employee: three.$1,
        employer: three.$2,
        pension: three.$3,
      ),
    );
  }

  var source = EpfSource.none;
  _Three totals = (0, 0, 0);
  String? asOf;

  final closing = lines.where(_closingRow.hasMatch).toList();
  if (closing.isNotEmpty) {
    // Several years or member ids: the latest date wins; a tie adds up (one per member id).
    final read = <(String?, _Three)>[
      for (final l in closing)
        if (_threeAmounts(l) case final v?) (_lastIso(l), v),
    ];
    if (read.isNotEmpty) {
      String? latest;
      for (final r in read) {
        final date = r.$1;
        if (date != null && (latest == null || date.compareTo(latest) > 0)) {
          latest = date;
        }
      }
      final pick = latest != null
          ? read.where((r) => r.$1 == latest).toList()
          : [read.last];
      for (final r in pick) {
        totals = _sum3(totals, r.$2);
      }
      asOf = latest;
      source = EpfSource.closing;
    }
  }

  if (source == EpfSource.none) {
    // No closing balance yet (the year's interest isn't in): opening + this
    // year's contributions + transfers in − withdrawals + interest.
    final ob = _firstWhere(lines, _openingRow.hasMatch);
    final contrib = _firstWhere(lines, _yearContribRow.hasMatch);
    final transferIn = _firstWhere(lines, _transferInRow.hasMatch);
    final withdrawn = _firstWhere(lines, _withdrawalRow.hasMatch);
    final interest = _firstWhere(
      lines,
      (l) => _interestRow.hasMatch(l) && !_obMark.hasMatch(l),
    );
    final parts = [
      for (final l in [ob, contrib, transferIn, interest])
        l != null ? _threeAmounts(l) : null,
    ];
    final minus = withdrawn != null ? _threeAmounts(withdrawn) : null;
    if (parts.any((p) => p != null) || contributions.isNotEmpty) {
      for (final p in parts) {
        if (p != null) totals = _sum3(totals, p);
      }
      if (contrib == null && contributions.isNotEmpty) {
        for (final c in contributions) {
          totals = _sum3(totals, (c.employee, c.employer, c.pension));
        }
      }
      if (minus != null) totals = _sum3(totals, minus, -1);
      source = EpfSource.summed;
      final lastRow = contributions.isEmpty ? null : contributions.last;
      asOf = lastRow != null
          ? '${lastRow.month}-01'
          : (ob != null ? _lastIso(ob) : null);
      if (lastRow != null) {
        final ym = lastRow.month.split('-').map(int.parse).toList();
        final end = DateTime.utc(ym[0], ym[1] + 1, 0);
        asOf =
            '${'${end.year}'.padLeft(4, '0')}-'
            '${'${end.month}'.padLeft(2, '0')}-'
            '${'${end.day}'.padLeft(2, '0')}';
      }
    }
  }

  final employee = round2(totals.$1);
  final employer = round2(totals.$2);
  final pension = round2(totals.$3);
  return EpfRead(
    uan: uan,
    memberId: memberId,
    memberName: memberName,
    establishment: establishment,
    employee: employee,
    employer: employer,
    pension: pension,
    balance: round2(employee + employer),
    asOf: asOf,
    source: source,
    contributions: contributions,
    lastContribution: contributions.isEmpty ? null : contributions.last,
  );
}

final _epfWords = RegExp(
  r"member\s+passbook|employees'?\s+provident\s+fund|epfo|\bUAN\b",
  caseSensitive: false,
);
final _epfShares = RegExp(r'employee|employer|pension', caseSensitive: false);

/// True when the text looks like an EPF passbook.
bool isEpfPassbookText(String text) =>
    _epfWords.hasMatch(text) && _epfShares.hasMatch(text);
