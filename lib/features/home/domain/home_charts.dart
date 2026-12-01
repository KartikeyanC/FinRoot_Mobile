import 'package:flutter/foundation.dart' show immutable;
import 'package:intl/intl.dart';

/// The figures behind the graphs (design v2,
/// `design-system/FinRoot-Graphs.html`): investments by type, income and
/// spending by month, budget pace and net worth by month. Pure, so the web's
/// copies can be checked against the same cases.

/// The six types the Investments card shows. A donut or bar row reads badly
/// past six, so bonds, FD, RD and PF share one: they are all money lent out
/// at a known rate.
enum InvestmentGroup {
  stocks('Stocks', 'Stocks'),
  funds('Mutual funds', 'Funds'),
  deposits('Deposits & bonds', 'Deposits'),
  gold('Gold', 'Gold'),
  estate('Real estate', 'Estate'),
  crypto('Crypto', 'Crypto');

  const InvestmentGroup(this.label, this.short);

  final String label;

  /// Fits under a bar on a phone.
  final String short;
}

/// The group an asset key (`InvestmentRecord.asset`) belongs to; null for a
/// key this app does not know.
InvestmentGroup? investmentGroupOf(String asset) => switch (asset) {
  'stocks' => InvestmentGroup.stocks,
  'mutual_funds' => InvestmentGroup.funds,
  'bonds' || 'fd' || 'rd' || 'pf' => InvestmentGroup.deposits,
  'gold' => InvestmentGroup.gold,
  'real_estate' => InvestmentGroup.estate,
  'crypto' => InvestmentGroup.crypto,
  _ => null,
};

class GroupValue {
  const GroupValue(this.group, {required this.now, required this.invested});

  final InvestmentGroup group;
  final double now;
  final double invested;

  /// Gain on what was put in, in percent; 0 when nothing was put in.
  double get changePct => invested > 0 ? (now - invested) / invested * 100 : 0;
}

/// Holdings summed per group, in the fixed group order, leaving out groups
/// with nothing in them.
List<GroupValue> groupInvestments(
  Iterable<({String asset, double now, double invested})> holdings,
) {
  final now = <InvestmentGroup, double>{};
  final put = <InvestmentGroup, double>{};
  for (final h in holdings) {
    final g = investmentGroupOf(h.asset);
    if (g == null) continue;
    now[g] = (now[g] ?? 0) + h.now;
    put[g] = (put[g] ?? 0) + h.invested;
  }
  return [
    for (final g in InvestmentGroup.values)
      if ((now[g] ?? 0) > 0 || (put[g] ?? 0) > 0)
        GroupValue(g, now: now[g] ?? 0, invested: put[g] ?? 0),
  ];
}

/// Index of the biggest group by value now (the one a chart starts on).
int biggestGroup(List<GroupValue> groups) {
  var best = 0;
  for (var i = 1; i < groups.length; i++) {
    if (groups[i].now > groups[best].now) best = i;
  }
  return best;
}

class FlowMonth {
  const FlowMonth({
    required this.month,
    required this.income,
    required this.spent,
    this.partial = false,
  });

  /// First day of the month.
  final DateTime month;
  final double income;
  final double spent;

  /// The month [now] is in: its figures are "so far".
  final bool partial;

  String get label => DateFormat('MMM').format(month);
  double get saved => income - spent;
  bool get overspent => spent > income;
}

/// The [count] months ending with the one [now] is in, oldest first. A month
/// the series leaves out (no entries) is there with zeros, so the bars stay
/// a calendar.
List<FlowMonth> lastMonths(
  Iterable<({String month, double income, double spent})> series,
  DateTime now, {
  int count = 6,
}) {
  final byKey = {for (final p in series) p.month: p};
  return [
    for (var i = count - 1; i >= 0; i--)
      () {
        final m = DateTime(now.year, now.month - i);
        final key = '${m.year}-${m.month.toString().padLeft(2, '0')}';
        final p = byKey[key];
        return FlowMonth(
          month: m,
          income: p?.income ?? 0,
          spent: p?.spent ?? 0,
          partial: i == 0,
        );
      }(),
  ];
}

enum BudgetPace { onTrack, fast, over }

/// Over the limit; ahead of an even pace for the day of the month (with a
/// little slack, so day one is not already "fast"); or on track.
BudgetPace budgetPace({
  required double spent,
  required double limit,
  required DateTime now,
}) {
  if (limit <= 0) return spent > 0 ? BudgetPace.over : BudgetPace.onTrack;
  if (spent > limit) return BudgetPace.over;
  final days = DateTime(now.year, now.month + 1, 0).day;
  return spent / limit > now.day / days + 0.03
      ? BudgetPace.fast
      : BudgetPace.onTrack;
}

/// Days left in [now]'s month, counting today.
int daysLeftInMonth(DateTime now) =>
    DateTime(now.year, now.month + 1, 0).day - now.day + 1;

/// The month's budgets as one allowance: what is left across every budget,
/// what that comes to per day for the rest of the month, and how far through
/// the budget and the month the household is. Home's hero leads with it, so
/// the first number on screen answers "how much can we still spend?".
@immutable
class MonthAllowance {
  const MonthAllowance({
    required this.limit,
    required this.spent,
    required this.day,
    required this.daysInMonth,
  });

  final double limit;
  final double spent;

  /// Today's day of the month, 1-based.
  final int day;
  final int daysInMonth;

  /// What is left; negative once the budgets are overspent.
  double get left => limit - spent;
  bool get over => spent > limit;

  /// Days left, counting today.
  int get daysLeft => daysInMonth - day + 1;

  /// Spread evenly over the days left; nothing once overspent.
  double get perDay => over || daysLeft <= 0 ? 0 : left / daysLeft;

  /// How much of the budget is spent, 0–1.
  double get spentFraction =>
      limit <= 0 ? (spent > 0 ? 1 : 0) : (spent / limit).clamp(0.0, 1.0);

  /// How far through the month today is, 0–1 (the end of today).
  double get dayFraction => daysInMonth <= 0 ? 0 : day / daysInMonth;

  BudgetPace pace(DateTime now) =>
      budgetPace(spent: spent, limit: limit, now: now);
}

MonthAllowance monthAllowance({
  required double limit,
  required double spent,
  required DateTime now,
}) => MonthAllowance(
  limit: limit,
  spent: spent,
  day: now.day,
  daysInMonth: DateTime(now.year, now.month + 1, 0).day,
);

/// One value per month: the last snapshot taken in it. Oldest first.
List<({DateTime month, double value})> monthlyNetWorth(
  Iterable<({DateTime on, double value})> snapshots,
) {
  final last = <String, ({DateTime on, double value})>{};
  for (final s in snapshots) {
    final key = '${s.on.year}-${s.on.month}';
    final had = last[key];
    if (had == null || !s.on.isBefore(had.on)) last[key] = s;
  }
  final out = [
    for (final s in last.values)
      (month: DateTime(s.on.year, s.on.month), value: s.value),
  ]..sort((a, b) => a.month.compareTo(b.month));
  return out;
}

/// The Net worth screen's range row.
enum WorthRange {
  m3('3M', 3),
  m6('6M', 6),
  y1('1Y', 12),
  all('All', null);

  const WorthRange(this.label, this.months);

  final String label;
  final int? months;

  /// How the chip under the headline says the span: "3 months", "a year".
  String get span => switch (this) {
    WorthRange.m3 => '3 months',
    WorthRange.m6 => '6 months',
    WorthRange.y1 => 'a year',
    WorthRange.all => 'all time',
  };

  List<T> take<T>(List<T> monthly) {
    final n = months;
    if (n == null || monthly.length <= n) return monthly;
    return monthly.sublist(monthly.length - n);
  }
}
