// R10 (0.1.53), Fold parity #35–37. Reads the text of a credit report a person
// downloaded themselves (CIBIL, Experian, Equifax or CRIF High Mark): the
// score, the report date, and each loan and card with its lender, type,
// balance, EMI and status. Pure: the caller reads the PDF on the device.
//
// The web app has the same reader (src/lib/credit/creditReport.ts) and both
// run the shared vectors (test/fixtures/credit_vectors.json), so keep the two
// in step.

import '../../documents/domain/doc_text.dart';

/// A bureau's wire name: "cibil", "experian", "equifax" or "crif".
typedef Bureau = String;

const kBureauNames = <String, String>{
  'cibil': 'CIBIL',
  'experian': 'Experian',
  'equifax': 'Equifax',
  'crif': 'CRIF High Mark',
};

/// The kinds of account, by wire name (the web's `CreditAccountKind`).
const kCreditKindLabels = <String, String>{
  'home': 'Home loan',
  'auto': 'Car loan',
  'two-wheeler': 'Two-wheeler loan',
  'personal': 'Personal loan',
  'education': 'Education loan',
  'gold': 'Gold loan',
  'business': 'Business loan',
  'consumer': 'Consumer loan',
  'credit-card': 'Credit card',
  'overdraft': 'Overdraft',
  'other': 'Loan',
};

/// "Home loan" for "home"; "Loan" for a kind this app does not know.
String creditKindLabel(String kind) => kCreditKindLabels[kind] ?? 'Loan';

/// One loan or card on a credit report.
class CreditAccount {
  const CreditAccount({
    required this.lender,
    required this.kind,
    this.typeLabel,
    this.last4,
    this.opened,
    this.closed,
    this.open = true,
    this.sanctioned,
    this.balance,
    this.overdue,
    this.emi,
    this.tenureMonths,
  });

  /// The full object, as stored or as the vectors write it.
  factory CreditAccount.fromJson(Map<String, dynamic> j) => CreditAccount(
    lender: j['lender'] as String,
    kind: j['kind'] as String? ?? kindOf(j['typeLabel'] as String?),
    typeLabel: j['typeLabel'] as String?,
    last4: j['last4'] as String?,
    opened: j['opened'] as String?,
    closed: j['closed'] as String?,
    open: j['open'] != false,
    sanctioned: (j['sanctioned'] as num?)?.toDouble(),
    balance: (j['balance'] as num?)?.toDouble(),
    overdue: (j['overdue'] as num?)?.toDouble(),
    emi: (j['emi'] as num?)?.toDouble(),
    tenureMonths: j['tenureMonths'] as num?,
  );

  final String lender;

  /// One of [kCreditKindLabels]' keys (a stored one is kept as it came).
  final String kind;

  /// The type as the report wrote it, tidied ("Housing Loan").
  final String? typeLabel;

  /// The account number's last four digits, when the report shows them.
  final String? last4;
  final String? opened;
  final String? closed;
  final bool open;

  /// Sanctioned amount, or the credit limit for a card.
  final double? sanctioned;
  final double? balance;
  final double? overdue;
  final double? emi;

  /// Whole months on a read; any number a stored value held.
  final num? tenureMonths;

  CreditAccount copyWith({String? kind}) => CreditAccount(
    lender: lender,
    kind: kind ?? this.kind,
    typeLabel: typeLabel,
    last4: last4,
    opened: opened,
    closed: closed,
    open: open,
    sanctioned: sanctioned,
    balance: balance,
    overdue: overdue,
    emi: emi,
    tenureMonths: tenureMonths,
  );

  Map<String, Object?> toJson() => {
    'lender': lender,
    'kind': kind,
    'typeLabel': typeLabel,
    'last4': last4,
    'opened': opened,
    'closed': closed,
    'open': open,
    'sanctioned': sanctioned,
    'balance': balance,
    'overdue': overdue,
    'emi': emi,
    'tenureMonths': tenureMonths,
  };
}

/// What reading a report found.
class CreditReportRead {
  const CreditReportRead({
    this.bureau,
    this.score,
    this.reportDate,
    this.name,
    this.accounts = const [],
  });

  factory CreditReportRead.fromJson(Map<String, dynamic> j) => CreditReportRead(
    bureau: j['bureau'] as String?,
    score: (j['score'] as num?)?.toInt(),
    reportDate: j['reportDate'] as String?,
    name: j['name'] as String?,
    accounts: [
      for (final a in (j['accounts'] as List? ?? const []))
        CreditAccount.fromJson(Map<String, dynamic>.from(a as Map)),
    ],
  );

  final Bureau? bureau;
  final int? score;
  final String? reportDate;
  final String? name;
  final List<CreditAccount> accounts;

  Map<String, Object?> toJson() => {
    'bureau': bureau,
    'score': score,
    'reportDate': reportDate,
    'name': name,
    'accounts': [for (final a in accounts) a.toJson()],
  };
}

/// A line that starts a new account: the lender's name.
final _lenderLabel = Label(
  'lender',
  r'member\s+name|lender(?:\s+name)?|institution(?:\s+name)?|credit\s+grantor|subscriber\s+name|bank\s+name',
);

final _accountLabels = <Label>[
  _lenderLabel,
  Label(
    'type',
    r'account\s+type|type\s+of\s+(?:loan|account)|loan\s+type|facility\s+type|\btype(?=\s*[:\-])',
  ),
  Label('number', r'account\s*(?:no\.?|number|#)|a\/c\s*(?:no\.?|number)'),
  Label(
    'opened',
    r'date\s+opened|opened\s+on|open(?:ing)?\s+date|date\s+of\s+opening|disbursed\s+(?:date|on)|date\s+disbursed|\bopened(?=\s*[:\-])',
  ),
  Label(
    'closed',
    r'date\s+closed|closed\s+on|closed?\s+date|date\s+of\s+closure|\bclosed(?=\s*[:\-])',
  ),
  Label('status', r'account\s+status|\bstatus(?=\s*[:\-])'),
  Label('openFlag', r'\bopen(?=\s*[:\-])'),
  Label(
    'sanctioned',
    r'sanction(?:ed)?(?:\s+(?:amt|amount))?|high\s+credit|disbursed\s+(?:amt|amount)|loan\s+amount|credit\s+limit',
  ),
  Label(
    'balance',
    r'current\s+(?:balance|bal\.?)|outstanding(?:\s+(?:balance|amount))?|\bbalance(?=\s*[:\-])',
  ),
  Label(
    'overdue',
    r'(?:amount|amt\.?)\s+overdue|overdue\s+amount|past\s+due\s+amount|\boverdue(?=\s*[:\-])',
  ),
  Label('emi', r'\bemi(?:\s+amount)?|install?ment\s+(?:amt\.?|amount)'),
  Label('tenure', r'(?:repayment\s+)?tenure|term\s*\(months\)'),
];

final _headerLabels = <Label>[
  Label(
    'reportDate',
    r'(?:report|generated|enquiry)\s+(?:date|on)|date\s+of\s+(?:report|issue)|as\s+on|control\s+number\s+date',
  ),
  Label('name', r'(?:consumer|customer|applicant)\s+name|^name(?=\s*[:\-])'),
];

RegExp _ci(String p) => RegExp(p, caseSensitive: false);

final _cibil = _ci('cibil|transunion');
final _experian = _ci('experian');
final _equifax = _ci('equifax');
final _crif = _ci(r'crif|high\s*mark');

/// The bureau, from the first lines if it is named there, else anywhere.
Bureau? bureauOf(List<String> lines) {
  Bureau? find(String text) {
    if (_cibil.hasMatch(text)) return 'cibil';
    if (_experian.hasMatch(text)) return 'experian';
    if (_equifax.hasMatch(text)) return 'equifax';
    if (_crif.hasMatch(text)) return 'crif';
    return null;
  }

  return find(lines.take(15).join(' ')) ?? find(lines.join(' '));
}

final _scoreLine = _ci('score');
final _notScore = _ci(
  r'range|ranges|between|\b300\s*(?:-|to|–)\s*900\b|version|factor|reason',
);
final _labelWord = _ci(r'[a-z]{4,}:');
final _threeDigits = RegExp(r'(?<![\d.,/-])(\d{3})(?![\d.,/%-])');

/// The credit score: a whole number from 300 to 900 on or just after a
/// "score" line.
int? scoreOf(List<String> lines) {
  for (var i = 0; i < lines.length; i++) {
    if (!_scoreLine.hasMatch(lines[i]) || _notScore.hasMatch(lines[i])) {
      continue;
    }
    final near = [
      lines[i],
      i + 1 < lines.length ? lines[i + 1] : '',
      i + 2 < lines.length ? lines[i + 2] : '',
    ];
    for (final line in near) {
      // As the web compares: by text, not by position.
      if (line != lines[i] &&
          (_notScore.hasMatch(line) || _labelWord.hasMatch(line))) {
        continue;
      }
      for (final m in _threeDigits.allMatches(line)) {
        final n = int.parse(m.group(1)!);
        if (n >= 300 && n <= 900) return n;
      }
    }
  }
  return null;
}

const _smallWords = {'of', 'and', 'the', 'for', '&'};

/// Lender initials kept in capitals.
const _acronyms = {
  'HDFC', 'ICICI', 'SBI', 'IDFC', 'IDBI', 'HSBC', 'RBL', 'DBS', 'AU', 'UCO', //
  'CSB', 'DCB', 'IIFL', 'LIC', 'PNB', 'BOB', 'BOI', 'KVB', 'TMB', 'NBFC',
  'L&T', 'TVS', 'SBM',
};

final _spaces = RegExp(r'\s+');
final _trailingMarks = RegExp(r'[:\-–|]+$');
final _lowerLetter = RegExp('[a-z]');

/// "HDFC BANK LTD" → "HDFC Bank Ltd"; mixed case is kept.
String tidyLender(String raw) {
  final s = raw
      .replaceAll(_spaces, ' ')
      .replaceFirst(_trailingMarks, '')
      .trim();
  if (_lowerLetter.hasMatch(s)) return s;
  final words = s.split(' ');
  return [
    for (var i = 0; i < words.length; i++)
      () {
        final w = words[i];
        final lower = w.toLowerCase();
        if (i > 0 && _smallWords.contains(lower)) return lower;
        if (_acronyms.contains(w)) return w;
        return lower.isEmpty
            ? lower
            : lower.substring(0, 1).toUpperCase() + lower.substring(1);
      }(),
  ].join(' ');
}

final _kindCard = RegExp(r'credit\s*card|charge\s*card');
final _kindHome = RegExp('hous|home|property|mortgage');
final _kindTwoWheeler = RegExp(r'two[\s-]?wheeler|bike|motor\s*cycle');
final _kindAuto = RegExp('auto|car|vehicle');
final _kindEducation = RegExp('education|student');
final _kindGold = RegExp('gold');
final _kindBusiness = RegExp(r'business|commercial|msme|working\s+capital');
final _kindConsumer = RegExp('consumer|durable');
final _kindOverdraft = RegExp(r'overdraft|\bod\b');
final _kindPersonal = RegExp('personal');

/// The kind of account its type text describes.
String kindOf(String? type) {
  final t = (type ?? '').toLowerCase();
  if (_kindCard.hasMatch(t)) return 'credit-card';
  if (_kindHome.hasMatch(t)) return 'home';
  if (_kindTwoWheeler.hasMatch(t)) return 'two-wheeler';
  if (_kindAuto.hasMatch(t)) return 'auto';
  if (_kindEducation.hasMatch(t)) return 'education';
  if (_kindGold.hasMatch(t)) return 'gold';
  if (_kindBusiness.hasMatch(t)) return 'business';
  if (_kindConsumer.hasMatch(t)) return 'consumer';
  if (_kindOverdraft.hasMatch(t)) return 'overdraft';
  if (_kindPersonal.hasMatch(t)) return 'personal';
  return 'other';
}

final _nonDigits = RegExp('[^0-9]');

String? _last4Of(String? text) {
  if (text == null || text.isEmpty) return null;
  final digits = text.replaceAll(_nonDigits, '');
  return digits.length >= 4 ? digits.substring(digits.length - 4) : null;
}

final _upToThreeDigits = RegExp(r'\b(\d{1,3})\b');

int? _wholeNumber(String? text) {
  if (text == null || text.isEmpty) return null;
  final m = _upToThreeDigits.firstMatch(text);
  return m == null ? null : int.parse(m.group(1)!);
}

final _noAmount = _ci(r'^\s*(?:-|na|n\/a|nil)\s*$');

/// An amount in a value; "-" and "NA" are nothing.
double? _amountOf(String? text) {
  if (text == null || text.isEmpty) return null;
  if (_noAmount.hasMatch(text)) return null;
  final a = amountsIn(text);
  return a.isNotEmpty ? a.first.value : firstAmount(text);
}

final _enquiry = _ci(
  r'enquiry\s+(?:purpose|amount|date|type)|date\s+of\s+enquiry|inquiry\s+(?:purpose|amount|date)',
);
final _afterWideGap = RegExp(r'\s{2,}.*');
final _startsWithDigit = RegExp(r'^\d');
final _shutStatus = RegExp(
  r'closed|settled|written|paid\s*off|inactive|transferred',
);
final _flagNo = RegExp(r'^\s*no\b');

CreditAccount? _readAccount(List<String> block) {
  // An enquiry (a lender looked at the report) is not an account.
  if (block.any(_enquiry.hasMatch)) return null;
  final v = labelledText(block, _accountLabels);
  final rawLender = v['lender'];
  if (rawLender == null || rawLender.isEmpty) return null;
  bool has(String k) => (v[k] ?? '').isNotEmpty;
  if (!has('type') && !has('number') && !has('balance') && !has('sanctioned')) {
    return null;
  }
  final lender = tidyLender(rawLender);
  if (lender.isEmpty || _startsWithDigit.hasMatch(lender)) return null;
  final type = v['type'];
  final typeLabel = has('type')
      ? tidyLender(type!.replaceFirst(_afterWideGap, ''))
      : null;
  final closed = firstDate(v['closed']);
  final status = (v['status'] ?? '').toLowerCase();
  final flag = (v['openFlag'] ?? '').toLowerCase();
  final shut =
      closed != null || _shutStatus.hasMatch(status) || _flagNo.hasMatch(flag);
  return CreditAccount(
    lender: lender,
    kind: kindOf(type),
    typeLabel: typeLabel,
    last4: _last4Of(v['number']),
    opened: firstDate(v['opened']),
    closed: closed,
    open: !shut,
    sanctioned: _amountOf(v['sanctioned']),
    balance: _amountOf(v['balance']),
    overdue: _amountOf(v['overdue']),
    emi: _amountOf(v['emi']),
    tenureMonths: _wholeNumber(v['tenure']),
  );
}

const _tableKeys = {
  'type',
  'number',
  'opened',
  'closed',
  'sanctioned',
  'balance',
  'overdue',
  'emi',
  'tenure',
};
final _masked = RegExp(r'^[X*x\d]{4,}$');
final _anyDigit = RegExp(r'\d');
final _emptyCell = _ci(r'^(?:-|na)$');

/// Experian and others print an account as a row of labels with the values on
/// the line below, with single spaces between cells once read from the PDF.
/// Such a pair becomes "Label: value" lines: words before the first number are
/// the type, a masked number the account, then dates and amounts in order.
List<String> _expandTables(List<String> lines) {
  final out = <String>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final next = i + 1 < lines.length ? lines[i + 1] : null;
    final found = <({Label l, RegExpMatch m})>[
      for (final l in _accountLabels)
        if (_tableKeys.contains(l.key))
          if (l.re.firstMatch(line) case final m?) (l: l, m: m),
    ];
    // A stable sort, as JavaScript's.
    final indexed = found.asMap().entries.toList()
      ..sort((a, b) {
        final c = a.value.m.start - b.value.m.start;
        return c != 0 ? c : a.key - b.key;
      });
    final all = [for (final e in indexed) e.value];
    final hits = [
      for (var k = 0; k < all.length; k++)
        if (!() {
          for (var j = 0; j < k; j++) {
            if (all[j].m.end > all[k].m.start) return true;
          }
          return false;
        }())
          all[k],
    ];
    if (hits.length < 3 ||
        _anyDigit.hasMatch(line) ||
        next == null ||
        next.isEmpty) {
      out.add(line);
      continue;
    }
    final words = next.split(' ');
    final cells = <String, String>{};
    var w = 0;
    final lead = <String>[];
    while (w < words.length && !_anyDigit.hasMatch(words[w])) {
      lead.add(words[w++]);
    }
    final rest = words.sublist(w);
    var r = 0;
    for (final h in hits) {
      final key = h.l.key;
      if (key == 'type') {
        if (lead.isNotEmpty) cells['type'] = lead.join(' ');
      } else if (key == 'number') {
        if (r < rest.length && _masked.hasMatch(rest[r])) {
          cells['number'] = rest[r++];
        }
      } else if (key == 'opened' || key == 'closed') {
        if (r < rest.length && firstDate(rest[r]) != null) {
          cells[key] = rest[r++];
        } else if (r < rest.length && _emptyCell.hasMatch(rest[r])) {
          r++;
        }
      } else if (r < rest.length) {
        cells[key] = rest[r++];
      }
    }
    if (cells.length < 3) {
      out.add(line);
      continue;
    }
    for (final h in hits) {
      final cell = cells[h.l.key];
      if (cell != null && cell.isNotEmpty) out.add('${h.m.group(0)}: $cell');
    }
    i++;
  }
  return out;
}

/// Reads a credit report's text (a list of lines or one string) into its
/// score and accounts.
CreditReportRead readCreditReport(Object input) {
  final lines = _expandTables(docLines(input));
  final starts = <int>[
    for (var i = 0; i < lines.length; i++)
      if (_lenderLabel.re.hasMatch(lines[i])) i,
  ];
  final headerEnd = starts.isNotEmpty ? starts.first : lines.length;
  final header = labelledText(lines.sublist(0, headerEnd), _headerLabels);

  final accounts = <CreditAccount>[];
  for (var k = 0; k < starts.length; k++) {
    final end = k + 1 < starts.length ? starts[k + 1] : lines.length;
    final acct = _readAccount(lines.sublist(starts[k], end));
    if (acct != null) accounts.add(acct);
  }

  final name = header['name'];
  final tidyName = name == null || name.isEmpty
      ? null
      : name.replaceFirst(_afterWideGap, '').trim();
  return CreditReportRead(
    bureau: bureauOf(lines),
    score: scoreOf(lines),
    reportDate:
        firstDate(header['reportDate']) ?? firstDate(lines.take(10).join(' ')),
    name: tidyName == null || tidyName.isEmpty ? null : tidyName,
    accounts: accounts,
  );
}

/// Whether a read found enough to be worth showing.
bool creditReadUseful(CreditReportRead r) =>
    r.score != null || r.accounts.isNotEmpty;

/// How lenders tend to see a score: `excellent`, `good`, `fair` or `poor`.
typedef ScoreBand = ({String key, String label});

ScoreBand scoreBand(num score) {
  if (score >= 750) return (key: 'excellent', label: 'Excellent');
  if (score >= 700) return (key: 'good', label: 'Good');
  if (score >= 650) return (key: 'fair', label: 'Fair');
  return (key: 'poor', label: 'Needs work');
}

/// Totals across a report's open accounts.
class CreditTotals {
  const CreditTotals({
    required this.openAccounts,
    required this.closedAccounts,
    required this.loanBalance,
    required this.overdue,
    required this.cardUse,
  });

  final int openAccounts;
  final int closedAccounts;
  final double loanBalance;
  final double overdue;

  /// Card balance ÷ card limits, when the limits are known.
  final double? cardUse;

  Map<String, Object?> toJson() => {
    'openAccounts': openAccounts,
    'closedAccounts': closedAccounts,
    'loanBalance': loanBalance,
    'overdue': overdue,
    'cardUse': cardUse,
  };
}

double _pos(double? v) => v == null || v < 0 ? 0 : v;

CreditTotals reportTotals(List<CreditAccount> accounts) {
  final open = accounts.where((a) => a.open).toList();
  final cards = open.where((a) => a.kind == 'credit-card');
  final loans = open.where((a) => a.kind != 'credit-card');
  final cardLimit = cards.fold<double>(0, (s, a) => s + (a.sanctioned ?? 0));
  final cardBalance = cards.fold<double>(0, (s, a) => s + _pos(a.balance));
  return CreditTotals(
    openAccounts: open.length,
    closedAccounts: accounts.length - open.length,
    loanBalance: loans.fold<double>(0, (s, a) => s + _pos(a.balance)),
    overdue: open.fold<double>(0, (s, a) => s + _pos(a.overdue)),
    cardUse: cardLimit > 0 ? cardBalance / cardLimit : null,
  );
}
