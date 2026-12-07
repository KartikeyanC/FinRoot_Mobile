import 'package:decimal/decimal.dart';

import '../../../core/money/money.dart';

/// R6 (Fold parity #42, web migration 20261207120000_net_worth_shares.sql):
/// an item owned in part, and what an item was worth over time. The twin of
/// the web's `countedAmount` / `isOwnershipMissing` (`src/lib/netWorthStore.ts`)
/// and `isValuesMissing` (`src/hooks/useNetWorthValues.ts`).
///
/// Both apps tolerate the migration being absent: with no
/// `net_worth_entries.ownership_pct` an item saves without a share and counts
/// at 100 %; with no `net_worth_entry_values` the history shows a hint.

/// A whole item: 100 %.
final Decimal kFullShare = Decimal.fromInt(100);

const kShareNeedsUpdate =
    "Saved, but at 100%: an ownership share needs this month's database "
    'update.';

const kValuesNeedUpdate =
    "Value history arrives with this month's database update.";

/// What an item adds to (or takes from) net worth: its value × your share,
/// to the paisa.
Money countedAmount(Money amount, Decimal share) =>
    Money((amount.amount * share).shift(-2).round(scale: 2), amount.currency);

/// A stored share as it arrives (number, string or null). Missing (an older
/// database) or out of range reads as 100.
Decimal shareFromRow(Object? v) {
  final d = v == null ? null : Decimal.tryParse(v.toString().trim());
  if (d == null || d <= Decimal.zero || d > kFullShare) return kFullShare;
  return d;
}

/// The share typed in the form, to two places as the column keeps it. Empty
/// is 100; null when it is not a number.
Decimal? parseShare(String raw) {
  final t = raw.replaceAll('%', '').trim();
  if (t.isEmpty) return kFullShare;
  return Decimal.tryParse(t)?.round(scale: 2);
}

/// "Your share (%)" field: more than 0, at most 100; empty means 100.
String? validateShare(String? v) {
  final d = parseShare(v ?? '');
  if (d == null) return 'Enter your share as a number';
  if (d <= Decimal.zero) return 'Your share must be more than 0%';
  if (d > kFullShare) return "Your share can't be more than 100%";
  return null;
}

/// "50", "33.33", "12.5" — the share without trailing zeros.
String shareLabel(Decimal share) => share.toString();

/// The database has no `net_worth_entries.ownership_pct` yet: PostgREST
/// PGRST204 ("could not find the column") or Postgres 42703, naming it.
bool isOwnershipMissing({String? code, String? message}) =>
    (code == 'PGRST204' || code == '42703') &&
    RegExp('ownership_pct', caseSensitive: false).hasMatch(message ?? '');

/// `net_worth_entry_values` does not exist yet (42P01 / PGRST205).
bool isValuesMissing({String? code, String? message}) {
  if (code == '42P01' || code == 'PGRST205') return true;
  return RegExp(
    'net_worth_entry_values.*(does not exist|schema cache|could not find)',
    caseSensitive: false,
  ).hasMatch(message ?? '');
}

/// The value of a manual item on a date (`net_worth_entry_values`): the
/// whole item's value, before the ownership share.
class EntryValue {
  const EntryValue({required this.id, required this.value, required this.asOf});

  factory EntryValue.fromRow(Map<String, dynamic> r) => EntryValue(
    id: r['id'] as String,
    value: Money(Decimal.parse((r['value'] ?? 0).toString())),
    asOf: DateTime.parse(r['as_of'] as String),
  );

  final String id;
  final Money value;

  /// A calendar day (no time).
  final DateTime asOf;
}

/// Newest first, each with the change from the value before it (null for
/// the oldest).
List<({EntryValue value, Money? change})> valuesWithChanges(
  List<EntryValue> values,
) {
  final sorted = [...values]..sort((a, b) => b.asOf.compareTo(a.asOf));
  return [
    for (var i = 0; i < sorted.length; i++)
      (
        value: sorted[i],
        change: i + 1 < sorted.length
            ? sorted[i].value - sorted[i + 1].value
            : null,
      ),
  ];
}

/// Today's date in India: the server dates value history in Asia/Kolkata,
/// as both apps show it.
DateTime indiaToday(DateTime now) {
  final t = now.toUtc().add(const Duration(hours: 5, minutes: 30));
  return DateTime(t.year, t.month, t.day);
}

/// `yyyy-mm-dd`, as a `date` column takes it.
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// "Add a past value": a date up to [today] and a value of zero or more.
String? pastValueError(DateTime? date, String valueText, DateTime today) {
  if (date == null ||
      DateTime(date.year, date.month, date.day).isAfter(today)) {
    return 'Pick a date up to today';
  }
  final m = Money.tryParse(valueText);
  if (m == null || m.isNegative) return 'Enter the value on that date';
  if (m > Money.parse('99999999999999.99')) return 'That amount is too large';
  return null;
}
