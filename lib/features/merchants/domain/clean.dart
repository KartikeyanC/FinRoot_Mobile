/// Turns a bank, UPI or card description into the payee hidden in it.
///
/// A faithful port of `cleanPayee` and `haystack` in the web's
/// `src/lib/merchant/merchant.ts`: same patterns, same order, same noise words
/// and short forms. Both apps run `merchant_vectors.json`; change them
/// together.
library;

final _vpaRe = RegExp(r'[a-z0-9._]+@[a-z][a-z0-9]{1,}', caseSensitive: false);
final _narrationRe = RegExp(
  r'^(upi|imps|neft|rtgs|ach|nach|mmt|bil|bbps|inb|ib)\b[\s/:\-|]',
  caseSensitive: false,
);
const _noise = {
  'upi', 'dr', 'cr', 'p2m', 'p2a', 'imps', 'neft', 'rtgs', 'mmt', 'ach', //
  'nach', 'bil', 'bbps', 'inb', 'ib', 'pay', 'payment', 'paid', 'to', 'from',
  'via', 'rev', 'reversal', 'sent', 'received', 'txn', 'transfer', 'collect',
  'request', 'upiintent', 'intent', 'na', 'null', 'ref', 'no', 'onl', 'bpay',
  'payroll', 'salary', 'sal',
};
const _bankCodes = {
  'yesb', 'hdfc', 'icic', 'sbin', 'utib', 'kkbk', 'punb', 'barb', 'idib', //
  'airp', 'pytm', 'cnrb', 'ubin', 'ioba', 'mahb', 'indb', 'fdrl', 'ibkl',
  'kvbl', 'rbls', 'aubl', 'esfb', 'idfb', 'citi', 'hsbc', 'scbl', 'jaka',
  'kark', 'sibl', 'tmbl', 'cbin', 'ucba', 'bkid', 'psib', 'dbss', 'fino',
  'jsfb', 'ujvn',
};
final _ifscRe = RegExp(r'^[a-z]{4}0[a-z0-9]{6}$', caseSensitive: false);
final _corpRe = RegExp(
  r'\b(pvt|private|ltd|limited|llp|india|technologies|technology|internet|services|solutions|retail|enterprises|co)\b\.?',
  caseSensitive: false,
);
final _cityTailRe = RegExp(
  r'\s+(bangalore|bengaluru|mumbai|new delhi|delhi|chennai|hyderabad|pune|kolkata|gurgaon|gurugram|noida|ahmedabad|in|ind)$',
  caseSensitive: false,
);

final _spaces = RegExp(r'\s+');
final _notHay = RegExp(r"[^a-z0-9&'+@]+");

/// Lower-case words separated by single spaces; keeps only letters, digits
/// and `& ' + @`.
String haystack(String s) => s.toLowerCase().replaceAll(_notHay, ' ').trim();

final _fourDigits = RegExp(r'\d{4,}');
final _aLetter = RegExp('[a-z]', caseSensitive: false);

bool _meaningful(String seg) {
  final s = seg.trim();
  final l = s.toLowerCase();
  if (s.length < 2) return false;
  if (_noise.contains(l) ||
      _bankCodes.contains(l) ||
      _ifscRe.hasMatch(s) ||
      _vpaRe.hasMatch(s)) {
    return false;
  }
  if (_fourDigits.hasMatch(s)) return false;
  if (!_aLetter.hasMatch(s)) return false;
  return true;
}

/// Short forms kept in capitals even when the whole description is in
/// capitals.
const _acronyms = {
  'ATM', 'EMI', 'GST', 'SMS', 'UPI', 'KFC', 'PVR', 'LIC', 'HP', 'MG', 'ACT', //
  'SBI', 'HDFC', 'ICICI', 'IRCTC', 'BSNL', 'IDFC', 'RBL', 'AU', 'BPCL', 'HPCL',
  'IOCL', 'NSE', 'BSE', 'TV', 'DTH', 'EV', 'UK', 'US', 'USA',
};

final _shortCaps = RegExp(r'^[A-Z&]{2,4}$');

/// Title Case. Known short forms ("KFC", "SBI") stay in capitals; when the
/// description mixes cases, any other 2–4 letter word in capitals stays too.
String _titleCase(String s) {
  final allUpper = s == s.toUpperCase();
  return s
      .split(' ')
      .map((w) {
        if (w.isEmpty) return w;
        if (w == w.toUpperCase() && _acronyms.contains(w)) return w;
        if (!allUpper && _shortCaps.hasMatch(w)) return w;
        return w[0].toUpperCase() + w.substring(1).toLowerCase();
      })
      .join(' ');
}

final _segmentSplit = RegExp(r'[/|:]|-');
final _slashes = RegExp(r'[/|\\]+');
final _cardWords = RegExp(
  r'\b(pos|ecom|vps|ips|pcd|mps|vin|pur|purchase|txn)\b',
  caseSensitive: false,
);
final _cardMask = RegExp(r'[x*]{2,}\d{2,4}\b', caseSensitive: false);
final _refNo = RegExp(
  r'\bref(?:\s*no)?\.?\s*[:#]?\s*\S+',
  caseSensitive: false,
);
final _longDigits = RegExp(r'\b\d{6,}\b');
final _dotCom = RegExp(r'\.com\b', caseSensitive: false);
final _trailPunct = RegExp(r'[\s.,;:#*_-]+$');
final _leadPunct = RegExp(r'^[\s.,;:#*_-]+');

/// The payee hidden in a bank, UPI or card description, and its UPI ID if
/// any.
({String payee, String? vpa}) cleanPayee(String? raw) {
  final original = (raw ?? '').replaceAll(_spaces, ' ').trim();
  final vpaMatch = _vpaRe.firstMatch(original);
  final vpa = vpaMatch?.group(0)?.toLowerCase();
  var s = original;

  if (_narrationRe.hasMatch(s)) {
    String? picked;
    for (final seg in s.split(_segmentSplit)) {
      if (_meaningful(seg)) {
        picked = seg;
        break;
      }
    }
    s = picked ?? '';
  } else {
    // The JS `replace` without the g flag swaps only the first UPI ID.
    s = s
        .replaceFirst(_vpaRe, ' ')
        .replaceAll(_slashes, ' ')
        .replaceAll(_cardWords, ' ')
        .replaceAll(_cardMask, ' ')
        .replaceAll(_refNo, ' ')
        .replaceAll(_longDigits, ' ')
        .replaceAll(_spaces, ' ')
        .trim();
    for (var i = 0; i < 3 && _cityTailRe.hasMatch(s); i++) {
      s = s.replaceFirst(_cityTailRe, '').trim();
    }
  }

  s = s
      .replaceAll(_corpRe, ' ')
      .replaceAll(_dotCom, ' ')
      .replaceAll(_trailPunct, '')
      .replaceAll(_leadPunct, '')
      .replaceAll(_spaces, ' ')
      .trim();

  final payee = s.isNotEmpty ? _titleCase(s) : original;
  return (payee: payee, vpa: vpa);
}
