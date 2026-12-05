/// Plain-language search (R4 of the Fold-parity plan, #21): "swiggy over 500
/// last month", "about 385 uber", "fuel in nov", "bookmarked". No AI: the
/// words are read into filters on the phone, and whatever isn't understood
/// is matched against the note, category, tracker and account.
///
/// Pure. The web's twin is `src/lib/search/plainQuery.ts`; both run
/// `plain_query_vectors.json`, byte-identical in the two apps, so the same
/// words find the same rows everywhere.
///
/// Amount bounds include the number given ("over 500" keeps a ₹500 spend);
/// "about" means 10% either side. A month without a year is the latest one
/// not after this month; a day without a year is the latest not after today.
/// Weeks start on Monday.
library;

class PlainQuery {
  const PlainQuery({
    this.words = const [],
    this.min,
    this.max,
    this.from,
    this.to,
    this.type,
    this.bookmarked = false,
    this.labels = const [],
  });

  /// Lower-case words that must all appear somewhere in the row's text.
  final List<String> words;

  /// Rupees, inclusive.
  final double? min;
  final double? max;

  /// `yyyy-mm-dd`, inclusive.
  final String? from;
  final String? to;

  /// `expense` | `income` | `transfer` (the wire names).
  final String? type;
  final bool bookmarked;

  /// What was understood, for chips: type, amount, date, then bookmarked.
  final List<String> labels;

  /// True when the query asks for nothing at all.
  bool get isEmpty =>
      words.isEmpty &&
      min == null &&
      max == null &&
      from == null &&
      to == null &&
      type == null &&
      !bookmarked;
}

const _months = <String, int>{
  'jan': 1, 'january': 1, 'feb': 2, 'february': 2, 'mar': 3, 'march': 3, //
  'apr': 4, 'april': 4, 'may': 5, 'jun': 6, 'june': 6, 'jul': 7, 'july': 7,
  'aug': 8, 'august': 8, 'sep': 9, 'sept': 9, 'september': 9, 'oct': 10,
  'october': 10, 'nov': 11, 'november': 11, 'dec': 12, 'december': 12,
};
const _monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

const _types = <String, String>{
  'spent': 'expense', 'spend': 'expense', 'spending': 'expense', //
  'expense': 'expense', 'expenses': 'expense', 'paid': 'expense',
  'debit': 'expense', 'debits': 'expense',
  'income': 'income', 'incomes': 'income', 'received': 'income',
  'earned': 'income',
  'transfer': 'transfer', 'transfers': 'transfer', 'transferred': 'transfer',
};
const _typeLabel = <String, String>{
  'expense': 'Money out',
  'income': 'Money in',
  'transfer': 'Transfers',
};

const _bookmark = {'bookmarked', 'bookmarks', 'bookmark', 'starred', 'saved'};

const _stop = {
  'a', 'an', 'the', 'my', 'me', 'i', 'on', 'at', 'for', 'from', 'of', 'in', //
  'to', 'by', 'and', 'with', 'all', 'show', 'find', 'list', 'what', 'did',
  'how', 'much', 'was', 'were', 'is', 'during', 'transactions',
  'transaction', 'where', 'when', 'any',
};

const _above = {'above', 'over', '>', 'min', 'minimum'};
const _below = {'below', 'under', '<', 'upto', 'within', 'max', 'maximum'};
const _about = {
  'about', 'around', 'approx', 'approximately', '~', 'roughly', 'nearly', //
  'almost',
};
const _marker = {'₹', 'rs', 'inr'};
const _suffix = <String, double>{
  'k': 1e3, 'l': 1e5, 'lac': 1e5, 'lakh': 1e5, 'lakhs': 1e5, 'cr': 1e7, //
  'crore': 1e7, 'crores': 1e7,
};

// ------------------------------------------------------------------ dates

String _pad(int n) => n.toString().padLeft(2, '0');
int _lastDay(int y, int m) => DateTime.utc(y, m + 1, 0).day;
String _iso(int y, int m, int d) => '$y-${_pad(m)}-${_pad(d)}';

(int, int, int) _ymd(String day) {
  final p = day.split('-').map(int.parse).toList();
  return (p[0], p[1], p[2]);
}

String _addDays(String day, int n) {
  final (y, m, d) = _ymd(day);
  final t = DateTime.utc(y, m, d + n);
  return _iso(t.year, t.month, t.day);
}

/// The same day [n] months away, clamped to that month's end.
String _addMonths(String day, int n) {
  final (y, m, d) = _ymd(day);
  final i = y * 12 + (m - 1) + n;
  final ny = (i / 12).floor();
  final nm = i - ny * 12 + 1;
  final last = _lastDay(ny, nm);
  return _iso(ny, nm, d < last ? d : last);
}

/// Monday of [day]'s week.
String _weekStart(String day) {
  final (y, m, d) = _ymd(day);
  final dow = DateTime.utc(y, m, d).weekday - 1; // Monday = 0
  return _addDays(day, -dow);
}

String _dayLabel(String day) {
  final (y, m, d) = _ymd(day);
  return '$d ${_monthNames[m - 1]} $y';
}

typedef _DateHit = ({String from, String to, String label, int next});

final _yearRe = RegExp(r'^(19|20)\d\d$');
bool _isYear(String? t) => t != null && _yearRe.hasMatch(t);

final _dayRe = RegExp(r'^(\d{1,2})(st|nd|rd|th)?$');
int? _dayNum(String? t) {
  if (t == null) return null;
  final m = _dayRe.firstMatch(t);
  if (m == null) return null;
  final n = int.parse(m.group(1)!);
  return n >= 1 && n <= 31 ? n : null;
}

String? _at(List<String> toks, int i) => i < toks.length ? toks[i] : null;

_DateHit _monthHit(int month, int? year, String today, int next) {
  final (ty, tm, _) = _ymd(today);
  final y = year ?? (month > tm ? ty - 1 : ty);
  return (
    from: _iso(y, month, 1),
    to: _iso(y, month, _lastDay(y, month)),
    label: '${_monthNames[month - 1]} $y',
    next: next,
  );
}

/// That day, in [year] or else the latest year it has happened by today
/// ("29 feb" in 2026 is 29 Feb 2024). Null when the month never has it.
_DateHit? _dayHit(int day, int month, int? year, String today, int next) {
  if (year != null) {
    if (day > _lastDay(year, month)) return null;
    final d = _iso(year, month, day);
    return (from: d, to: d, label: _dayLabel(d), next: next);
  }
  final (ty, _, _) = _ymd(today);
  for (var y = ty; y > ty - 8; y--) {
    if (day > _lastDay(y, month)) continue;
    final d = _iso(y, month, day);
    if (d.compareTo(today) > 0) continue;
    return (from: d, to: d, label: _dayLabel(d), next: next);
  }
  return null;
}

_DateHit? _readDate(List<String> toks, int i, String today) {
  final t = toks[i];
  final n1 = _at(toks, i + 1);
  final n2 = _at(toks, i + 2);
  if (t == 'today') return (from: today, to: today, label: 'Today', next: i + 1);
  if (t == 'yesterday') {
    final d = _addDays(today, -1);
    return (from: d, to: d, label: 'Yesterday', next: i + 1);
  }
  if (t == 'this' || t == 'current') {
    if (n1 == 'week') {
      final s = _weekStart(today);
      return (from: s, to: _addDays(s, 6), label: 'This week', next: i + 2);
    }
    if (n1 == 'month') {
      final (y, m, _) = _ymd(today);
      return (
        from: _iso(y, m, 1),
        to: _iso(y, m, _lastDay(y, m)),
        label: 'This month',
        next: i + 2,
      );
    }
    if (n1 == 'year') {
      final (y, _, _) = _ymd(today);
      return (
        from: _iso(y, 1, 1),
        to: _iso(y, 12, 31),
        label: 'This year',
        next: i + 2,
      );
    }
  }
  if (t == 'last' || t == 'previous' || t == 'past') {
    if (n1 == 'week') {
      final s = _addDays(_weekStart(today), -7);
      return (from: s, to: _addDays(s, 6), label: 'Last week', next: i + 2);
    }
    if (n1 == 'month') {
      final (ty, tm, _) = _ymd(today);
      final (y, m, _) = _ymd(_addMonths(_iso(ty, tm, 1), -1));
      return (
        from: _iso(y, m, 1),
        to: _iso(y, m, _lastDay(y, m)),
        label: 'Last month',
        next: i + 2,
      );
    }
    if (n1 == 'year') {
      final y = _ymd(today).$1 - 1;
      return (
        from: _iso(y, 1, 1),
        to: _iso(y, 12, 31),
        label: 'Last year',
        next: i + 2,
      );
    }
    final n = n1 != null && RegExp(r'^\d{1,3}$').hasMatch(n1)
        ? int.parse(n1)
        : null;
    if (n != null && n != 0 && n2 != null) {
      if (n2 == 'day' || n2 == 'days') {
        return (
          from: _addDays(today, -(n - 1)),
          to: today,
          label: 'Last $n ${n == 1 ? 'day' : 'days'}',
          next: i + 3,
        );
      }
      if (n2 == 'week' || n2 == 'weeks') {
        return (
          from: _addDays(today, -(7 * n - 1)),
          to: today,
          label: 'Last $n ${n == 1 ? 'week' : 'weeks'}',
          next: i + 3,
        );
      }
      if (n2 == 'month' || n2 == 'months') {
        return (
          from: _addDays(_addMonths(today, -n), 1),
          to: today,
          label: 'Last $n ${n == 1 ? 'month' : 'months'}',
          next: i + 3,
        );
      }
    }
  }
  if ((t == 'in' || t == 'year' || t == 'during') && _isYear(n1)) {
    final y = int.parse(n1!);
    return (
      from: _iso(y, 1, 1),
      to: _iso(y, 12, 31),
      label: '$y',
      next: i + 2,
    );
  }
  // "3 dec", "3rd dec 2025"
  final d = _dayNum(t);
  if (d != null && n1 != null && _months.containsKey(n1)) {
    final year = _isYear(n2) ? int.parse(n2!) : null;
    return _dayHit(d, _months[n1]!, year, today, i + (year != null ? 3 : 2));
  }
  final month = _months[t];
  if (month != null) {
    // "dec 3", "dec 3 2025"
    final dd = _dayNum(n1);
    if (dd != null) {
      final year = _isYear(n2) ? int.parse(n2!) : null;
      final hit = _dayHit(dd, month, year, today, i + (year != null ? 3 : 2));
      if (hit != null) return hit;
    }
    final year = _isYear(n1) ? int.parse(n1!) : null;
    return _monthHit(month, year, today, i + (year != null ? 2 : 1));
  }
  return null;
}

// ---------------------------------------------------------------- amounts

typedef _NumHit = ({double value, int next});

final _numRe = RegExp(
  r'^(?:₹|rs|inr)?(\d+(?:\.\d+)?)(k|l|lac|lakh|lakhs|cr|crore|crores|rs|inr)?$',
);

double _round2(double n) => (n * 100).round() / 100;

_NumHit? _readNumber(List<String> toks, int i) {
  var j = i;
  if (_marker.contains(_at(toks, j))) j++;
  final tok = _at(toks, j);
  if (tok == null) return null;
  final m = _numRe.firstMatch(tok);
  if (m == null) return null;
  var value = double.parse(m.group(1)!);
  var next = j + 1;
  final inline = m.group(2);
  if (inline != null && _suffix.containsKey(inline)) {
    value *= _suffix[inline]!;
  } else if (inline == null && _suffix.containsKey(_at(toks, next))) {
    value *= _suffix[toks[next]]!;
    next++;
  }
  if (!value.isFinite) return null;
  return (value: _round2(value), next: next);
}

typedef _AmountHit = ({double? min, double? max, String label, int next});

_AmountHit? _readAmount(List<String> toks, int i) {
  final t = toks[i];
  final two = '$t ${_at(toks, i + 1) ?? ''}';
  var after = -1;
  String? kind;
  if (two == 'more than' || two == 'greater than' || two == 'at least') {
    kind = 'above';
    after = i + 2;
  } else if (two == 'less than' || two == 'up to' || two == 'at most') {
    kind = 'below';
    after = i + 2;
  } else if (_above.contains(t)) {
    kind = 'above';
    after = i + 1;
  } else if (_below.contains(t)) {
    kind = 'below';
    after = i + 1;
  } else if (_about.contains(t)) {
    kind = 'about';
    after = i + 1;
  } else if (t == 'exactly') {
    kind = 'exact';
    after = i + 1;
  }
  if (kind != null) {
    final n = _readNumber(toks, after);
    if (n == null) return null;
    final v = n.value;
    return switch (kind) {
      'above' => (min: v, max: null, label: '${rupees(v)} or more', next: n.next),
      'below' => (min: null, max: v, label: 'Up to ${rupees(v)}', next: n.next),
      'about' => (
        min: _round2(v * 0.9),
        max: _round2(v * 1.1),
        label: 'About ${rupees(v)}',
        next: n.next,
      ),
      _ => (min: v, max: v, label: rupees(v), next: n.next),
    };
  }
  if (t == 'between') {
    final a = _readNumber(toks, i + 1);
    if (a == null) return null;
    final sep = _at(toks, a.next);
    if (sep == 'and' || sep == 'to' || sep == '-') {
      final b = _readNumber(toks, a.next + 1);
      if (b != null) return _range(a.value, b.value, b.next);
    }
    return null;
  }
  final dash = RegExp(r'^(.+)-(.+)$').firstMatch(t);
  if (dash != null) {
    final a = _readNumber([dash.group(1)!], 0);
    final b = _readNumber([dash.group(2)!], 0);
    if (a != null && b != null) return _range(a.value, b.value, i + 1);
  }
  final n = _readNumber(toks, i);
  if (n == null) return null;
  final sep = _at(toks, n.next);
  if (sep == 'to' || sep == '-') {
    final b = _readNumber(toks, n.next + 1);
    if (b != null) return _range(n.value, b.value, b.next);
  }
  return (min: n.value, max: n.value, label: rupees(n.value), next: n.next);
}

_AmountHit _range(double a, double b, int next) {
  final lo = a < b ? a : b;
  final hi = a < b ? b : a;
  return (
    min: lo,
    max: hi,
    label: '${rupees(lo)} to ${rupees(hi)}',
    next: next,
  );
}

final _indianGroups = RegExp(r'\B(?=(\d{2})+(?!\d))');

/// `₹1,20,000`, Indian grouping; two decimals when not whole.
String rupees(num n) {
  final neg = n < 0;
  final cents = (n.abs() * 100).round();
  final whole = cents ~/ 100;
  final frac = cents % 100;
  final s = '$whole';
  final head = s.length > 3 ? s.substring(0, s.length - 3) : '';
  final tail = s.length > 3 ? s.substring(s.length - 3) : s;
  final grouped = head.isNotEmpty
      ? '${head.replaceAll(_indianGroups, ',')},$tail'
      : tail;
  final dec = frac != 0 ? '.${frac.toString().padLeft(2, '0')}' : '';
  return '${neg ? '-' : ''}₹$grouped$dec';
}

// ------------------------------------------------------------------ parse

final _digitComma = RegExp(r'(\d),(?=\d)');
final _symbols = RegExp(r'([<>~])');
final _edges = RegExp(r'^[^\p{L}\p{N}₹<>~]+|[^\p{L}\p{N}₹<>~]+$', unicode: true);

List<String> tokenize(String q) {
  final s = q
      .toLowerCase()
      .replaceAllMapped(_digitComma, (m) => m.group(1)!)
      .replaceAllMapped(_symbols, (m) => ' ${m.group(1)} ')
      .replaceAll('₹', ' ₹');
  final out = <String>[];
  for (final raw in s.split(RegExp(r'\s+'))) {
    final t = raw.replaceAll(_edges, '');
    if (t.isEmpty) continue;
    // "₹500": keep the number, the marker is only a hint.
    if (t != '₹' && t.startsWith('₹')) {
      out
        ..add('₹')
        ..add(t.substring(1));
    } else {
      out.add(t);
    }
  }
  return out;
}

/// Reads [q] relative to [today] (`yyyy-mm-dd`).
PlainQuery parsePlainQuery(String q, String today) {
  final toks = tokenize(q);
  final words = <String>[];
  double? min;
  double? max;
  String? from;
  String? to;
  String? type;
  var bookmarked = false;
  String? amountLabel;
  String? dateLabel;

  var i = 0;
  while (i < toks.length) {
    final t = toks[i];
    if (_bookmark.contains(t)) {
      bookmarked = true;
      i++;
      continue;
    }
    if (_types.containsKey(t)) {
      type = _types[t];
      i++;
      continue;
    }
    final d = _readDate(toks, i, today);
    if (d != null) {
      from = d.from;
      to = d.to;
      dateLabel = d.label;
      i = d.next;
      continue;
    }
    final a = _readAmount(toks, i);
    if (a != null) {
      min = a.min;
      max = a.max;
      amountLabel = a.label;
      i = a.next;
      continue;
    }
    if (!_stop.contains(t) && !_marker.contains(t)) words.add(t);
    i++;
  }

  return PlainQuery(
    words: words,
    min: min,
    max: max,
    from: from,
    to: to,
    type: type,
    bookmarked: bookmarked,
    labels: [
      if (type != null) _typeLabel[type]!,
      ?amountLabel,
      ?dateLabel,
      if (bookmarked) 'Bookmarked',
    ],
  );
}

// ------------------------------------------------------------------ match

/// One transaction as the search reads it.
typedef SearchRow = ({
  String type,
  double amount,
  String day,
  String text,
  bool bookmarked,
});

bool matchesPlainQuery(SearchRow row, PlainQuery q) {
  if (q.type != null && row.type != q.type) return false;
  if (q.bookmarked && !row.bookmarked) return false;
  final amt = row.amount.isFinite ? row.amount.abs() : 0.0;
  if (q.min != null && amt < q.min!) return false;
  if (q.max != null && amt > q.max!) return false;
  if (q.from != null && row.day.compareTo(q.from!) < 0) return false;
  if (q.to != null && row.day.compareTo(q.to!) > 0) return false;
  if (q.words.isNotEmpty) {
    final text = row.text.toLowerCase();
    if (!q.words.every(text.contains)) return false;
  }
  return true;
}

typedef QueryTotals = ({int count, double moneyOut, double moneyIn});

/// The rows' totals: spends out, income in; transfers only count.
QueryTotals queryTotals(Iterable<({String type, double amount})> rows) {
  var count = 0;
  var moneyOut = 0.0;
  var moneyIn = 0.0;
  for (final r in rows) {
    count++;
    final a = r.amount.isFinite ? r.amount.abs() : 0.0;
    if (r.type == 'expense') {
      moneyOut += a;
    } else if (r.type == 'income') {
      moneyIn += a;
    }
  }
  return (count: count, moneyOut: _round2(moneyOut), moneyIn: _round2(moneyIn));
}
