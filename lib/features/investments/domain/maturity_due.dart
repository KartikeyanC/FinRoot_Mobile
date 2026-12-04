import '../../../core/money/currency.dart';
import '../../../core/money/money_format.dart';
import '../../notifications/domain/planned_notification.dart';
import 'bond.dart';
import 'investment.dart';

/// Fixed and recurring deposits (and bonds) maturing soon — R1 spec §3.
///
/// * FD: `fields.start_date` + `fields.tenure` years (5 when not given, as
///   the web form assumes).
/// * RD: `fields.start_date` + `fields.months` months (12 when not given).
/// * Bond: the bond's own maturity date, when its terms carry one.
///
/// Money coming in: these show in the upcoming list but are never counted as
/// bills in Free to spend.

/// `fields.start_date`, the day an FD or RD was opened.
const fdStartDateKey = 'start_date';

/// FD tenure in years (web key), and RD duration in months (web key).
const fdTenureKey = 'tenure';
const rdMonthsKey = 'months';

/// FD tenure when none is stored, in years.
const kDefaultFdTenureYears = 5;

/// RD duration when none is stored, in months.
const kDefaultRdMonths = 12;

DateTime? _date(Object? v) {
  final s = '${v ?? ''}'.trim();
  if (s.length < 10) return null;
  final d = DateTime.tryParse(s.substring(0, 10));
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

double? _num(Object? v) {
  final n = v is num ? v.toDouble() : double.tryParse('${v ?? ''}'.trim());
  return n == null || !n.isFinite ? null : n;
}

/// The stored start date of an FD or RD, or null.
DateTime? depositStartDate(InvestmentRecord r) =>
    _date(r.fields[fdStartDateKey]);

/// When [r] matures, or null when that can't be known.
DateTime? maturityDateOf(InvestmentRecord r) {
  switch (r.asset) {
    case 'fd':
      final start = depositStartDate(r);
      if (start == null) return null;
      final years = _num(r.fields[fdTenureKey]);
      final tenure = years != null && years > 0
          ? years
          : kDefaultFdTenureYears.toDouble();
      return addMonths(start, (tenure * 12).round());
    case 'rd':
      final start = depositStartDate(r);
      if (start == null) return null;
      final months = _num(r.fields[rdMonthsKey]);
      final duration = months != null && months > 0
          ? months
          : kDefaultRdMonths.toDouble();
      return addMonths(start, duration.round());
    case 'bonds':
      return r.bond?.maturityDate;
    default:
      return null;
  }
}

/// What it pays out at maturity, in rupees.
double maturityAmountOf(InvestmentRecord r) {
  final bondValue = r.asset == 'bonds' ? r.bond?.maturityValue : null;
  final raw = bondValue != null && bondValue > 0
      ? bondValue
      : r.current.amount.toDouble();
  return toInr(raw, r.currency);
}

/// "HDFC Bank FD matures", "SBI RD matures", "NHAI 2031 bond matures".
String maturityTitleOf(InvestmentRecord r) {
  final bank = '${r.fields['bank'] ?? ''}'.trim();
  final name = r.name.trim();
  return switch (r.asset) {
    'fd' => '${bank.isNotEmpty ? bank : name} FD matures',
    'rd' => '${bank.isNotEmpty ? bank : name} RD matures',
    _ => '$name bond matures',
  };
}

class MaturityItem {
  const MaturityItem({
    required this.id,
    required this.title,
    required this.date,
    required this.daysUntil,
    required this.amount,
  });

  final String id;
  final String title;
  final DateTime date;
  final int daysUntil;

  /// The maturity value, in rupees.
  final double amount;
  String get kind => 'maturity';
}

int _daysBetween(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Holdings maturing from [today] to [today] + [withinDays], soonest first.
List<MaturityItem> maturityDue(
  List<InvestmentRecord> investments,
  DateTime today, {
  int withinDays = 30,
}) {
  final out = <MaturityItem>[];
  for (final r in investments) {
    final date = maturityDateOf(r);
    if (date == null) continue;
    final days = _daysBetween(today, date);
    if (days < 0 || days > withinDays) continue;
    out.add(
      MaturityItem(
        id: r.id,
        title: maturityTitleOf(r),
        date: date,
        daysUntil: days,
        amount: maturityAmountOf(r),
      ),
    );
  }
  out.sort((a, b) => a.date.compareTo(b.date));
  return out;
}

/// Heads-ups 30 and 7 days before each maturity, and one on the day, at
/// [hour]:[minute]; only those still in the future.
List<PlannedNotification> planMaturityNotifications(
  List<InvestmentRecord> investments, {
  DateTime? now,
  int hour = kNotifyHour,
  int minute = 0,
}) {
  final at = now ?? DateTime.now();
  final out = <PlannedNotification>[];
  for (final r in investments) {
    final due = maturityDateOf(r);
    if (due == null) continue;
    final title = maturityTitleOf(r);
    final amount = MoneyFormat.money(maturityAmountOf(r));
    for (final days in const [30, 7, 0]) {
      final fireAt = DateTime(
        due.year,
        due.month,
        due.day - days,
        hour,
        minute,
      );
      if (!fireAt.isAfter(at)) continue;
      final when = switch (days) {
        0 => 'today',
        _ => 'in $days days',
      };
      out.add(
        PlannedNotification(
          id: notificationId('maturity:${r.id}:${isoDate(due)}:d$days'),
          title: title,
          body: 'Matures $when, about $amount. Plan where the money goes.',
          fireAt: fireAt,
          source: 'maturity:${r.id}',
        ),
      );
    }
  }
  out.sort((a, b) => a.fireAt.compareTo(b.fireAt));
  return out;
}
