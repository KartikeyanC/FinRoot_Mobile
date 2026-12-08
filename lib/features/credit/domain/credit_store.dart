// R10 (0.1.53). The workspace setting `credit_report`: the latest credit
// report read (from a PDF the person picked, or fetched through a bureau
// partner once that is switched on) and a short score history. No migration:
// it lives in tenant_settings like card_details. The person's name and PAN are
// never kept. The web reads and writes the same key
// (src/lib/credit/creditStore.ts); both run the "store" cases of the shared
// credit vectors.

import 'credit_report.dart';

const creditReportSettingKey = 'credit_report';

/// One score on one report date.
class ScorePoint {
  const ScorePoint({required this.date, required this.score, this.bureau});

  final String date;
  final num score;
  final Bureau? bureau;

  Map<String, Object?> toJson() => {
    'date': date,
    'score': score,
    'bureau': bureau,
  };
}

/// What the setting holds (null in Dart when nothing was saved).
class CreditReportSetting {
  const CreditReportSetting({
    required this.bureau,
    required this.score,
    required this.reportDate,
    required this.accounts,
    required this.source,
    required this.readAt,
    required this.history,
  });

  final Bureau? bureau;
  final num? score;
  final String? reportDate;
  final List<CreditAccount> accounts;

  /// "upload" or "partner".
  final String source;

  /// ISO time it was read.
  final String readAt;

  /// Oldest first, one point per report date and bureau, the last 24 kept.
  final List<ScorePoint> history;

  Map<String, Object?> toJson() => {
    'bureau': bureau,
    'score': score,
    'reportDate': reportDate,
    'accounts': [for (final a in accounts) a.toJson()],
    'source': source,
    'readAt': readAt,
    'history': [for (final p in history) p.toJson()],
  };
}

const _bureaus = {'cibil', 'experian', 'equifax', 'crif'};
final _isoDay = RegExp(r'^\d{4}-\d{2}-\d{2}$');

bool _isDate(Object? v) => v is String && _isoDay.hasMatch(v);
num? _num(Object? v) => v is num && v.isFinite ? v : null;
double? _dbl(Object? v) => _num(v)?.toDouble();
String? _str(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
Bureau? _bureau(Object? v) => v is String && _bureaus.contains(v) ? v : null;
final _fourDigits = RegExp(r'^\d{4}$');

CreditAccount? _account(Object? raw) {
  if (raw is! Map) return null;
  final lender = _str(raw['lender']);
  if (lender == null) return null;
  final typeLabel = _str(raw['typeLabel']);
  final kind = raw['kind'];
  final last4 = raw['last4'];
  return CreditAccount(
    lender: lender,
    kind: kind is String && kind.isNotEmpty ? kind : kindOf(typeLabel),
    typeLabel: typeLabel,
    last4: last4 is String && _fourDigits.hasMatch(last4) ? last4 : null,
    opened: _isDate(raw['opened']) ? raw['opened'] as String : null,
    closed: _isDate(raw['closed']) ? raw['closed'] as String : null,
    open: raw['open'] != false,
    sanctioned: _dbl(raw['sanctioned']),
    balance: _dbl(raw['balance']),
    overdue: _dbl(raw['overdue']),
    emi: _dbl(raw['emi']),
    tenureMonths: _num(raw['tenureMonths']),
  );
}

/// Reads the stored setting, keeping only what is well formed.
CreditReportSetting? parseCreditReport(Object? raw) {
  if (raw is! Map) return null;
  final score = _num(raw['score']);
  final history = <ScorePoint>[
    if (raw['history'] case final List<dynamic> list)
      for (final p in list)
        if (p is Map && _isDate(p['date']) && _num(p['score']) != null)
          ScorePoint(
            date: p['date'] as String,
            score: _num(p['score'])!,
            bureau: _bureau(p['bureau']),
          ),
  ];
  return CreditReportSetting(
    bureau: _bureau(raw['bureau']),
    score: score != null && score >= 300 && score <= 900 ? score : null,
    reportDate: _isDate(raw['reportDate']) ? raw['reportDate'] as String : null,
    accounts: [
      if (raw['accounts'] case final List<dynamic> list)
        for (final a in list) ?_account(a),
    ],
    source: raw['source'] == 'partner' ? 'partner' : 'upload',
    readAt: raw['readAt'] is String ? raw['readAt'] as String : '',
    history: history,
  );
}

/// The setting after a new read: it replaces the report, and its score joins
/// the history (a second read of the same date and bureau replaces that
/// point). [now] is an ISO time.
CreditReportSetting withReport(
  CreditReportSetting? prev,
  CreditReportRead read,
  String source,
  String now,
) {
  final date = read.reportDate ?? now.substring(0, 10);
  final kept = [
    for (final p in prev?.history ?? const <ScorePoint>[])
      if (!(p.date == date && p.bureau == read.bureau)) p,
    if (read.score != null)
      ScorePoint(date: date, score: read.score!, bureau: read.bureau),
  ];
  // A stable sort by date, as JavaScript's.
  final indexed = kept.asMap().entries.toList()
    ..sort((a, b) {
      final c = a.value.date.compareTo(b.value.date);
      return c != 0 ? c : a.key - b.key;
    });
  final history = [for (final e in indexed) e.value];
  return CreditReportSetting(
    bureau: read.bureau,
    score: read.score,
    reportDate: read.reportDate,
    accounts: read.accounts,
    source: source,
    readAt: now,
    history: history.length > 24
        ? history.sublist(history.length - 24)
        : history,
  );
}

/// The change since the previous point of the same bureau, or null.
num? scoreChange(CreditReportSetting? s) {
  if (s == null || s.score == null) return null;
  final same = s.history.where((p) => p.bureau == s.bureau).toList();
  return same.length >= 2
      ? same[same.length - 1].score - same[same.length - 2].score
      : null;
}
