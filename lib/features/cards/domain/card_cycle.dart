/// Credit-card billing cycles (R4 of the Fold-parity plan: #25, #32, #33).
///
/// A card's statement is made on its statement day each month (31 in a
/// 30-day month falls on the 30th). A cycle is named by the month its
/// statement is made in, `yyyy-mm`, and runs from the day after the previous
/// statement to this statement's day, both included.
///
/// Pure, on `yyyy-mm-dd` strings, so a time zone can never move a spend into
/// the next cycle. The web's twin is `src/lib/cards/cardCycle.ts`; both run
/// the cases in `card_cycle_vectors.json`, byte-identical in the two apps.
///
/// The per-card facts live in workspace settings (no migration):
///  - `card_details`     {accountId: {limit?, statementDay?}}
///  - `card_due_days`    {accountId: {day, lead}}
///  - `card_cycle_moves` {transactionId: "yyyy-mm"}: a spend counted in
///                       another cycle than its date says (#25)
library;

const cardDetailsSettingKey = 'card_details';
const cardDueDaysSettingKey = 'card_due_days';
const cardCycleMovesSettingKey = 'card_cycle_moves';

/// A card's limit (rupees) and statement day (1–31).
class CardDetails {
  const CardDetails({this.limit, this.statementDay});

  final double? limit;
  final int? statementDay;

  bool get isEmpty => limit == null && statementDay == null;

  Map<String, Object> toJson() => {
    if (limit != null) 'limit': _jsonNumber(limit!),
    'statementDay': ?statementDay,
  };

  @override
  bool operator ==(Object other) =>
      other is CardDetails &&
      other.limit == limit &&
      other.statementDay == statementDay;

  @override
  int get hashCode => Object.hash(limit, statementDay);

  @override
  String toString() => 'CardDetails(limit: $limit, statementDay: $statementDay)';
}

/// When a card's bill is due, and how early to remind (the web's
/// `card_due_days`; the web turns it into the monthly reminder).
class CardDue {
  const CardDue({required this.day, this.lead = '3d'});

  final int day;

  /// `exact` | `1d` | `3d`.
  final String lead;

  Map<String, Object> toJson() => {'day': day, 'lead': lead};

  @override
  bool operator ==(Object other) =>
      other is CardDue && other.day == day && other.lead == lead;

  @override
  int get hashCode => Object.hash(day, lead);
}

const cardDueLeads = ['3d', '1d', 'exact'];

/// Whole numbers stay ints in the JSON, like the web writes them.
Object _jsonNumber(double v) => v == v.roundToDouble() ? v.toInt() : v;

bool isDay(Object? n) => n is int && n >= 1 && n <= 31;

final _cycle = RegExp(r'^\d{4}-(0[1-9]|1[0-2])$');
bool isCycle(Object? s) => s is String && _cycle.hasMatch(s);

String _pad(int n) => n.toString().padLeft(2, '0');

int _lastDayOf(int y, int m) => DateTime.utc(y, m + 1, 0).day;

(int, int, int) _parts(String day) {
  final p = day.substring(0, 10).split('-').map(int.parse).toList();
  return (p[0], p[1], p[2]);
}

/// `yyyy-mm` moved by [n] months.
String shiftCycle(String cycle, int n) {
  final p = cycle.split('-').map(int.parse).toList();
  final i = p[0] * 12 + (p[1] - 1) + n;
  final y = (i / 12).floor();
  final m = i - y * 12 + 1;
  return '$y-${_pad(m)}';
}

/// The statement date of [cycle]: `yyyy-mm-dd`.
String statementDate(String cycle, int statementDay) {
  final p = cycle.split('-').map(int.parse).toList();
  final d = statementDay < _lastDayOf(p[0], p[1])
      ? statementDay
      : _lastDayOf(p[0], p[1]);
  return '${p[0]}-${_pad(p[1])}-${_pad(d)}';
}

String _addDays(String day, int n) {
  final (y, m, d) = _parts(day);
  final t = DateTime.utc(y, m, d + n);
  return '${t.year}-${_pad(t.month)}-${_pad(t.day)}';
}

/// The cycle whose dates hold [day]: the first statement on or after it.
String cycleOf(String day, int statementDay) {
  final (y, m, _) = _parts(day);
  final here = '$y-${_pad(m)}';
  return day.substring(0, 10).compareTo(statementDate(here, statementDay)) <= 0
      ? here
      : shiftCycle(here, 1);
}

/// The first and last day of [cycle], both included.
({String start, String end}) cycleRange(String cycle, int statementDay) => (
  start: _addDays(statementDate(shiftCycle(cycle, -1), statementDay), 1),
  end: statementDate(cycle, statementDay),
);

/// When [cycle]'s bill is due: the first [dueDay] after the statement date
/// (31 in a short month is its last day).
String dueDateOf(String cycle, int statementDay, int dueDay) {
  final stmt = statementDate(cycle, statementDay);
  var next = cycle;
  for (var i = 0; i < 2; i++) {
    final due = statementDate(next, dueDay);
    if (due.compareTo(stmt) > 0) return due;
    next = shiftCycle(next, 1);
  }
  return statementDate(shiftCycle(cycle, 1), dueDay);
}

/// The local calendar day of [at], `yyyy-mm-dd`. `occurred_at` is stored in
/// UTC; the cache hands back a [DateTime] that must be read in local time,
/// or 16 Nov 01:30 in India would count as 15 Nov.
String localDay(DateTime at) {
  final l = at.toLocal();
  return '${l.year}-${_pad(l.month)}-${_pad(l.day)}';
}

/// The cycle a transaction counts in: its move when it has one, else by its
/// (local) day.
String txnCycle(
  String id,
  String day,
  int statementDay,
  Map<String, String> moves,
) {
  final moved = moves[id];
  return isCycle(moved) ? moved! : cycleOf(day, statementDay);
}

/// The three cycles a spend may be counted in: the one before its own, its
/// own and the next.
List<String> cycleChoices(String day, int statementDay) {
  final own = cycleOf(day, statementDay);
  return [shiftCycle(own, -1), own, shiftCycle(own, 1)];
}

/// [moves] with [txnId] counted in [cycle]; choosing the cycle its date
/// already gives removes the move.
Map<String, String> withMove(
  Map<String, String> moves,
  String txnId,
  String day,
  int statementDay,
  String? cycle,
) {
  final next = {...moves};
  if (cycle == null || cycle == cycleOf(day, statementDay)) {
    next.remove(txnId);
  } else {
    next[txnId] = cycle;
  }
  return next;
}

const _monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// `Nov 2026` for `2026-11`.
String cycleName(String cycle) {
  final p = cycle.split('-').map(int.parse).toList();
  return '${_monthNames[p[1] - 1]} ${p[0]}';
}

/// `5 Dec` (or `5 Dec 2027` outside [thisYear]) for `yyyy-mm-dd`.
String shortDay(String day, {int? thisYear}) {
  final (y, m, d) = _parts(day);
  final base = '$d ${_monthNames[m - 1]}';
  return thisYear == null || thisYear == y ? base : '$base $y';
}

/// Reads the stored setting, keeping only well-formed entries.
Map<String, CardDetails> parseCardDetails(Object? raw) {
  final out = <String, CardDetails>{};
  if (raw is! Map) return out;
  raw.forEach((id, v) {
    if (id is! String || v is! Map) return;
    final limit = v['limit'];
    final sday = v['statementDay'];
    final d = CardDetails(
      limit: limit is num && limit > 0 ? limit.toDouble() : null,
      statementDay: sday is num && sday == sday.roundToDouble() && isDay(sday.toInt())
          ? sday.toInt()
          : null,
    );
    if (!d.isEmpty) out[id] = d;
  });
  return out;
}

/// The setting with [id]'s details set, or removed when empty.
Map<String, CardDetails> withCardDetails(
  Map<String, CardDetails> setting,
  String id,
  CardDetails? details,
) {
  final next = {...setting};
  final clean = parseCardDetails({id: details?.toJson() ?? const {}})[id];
  if (clean != null) {
    next[id] = clean;
  } else {
    next.remove(id);
  }
  return next;
}

/// The web's `card_due_days`, keeping only well-formed entries.
Map<String, CardDue> parseCardDues(Object? raw) {
  final out = <String, CardDue>{};
  if (raw is! Map) return out;
  raw.forEach((id, v) {
    if (id is! String || v is! Map) return;
    final day = v['day'];
    if (day is! num || !isDay(day.toInt()) || day != day.roundToDouble()) {
      return;
    }
    final lead = v['lead'];
    out[id] = CardDue(
      day: day.toInt(),
      lead: lead is String && cardDueLeads.contains(lead) ? lead : '3d',
    );
  });
  return out;
}

/// `{txnId: "yyyy-mm"}`, keeping only well-formed moves.
Map<String, String> parseCycleMoves(Object? raw) {
  final out = <String, String>{};
  if (raw is! Map) return out;
  raw.forEach((id, v) {
    if (id is String && isCycle(v)) out[id] = v as String;
  });
  return out;
}
