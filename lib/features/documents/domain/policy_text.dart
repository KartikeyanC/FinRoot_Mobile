// Reads an insurance policy document's text into plain terms: who insures it,
// the policy number, cover, premium, dates, and the conditions people miss
// (waiting periods, co-pay, room rent). Pure: the caller reads the PDF.
//
// The web app has the same reader (src/lib/documents/policyText.ts); both run
// the shared vectors (test/fixtures/doc_vectors.json).

import 'doc_text.dart';

enum PolicyCategory {
  health('health'),
  life('life'),
  vehicle('vehicle'),
  other('other');

  const PolicyCategory(this.code);

  /// The value the web app uses.
  final String code;
}

enum PolicyFrequency {
  monthly('monthly'),
  quarterly('quarterly'),
  halfYearly('half-yearly'),
  yearly('yearly'),
  single('single');

  const PolicyFrequency(this.code);

  /// The value the web app uses.
  final String code;
}

/// One line of the "Plain terms" list.
class PolicyTerm {
  const PolicyTerm({
    required this.key,
    required this.label,
    required this.value,
  });

  final String key;
  final String label;
  final String value;

  Map<String, Object?> toJson() => {'key': key, 'label': label, 'value': value};
}

class PolicyRead {
  const PolicyRead({
    required this.insurerId,
    required this.insurer,
    required this.productName,
    required this.policyNumber,
    required this.category,
    required this.sumInsured,
    required this.premium,
    required this.frequency,
    required this.startDate,
    required this.endDate,
    required this.nextDueDate,
    required this.holder,
    required this.nominee,
    required this.terms,
  });

  final String? insurerId;
  final String? insurer;
  final String? productName;
  final String? policyNumber;
  final PolicyCategory? category;
  final double? sumInsured;
  final double? premium;
  final PolicyFrequency? frequency;
  final String? startDate;
  final String? endDate;
  final String? nextDueDate;
  final String? holder;
  final String? nominee;
  final List<PolicyTerm> terms;

  /// From the web's PolicyRead shape (what the read-policy function returns).
  /// Unknown categories or frequencies read as null.
  factory PolicyRead.fromJson(Map<String, dynamic> j) {
    String? s(String k) {
      final v = j[k];
      return v is String && v.trim().isNotEmpty ? v.trim() : null;
    }

    double? n(String k) {
      final v = j[k];
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v.replaceAll(',', ''));
      return null;
    }

    final cat = s('category');
    final freq = s('frequency');
    return PolicyRead(
      insurerId: s('insurerId'),
      insurer: s('insurer'),
      productName: s('productName'),
      policyNumber: s('policyNumber'),
      category: PolicyCategory.values.where((c) => c.code == cat).firstOrNull,
      sumInsured: n('sumInsured'),
      premium: n('premium'),
      frequency: PolicyFrequency.values
          .where((f) => f.code == freq)
          .firstOrNull,
      startDate: s('startDate'),
      endDate: s('endDate'),
      nextDueDate: s('nextDueDate'),
      holder: s('holder'),
      nominee: s('nominee'),
      terms: [
        for (final t in (j['terms'] as List? ?? const []))
          if (t is Map && t['label'] != null && t['value'] != null)
            PolicyTerm(
              key: '${t['key'] ?? ''}',
              label: '${t['label']}',
              value: '${t['value']}',
            ),
      ],
    );
  }

  /// A copy with the insurer replaced (matched against the bundled list).
  PolicyRead withInsurer(String? id, String? name) => PolicyRead(
    insurerId: id,
    insurer: name,
    productName: productName,
    policyNumber: policyNumber,
    category: category,
    sumInsured: sumInsured,
    premium: premium,
    frequency: frequency,
    startDate: startDate,
    endDate: endDate,
    nextDueDate: nextDueDate,
    holder: holder,
    nominee: nominee,
    terms: terms,
  );

  /// The same shape as the web's PolicyRead.
  Map<String, Object?> toJson() => {
    'insurerId': insurerId,
    'insurer': insurer,
    'productName': productName,
    'policyNumber': policyNumber,
    'category': category?.code,
    'sumInsured': sumInsured,
    'premium': premium,
    'frequency': frequency?.code,
    'startDate': startDate,
    'endDate': endDate,
    'nextDueDate': nextDueDate,
    'holder': holder,
    'nominee': nominee,
    'terms': [for (final t in terms) t.toJson()],
  };
}

/// What an insurer needs to be found in a document.
class InsurerAliases {
  const InsurerAliases({
    required this.id,
    required this.name,
    required this.aliases,
  });

  factory InsurerAliases.fromJson(Map<String, dynamic> json) => InsurerAliases(
    id: json['id'] as String,
    name: json['name'] as String,
    aliases: (json['aliases'] as List? ?? const []).cast<String>(),
  );

  final String id;
  final String name;
  final List<String> aliases;
}

final List<Label> _labels = [
  Label(
    'policyNumber',
    r'policy\s*(?:no\.?|number|#)|certificate\s*(?:no\.?|number)',
  ),
  Label(
    'productName',
    r'(?:product|plan)\s*name|name\s+of\s+(?:the\s+)?(?:product|plan)',
  ),
  Label(
    'sumInsured',
    r'(?:basic\s+|total\s+)?sum\s+(?:insured|assured)(?:\s+on\s+death)?|insured\s+declared\s+value|\bidv\b',
  ),
  Label(
    'premium',
    r'(?:total|gross|net|final|installment|instalment|annual|modal)\s+premium(?:\s+(?:payable|amount|paid))?|premium\s+(?:amount|payable|paid)|total\s+amount\s+(?:payable|paid)',
  ),
  Label(
    'premiumPlain',
    r'\bpremium\b(?!\s+(?:paying|payment\s+term|due|mode|frequency))',
  ),
  Label(
    'period',
    r'policy\s+period|period\s+of\s+(?:insurance|cover)|policy\s+duration|cover\s+period',
  ),
  Label(
    'startDate',
    r'(?:policy\s+)?(?:start|commencement|inception|issue)\s+date|date\s+of\s+(?:commencement|inception|issue)|risk\s+commencement(?:\s+date)?|(?:valid|effective)\s+from',
  ),
  Label(
    'endDate',
    r'(?:policy\s+)?(?:end|expiry|expiration)\s+date|date\s+of\s+(?:maturity|expiry)|maturity\s+date|(?:valid|effective)\s+(?:till|until|upto|up\s+to)',
  ),
  Label(
    'nextDueDate',
    r'(?:next\s+)?(?:premium\s+)?due\s+date|next\s+premium\s+(?:due\s+)?(?:on|date)|renewal\s+date',
  ),
  Label(
    'frequency',
    r'(?:mode|frequency)\s+of\s+(?:premium\s+)?payment|premium\s+(?:payment\s+)?(?:mode|frequency)|payment\s+(?:mode|frequency)|\bmode\b',
  ),
  Label(
    'holder',
    r"(?:name\s+of\s+(?:the\s+)?)?(?:policy\s*holder|proposer|insured\s+person|life\s+assured)(?:'s)?(?:\s+name)?",
  ),
  Label('nominee', r"nominee(?:'s)?(?:\s+name)?"),
  Label('policyTerm', r'policy\s+term'),
  Label('payingTerm', r'premium\s+pay(?:ing|ment)\s+term|\bppt\b'),
  Label('roomRent', r'room\s+rent(?:\s+(?:limit|capping|eligibility))?'),
  Label('copay', r'co-?\s?pay(?:ment)?'),
  Label('deductible', r'deductible|aggregate\s+deductible'),
  Label(
    'pedWaiting',
    r'pre[-\s]?existing\s+(?:disease|illness|condition)s?(?:\s+waiting(?:\s+period)?)?|\bped\b(?:\s+waiting(?:\s+period)?)?',
  ),
  Label('initialWaiting', r'initial\s+waiting(?:\s+period)?|first\s+30\s+days'),
  Label(
    'specificWaiting',
    r'specific\s+(?:disease|illness)(?:es)?(?:\s+waiting(?:\s+period)?)?',
  ),
  Label('bonus', r'(?:no\s+claim|cumulative)\s+bonus|\bncb\b'),
  Label(
    'restore',
    r'restor(?:e|ation)(?:\s+benefit)?|recharge\s+benefit|reload',
  ),
  Label(
    'registration',
    r'registration\s+(?:no\.?|number|mark)|vehicle\s+(?:no\.?|number)',
  ),
  Label('vehicle', r'make\s*(?:/|&|and)\s*model|vehicle\s+(?:make|model)'),
];

/// Plain-words labels for the terms, in the order they are listed.
const Map<String, String> _termLabels = {
  'policyTerm': 'Policy runs for',
  'payingTerm': 'You pay premiums for',
  'roomRent': 'Room rent',
  'copay': 'Co-pay (your share of each claim)',
  'deductible': 'Deductible (you pay first)',
  'pedWaiting': 'Illnesses you already had are covered after',
  'initialWaiting': 'Nothing but accidents is covered for the first',
  'specificWaiting': 'Some named illnesses are covered after',
  'bonus': 'No-claim bonus',
  'restore': 'Cover refilled after a claim',
  'registration': 'Vehicle',
  'vehicle': 'Make and model',
};

final _vehicleWords = RegExp(
  r'insured\s+declared\s+value|\bidv\b|private\s+car|two[-\s]wheeler|motor\s+(?:insurance|policy)|registration\s+(?:no|number|mark)|engine\s+no|chassis',
);
final _healthWords = RegExp(
  r'hospitali[sz]ation|mediclaim|health\s+(?:insurance|policy|plan)|cashless|room\s+rent|co-?pay|pre[-\s]?existing',
);
final _lifeWords = RegExp(
  r'sum\s+assured|life\s+assured|life\s+insurance|death\s+benefit|maturity\s+benefit|term\s+(?:plan|insurance)|endowment|ulip|premium\s+paying\s+term',
);
final _otherWords = RegExp(r'insurance|policy');

/// Words that pick the kind of policy, most telling first.
PolicyCategory? _categoryOf(String text) {
  final t = text.toLowerCase();
  if (_vehicleWords.hasMatch(t)) return PolicyCategory.vehicle;
  if (_healthWords.hasMatch(t)) return PolicyCategory.health;
  if (_lifeWords.hasMatch(t)) return PolicyCategory.life;
  if (_otherWords.hasMatch(t)) return PolicyCategory.other;
  return null;
}

PolicyFrequency? _frequencyOf(String? text) {
  if (text == null || text.isEmpty) return null;
  final t = text.toLowerCase();
  if (RegExp(r'single|one[-\s]time|lump').hasMatch(t)) {
    return PolicyFrequency.single;
  }
  if (RegExp(r'half[-\s]?yearly|semi[-\s]?annual|6\s*months?').hasMatch(t)) {
    return PolicyFrequency.halfYearly;
  }
  if (RegExp(r'quarterly|3\s*months?').hasMatch(t)) {
    return PolicyFrequency.quarterly;
  }
  if (RegExp(r'monthly|\bmonth\b|\becs\b|nach').hasMatch(t)) {
    return PolicyFrequency.monthly;
  }
  if (RegExp(r'yearly|annual|\byear\b|12\s*months?').hasMatch(t)) {
    return PolicyFrequency.yearly;
  }
  return null;
}

final _whitespaceRun = RegExp(r'\s+');

/// The insurer named in the document: the earliest alias found, longest first at a tie.
InsurerAliases? findInsurer(String text, List<InsurerAliases> insurers) {
  final t = text.toLowerCase().replaceAll(_whitespaceRun, ' ');
  InsurerAliases? best;
  var bestIndex = 0;
  var bestLen = 0;
  for (final ins in insurers) {
    for (final alias in [ins.name.toLowerCase(), ...ins.aliases]) {
      final a = alias.toLowerCase().trim();
      if (a.length < 3) continue;
      final re = RegExp('(?:^|[^a-z])${RegExp.escape(a)}(?:[^a-z]|\$)');
      final m = re.firstMatch(t);
      if (m == null) continue;
      final index = m.start;
      if (best == null ||
          index < bestIndex ||
          (index == bestIndex && a.length > bestLen)) {
        best = ins;
        bestIndex = index;
        bestLen = a.length;
      }
    }
  }
  return best;
}

final _policyNumberRe = RegExp(
  r'([A-Za-z0-9][A-Za-z0-9/\-.]*\d[A-Za-z0-9/\-.]*)',
);
final _trailingJoiners = RegExp(r'[.\-/]+$');

/// A policy number: the first token with a digit, kept with its / and -.
String? _policyNumberOf(String? value) {
  if (value == null || value.isEmpty) return null;
  final m = _policyNumberRe.firstMatch(value);
  if (m == null) return null;
  final v = m.group(1)!.replaceFirst(_trailingJoiners, '');
  return v.length >= 4 ? v : null;
}

final _nameRe = RegExp(
  r"^(?:(?:mr|mrs|ms|miss|dr|shri|smt)\.?\s+)?([A-Za-z][A-Za-z.' ]{1,60}?)(?=\s*(?:\(|,|\d|\b(?:age|dob|date|relation|relationship|gender|policy|sum|premium|address|mobile|e-?mail)\b|$))",
  caseSensitive: false,
);
final _wordStart = RegExp(r"(^|[\s.'])([a-z])");

/// A person's name: letters, dots and spaces up to the next number or label-ish word.
String? _nameOf(String? value) {
  if (value == null || value.isEmpty) return null;
  final m = _nameRe.firstMatch(value.trim());
  if (m == null) return null;
  final n = m.group(1)!.replaceAll(_whitespaceRun, ' ').trim();
  if (n.length < 3) return null;
  // "SUNITA DEVI" and "sunita devi" both become "Sunita Devi".
  return n.toLowerCase().replaceAllMapped(
    _wordStart,
    (w) => '${w.group(1)}${w.group(2)!.toUpperCase()}',
  );
}

final _durationRe = RegExp(
  r'(\d+(?:\.\d+)?)\s*(days?|months?|years?|yrs?)',
  caseSensitive: false,
);

/// A duration said plainly: "24 months" → "2 years", "30 days" stays.
String? _durationOf(String? value) {
  if (value == null || value.isEmpty) return null;
  final m = _durationRe.firstMatch(value);
  if (m == null) return null;
  final n = double.parse(m.group(1)!);
  final unit = m.group(2)!.toLowerCase();
  if (unit.startsWith('m') && n >= 12 && n % 12 == 0) {
    return n == 12 ? '1 year' : '${jsNumberText(n / 12)} years';
  }
  final word = unit.startsWith('d')
      ? 'day'
      : unit.startsWith('m')
      ? 'month'
      : 'year';
  return '${jsNumberText(n)} $word${n == 1 ? '' : 's'}';
}

/// `n.toLocaleString("en-IN", { maximumFractionDigits: 2 })` with a "₹":
/// Indian grouping (1,23,456), up to two decimals, no trailing zeros.
String _inr(double n) {
  final neg = n < 0;
  final cents = jsRound(n.abs() * 100).toInt();
  final whole = '${cents ~/ 100}';
  var frac = '${cents % 100}'.padLeft(2, '0');
  while (frac.isNotEmpty && frac.endsWith('0')) {
    frac = frac.substring(0, frac.length - 1);
  }
  var grouped = whole;
  if (whole.length > 3) {
    var rest = whole.substring(0, whole.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    grouped = '${groups.join(',')},${whole.substring(whole.length - 3)}';
  }
  return '₹${neg ? '-' : ''}$grouped${frac.isEmpty ? '' : '.$frac'}';
}

final _nothing = RegExp(
  r'^(?:nil|none|not\s+applicable|n\.?a\.?|no)\b',
  caseSensitive: false,
);
final _noRoomLimit = RegExp(
  r'no\s+(?:limit|capping|sub-?limit)|any\s+room|actuals?',
  caseSensitive: false,
);
final _singlePrivate = RegExp(r'single\s+private', caseSensitive: false);
final _restoreYes = RegExp(
  r'\b(?:yes|available|included|100\s*%|unlimited)\b',
  caseSensitive: false,
);
final _restoreNo = RegExp(r'\bno\b', caseSensitive: false);
final _registrationRe = RegExp(
  r'\b([A-Z]{2}[-\s]?\d{1,2}[-\s]?[A-Z]{0,3}[-\s]?\d{1,4})\b',
  caseSensitive: false,
);

/// A term value in plain words, or null when the document gives nothing usable.
String? _termValue(String key, String value) {
  final v = value.trim();
  if (_nothing.hasMatch(v)) {
    if (key == 'copay' || key == 'deductible') return 'None';
    if (key == 'roomRent') return 'No limit';
    return null;
  }
  switch (key) {
    case 'policyTerm':
    case 'payingTerm':
    case 'pedWaiting':
    case 'initialWaiting':
    case 'specificWaiting':
      return _durationOf(v);
    case 'copay':
    case 'bonus':
      final p = firstPercent(v);
      return p != null ? '${jsNumberText(p)}%' : null;
    case 'roomRent':
      if (_noRoomLimit.hasMatch(v)) return 'No limit';
      final p = firstPercent(v);
      if (p != null) return '${jsNumberText(p)}% of the sum insured a day';
      if (_singlePrivate.hasMatch(v)) return 'Single private room';
      final a = firstAmount(v, 100);
      return a != null ? 'Up to ${_inr(a)} a day' : null;
    case 'deductible':
      final a = firstAmount(v, 1000);
      return a != null ? _inr(a) : null;
    case 'restore':
      if (_restoreYes.hasMatch(v)) return 'Yes';
      return _restoreNo.hasMatch(v) ? 'No' : null;
    case 'registration':
      final m = _registrationRe.firstMatch(v);
      return m?.group(1)!.toUpperCase().replaceAll(_whitespaceRun, '-');
    case 'vehicle':
      return v.length <= 60 ? v : null;
    default:
      return null;
  }
}

final _productTail = RegExp(r'\s*(?:uin|plan\s+no)\b.*$', caseSensitive: false);
final _threeLetters = RegExp(r'[A-Za-z]{3}');
final _singlePremium = RegExp(r'single\s+premium', caseSensitive: false);

/// Reads a policy's text ([input] is a String or a List of lines).
/// [insurers] is the bundled list (insurers.json).
PolicyRead readPolicyText(
  Object input, [
  List<InsurerAliases> insurers = const [],
]) {
  final lines = docLines(input);
  final all = lines.join('\n');
  final found = labelledText(lines, _labels);
  final ins = findInsurer(all, insurers);
  final category = _categoryOf(all);

  // The period: "01/04/2025 to 31/03/2026", or from/to dates of their own.
  final period = found['period'];
  final periodDates = period != null && period.isNotEmpty
      ? datesIn(period)
      : const <FoundDate>[];
  var startDate = periodDates.isNotEmpty
      ? periodDates[0].iso
      : firstDate(found['startDate']);
  var endDate = periodDates.length > 1
      ? periodDates[1].iso
      : firstDate(found['endDate']);
  if (startDate != null &&
      endDate != null &&
      endDate.compareTo(startDate) < 0) {
    final swap = startDate;
    startDate = endDate;
    endDate = swap;
  }

  final premium =
      firstAmount(found['premium'], 50) ??
      firstAmount(found['premiumPlain'], 50);
  final sumInsured = firstAmount(found['sumInsured'], 1000);

  final terms = <PolicyTerm>[];
  for (final entry in _termLabels.entries) {
    final key = entry.key;
    final raw = found[key];
    if (raw == null) continue;
    if ((key == 'registration' || key == 'vehicle') &&
        category != PolicyCategory.vehicle) {
      continue;
    }
    final v = _termValue(key, raw);
    if (v != null && v.isNotEmpty) {
      terms.add(PolicyTerm(key: key, label: entry.value, value: v));
    }
  }

  String? productName = found['productName']
      ?.replaceFirst(_productTail, '')
      .trim();
  if (productName != null && productName.isEmpty) productName = null;
  if (productName != null &&
      (productName.length > 80 || !_threeLetters.hasMatch(productName))) {
    productName = null;
  }

  return PolicyRead(
    insurerId: ins?.id,
    insurer: ins?.name,
    productName: productName,
    policyNumber: _policyNumberOf(found['policyNumber']),
    category: category,
    sumInsured: sumInsured,
    premium: premium,
    frequency:
        _frequencyOf(found['frequency']) ??
        (_singlePremium.hasMatch(all) ? PolicyFrequency.single : null),
    startDate: startDate,
    endDate: endDate,
    nextDueDate: firstDate(found['nextDueDate']),
    holder: _nameOf(found['holder']),
    nominee: _nameOf(found['nominee']),
    terms: terms,
  );
}

/// True when a read found enough to be worth showing.
bool policyReadUseful(PolicyRead r) =>
    [
      r.policyNumber,
      r.sumInsured,
      r.premium,
      r.startDate,
      r.endDate,
      r.insurer,
    ].where((v) => v != null).length >=
    2;
