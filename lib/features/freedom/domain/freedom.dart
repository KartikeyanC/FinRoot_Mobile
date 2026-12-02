import 'dart:math' as math;

import '../../../core/money/currency.dart';

/// Freedom — "am I going to be okay?" worked out from what FinRoot already
/// holds: a freedom number (a year's spending × a multiple), how much of a
/// month passive income pays for, the emergency fund, and the runway without
/// income.
///
/// Pure. Mirrors the web's `src/lib/freedom.ts` rule for rule, and reads the
/// same workspace setting (`freedom_plan`) — change both together.
///
/// Rules of thumb, not advice: no returns, tax or inflation are forecast.
class FreedomPlan {
  const FreedomPlan({
    this.multiple = 30,
    this.emergencyMonths = 6,
    this.monthlySpend = 0,
    this.countProperty = false,
  });

  static const defaults = FreedomPlan();

  /// The choices the screen offers (same as the web).
  static const multiples = [25, 30, 33, 40, 50];
  static const emergencyChoices = [3, 6, 9, 12];

  /// Freedom number = a year's spending × this.
  final num multiple;

  /// Emergency fund target, in months of spending.
  final num emergencyMonths;

  /// Monthly spending typed by the person; 0 = use the recorded average.
  final double monthlySpend;

  /// Count property and "Other assets" toward the freedom number.
  final bool countProperty;

  /// Reads a stored plan defensively: a malformed part is its default.
  factory FreedomPlan.fromJson(Object? value) {
    final v = value is Map ? value : const <String, dynamic>{};
    num pick(Object? n, num lo, num hi, num fallback) =>
        n is num && n.isFinite && n >= lo && n <= hi ? n : fallback;
    final property = v['count_property'];
    return FreedomPlan(
      multiple: pick(v['multiple'], 1, 100, defaults.multiple),
      emergencyMonths: pick(
        v['emergency_months'],
        1,
        60,
        defaults.emergencyMonths,
      ),
      monthlySpend: pick(v['monthly_spend'], 0, 1e12, 0).toDouble(),
      countProperty: property is bool ? property : defaults.countProperty,
    );
  }

  Map<String, Object> toJson() => {
    'multiple': multiple,
    'emergency_months': emergencyMonths,
    'monthly_spend': monthlySpend,
    'count_property': countProperty,
  };

  @override
  bool operator ==(Object other) =>
      other is FreedomPlan &&
      other.multiple == multiple &&
      other.emergencyMonths == emergencyMonths &&
      other.monthlySpend == monthlySpend &&
      other.countProperty == countProperty;

  @override
  int get hashCode =>
      Object.hash(multiple, emergencyMonths, monthlySpend, countProperty);
}

/// Months of history asked for: twelve full ones, plus the current one.
const kFreedomHistoryMonths = 13;

typedef SpendAverage = ({double monthly, int months});

/// Average monthly spending over full months only, in rupees.
///
/// [spend] is rupees per `YYYY-MM`. The current month (and anything later) is
/// left out: a half-finished month would pull the average down. So is a month
/// with nothing recorded — it means FinRoot wasn't being used, not that the
/// person lived on ₹0.
SpendAverage averageSpend(
  Iterable<({String month, double spent})> spend, {
  DateTime? now,
}) {
  final t = now ?? DateTime.now();
  final current =
      '${t.year.toString().padLeft(4, '0')}-'
      '${t.month.toString().padLeft(2, '0')}';
  final full = [
    for (final m in spend)
      if (m.month.compareTo(current) < 0 && m.spent > 0) m.spent,
  ];
  if (full.isEmpty) return (monthly: 0, months: 0);
  return (
    monthly: full.reduce((a, b) => a + b) / full.length,
    months: full.length,
  );
}

/// How easily money can be used.
enum MoneyKind {
  cash('Bank, wallet and cash'),
  deposits('Fixed and recurring deposits'),
  market('Stocks, funds, bonds, gold, crypto'),
  locked('Provident fund'),
  property('Property and other assets');

  const MoneyKind(this.label);
  final String label;
}

MoneyKind investmentKind(String asset) => switch (asset) {
  'fd' || 'rd' => MoneyKind.deposits,
  'pf' => MoneyKind.locked,
  'real_estate' => MoneyKind.property,
  _ => MoneyKind.market,
};

/// null = not money you have (a credit card).
MoneyKind? accountKind(String type) => switch (type) {
  'credit' => null,
  'investment' => MoneyKind.market,
  _ => MoneyKind.cash,
};

MoneyKind manualKind(String group) => switch (group) {
  'liquid' || 'bank' => MoneyKind.cash,
  'other_asset' => MoneyKind.property,
  _ => MoneyKind.market,
};

typedef FreedomAssets = Map<MoneyKind, double>;

FreedomAssets freedomAssets({
  Iterable<({String type, double balance})> accounts = const [],
  Iterable<({String asset, double current, String currency})> investments =
      const [],
  Iterable<({String group, double amount})> manual = const [],
}) {
  final out = {for (final k in MoneyKind.values) k: 0.0};
  void add(MoneyKind k, double v) => out[k] = out[k]! + v;
  for (final a in accounts) {
    final kind = accountKind(a.type);
    if (kind != null) add(kind, a.balance);
  }
  for (final r in investments) {
    add(investmentKind(r.asset), toInr(r.current, r.currency));
  }
  for (final m in manual) {
    add(manualKind(m.group), m.amount);
  }
  return out;
}

typedef FreedomLoans = ({double home, double other});

/// What is owed, with home loans apart: they only count when the home does.
FreedomLoans freedomLoans(Iterable<({String group, double amount})> items) {
  var home = 0.0, other = 0.0;
  for (final i in items) {
    if (i.group == 'home_loan') {
      home += i.amount;
    } else {
      other += i.amount;
    }
  }
  return (home: home, other: other);
}

enum SpendSource { typed, average, none }

class FreedomFigures {
  const FreedomFigures._({
    required this.monthly,
    required this.source,
    required this.target,
    required this.counted,
    required this.loansCounted,
    required this.progress,
    required this.gap,
    required this.passiveCover,
    required this.safe,
    required this.emergencyTarget,
    required this.emergencyGap,
    required this.emergencyMonths,
    required this.usable,
    required this.runwayMonths,
  });

  factory FreedomFigures.of({
    required FreedomPlan plan,
    required SpendAverage average,
    required double passive,
    required FreedomAssets assets,
    required FreedomLoans loans,
  }) {
    final typed = plan.monthlySpend > 0;
    final monthly = typed ? plan.monthlySpend : average.monthly;
    final known = monthly > 0;
    double of(MoneyKind k) => assets[k] ?? 0;

    final loansCounted = loans.other + (plan.countProperty ? loans.home : 0);
    final counted =
        of(MoneyKind.cash) +
        of(MoneyKind.deposits) +
        of(MoneyKind.market) +
        of(MoneyKind.locked) +
        (plan.countProperty ? of(MoneyKind.property) : 0) -
        loansCounted;
    final target = monthly * 12 * plan.multiple;
    final safe = of(MoneyKind.cash) + of(MoneyKind.deposits);
    final usable = safe + of(MoneyKind.market);
    final emergencyTarget = monthly * plan.emergencyMonths;
    double? monthsOf(double money) =>
        known ? math.max(0.0, money) / monthly : null;

    return FreedomFigures._(
      monthly: monthly,
      source: typed
          ? SpendSource.typed
          : known
          ? SpendSource.average
          : SpendSource.none,
      target: target,
      counted: counted,
      loansCounted: loansCounted,
      progress: target > 0 ? (counted / target).clamp(0.0, 1.0) : 0,
      gap: math.max(0.0, target - counted),
      passiveCover: known ? passive / monthly : null,
      safe: safe,
      emergencyTarget: emergencyTarget,
      emergencyGap: math.max(0.0, emergencyTarget - safe),
      emergencyMonths: monthsOf(safe),
      usable: usable,
      runwayMonths: monthsOf(usable),
    );
  }

  /// Spending used for every figure below; 0 = not known yet.
  final double monthly;
  final SpendSource source;

  /// Freedom number.
  final double target;

  /// Assets that count, less the loans that count. Can be negative.
  final double counted;
  final double loansCounted;

  /// 0..1.
  final double progress;
  final double gap;

  /// Share of a month passive income pays for; null until spending is known.
  final double? passiveCover;

  /// Cash and deposits.
  final double safe;
  final double emergencyTarget;
  final double emergencyGap;

  /// Months the safe money lasts; null until spending is known.
  final double? emergencyMonths;

  /// Safe money plus what could be sold. No provident fund, no property.
  final double usable;
  final double? runwayMonths;

  bool get known => source != SpendSource.none;
}

/// "4.2 months", "1 month", "3.5 years": rounded down so it never flatters.
String formatMonths(double months) {
  String down(double n) {
    final v = (n * 10 + 1e-9).floorToDouble() / 10;
    return v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
  }

  if (months >= 24) return '${down(months / 12)} years';
  final m = down(months);
  return '$m ${m == '1' ? 'month' : 'months'}';
}

/// Whole percent, rounded down: 99.6% is not "100%, done".
String formatShare(double ratio) => '${(ratio * 100 + 1e-9).floor()}%';
