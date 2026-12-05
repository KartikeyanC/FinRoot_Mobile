import 'dart:convert';

/// The Cash flow card on Home (R4 of the Fold-parity plan, #31; Fold's Cash
/// Flow widget): money in, money out and money invested for a period, over
/// all accounts or the ones picked. The choices are remembered on the phone.
///
/// Pure. The web's twin is `src/lib/cashFlow.ts`; both run
/// `cash_flow_vectors.json`, byte-identical in the two apps.
///
/// Rules:
///  - Money in: income. Money out: expenses, except the "Investment" category.
///  - Invested: expenses in the "Investment" category, plus transfers into an
///    account of type "investment". Other transfers move money between the
///    person's own accounts and count nowhere.
///  - Picking accounts keeps the rows paid from (or into, for income) those
///    accounts; for "invested" transfers, the account the money left.
///  - Left over = in − out − invested.

enum CashFlowPeriod {
  month('month', 'This month'),
  lastMonth('last-month', 'Last month'),
  threeMonths('3months', 'Last 3 months'),
  year('year', 'This year');

  const CashFlowPeriod(this.id, this.label);
  final String id;
  final String label;

  static CashFlowPeriod? fromId(Object? id) {
    for (final p in values) {
      if (p.id == id) return p;
    }
    return null;
  }
}

class CashFlowView {
  const CashFlowView({this.period = CashFlowPeriod.month, this.accounts = const []});

  final CashFlowPeriod period;

  /// Empty = every account.
  final List<String> accounts;

  CashFlowView copyWith({CashFlowPeriod? period, List<String>? accounts}) =>
      CashFlowView(
        period: period ?? this.period,
        accounts: accounts ?? this.accounts,
      );

  String encode() => jsonEncode({'period': period.id, 'accounts': accounts});

  /// A stored view, with anything unknown replaced by the default.
  static CashFlowView parse(Object? raw) {
    Object? value = raw;
    if (raw is String) {
      try {
        value = jsonDecode(raw);
      } catch (_) {
        return const CashFlowView();
      }
    }
    if (value is! Map) return const CashFlowView();
    final accounts = value['accounts'];
    return CashFlowView(
      period: CashFlowPeriod.fromId(value['period']) ?? CashFlowPeriod.month,
      accounts: accounts is List
          ? [for (final a in accounts) if (a is String) a]
          : const [],
    );
  }
}

/// SharedPreferences key for the remembered view (per device).
const cashFlowViewPrefKey = 'cash_flow_view';

const investmentCategory = 'Investment';

/// One transaction as the card needs it. [day] is the local `yyyy-mm-dd`.
typedef CashFlowTxn = ({
  String type,
  double amount,
  String day,
  String category,
  String? accountId,
  String? transferToAccountId,
});

class CashFlow {
  const CashFlow({
    required this.from,
    required this.to,
    required this.moneyIn,
    required this.moneyOut,
    required this.invested,
    required this.left,
  });

  final String from;
  final String to;
  final double moneyIn;
  final double moneyOut;
  final double invested;
  final double left;
}

String _pad(int n) => n.toString().padLeft(2, '0');
int _lastDay(int y, int m) => DateTime.utc(y, m + 1, 0).day;

/// The days [period] covers, given [today] (`yyyy-mm-dd`).
({String from, String to}) cashFlowRange(CashFlowPeriod period, String today) {
  final p = today.split('-').map(int.parse).toList();
  final y = p[0];
  final m = p[1];
  (int, int) monthStart(int yy, int mm) {
    final i = yy * 12 + (mm - 1);
    final ny = (i / 12).floor();
    return (ny, i - ny * 12 + 1);
  }

  switch (period) {
    case CashFlowPeriod.lastMonth:
      final (ly, lm) = monthStart(y, m - 1);
      return (from: '$ly-${_pad(lm)}-01', to: '$ly-${_pad(lm)}-${_pad(_lastDay(ly, lm))}');
    case CashFlowPeriod.threeMonths:
      final (sy, sm) = monthStart(y, m - 2);
      return (from: '$sy-${_pad(sm)}-01', to: '$y-${_pad(m)}-${_pad(_lastDay(y, m))}');
    case CashFlowPeriod.year:
      return (from: '$y-01-01', to: '$y-12-31');
    case CashFlowPeriod.month:
      return (from: '$y-${_pad(m)}-01', to: '$y-${_pad(m)}-${_pad(_lastDay(y, m))}');
  }
}

double _round2(double n) => (n * 100).round() / 100;

/// R5: what an income or expense counts as once the Refund Center has matched
/// [refunded] to it (an expense's repayments, or the part of a repayment that
/// paid back expenses): [amount] less that, never below 0. Transfers are
/// never matched. Left over is the same either way. The web passes
/// `refunded` into cashFlow(); here it is netted before, in
/// cashFlowTxnOf().
double cashFlowNet(String type, double amount, double refunded) {
  if (type == 'transfer' || refunded == 0) return amount;
  final a = (amount.abs() * 100).round();
  final r = (refunded.abs() * 100).round();
  return (a - (r < a ? r : a)) / 100;
}

CashFlow cashFlow(
  List<CashFlowTxn> txns,
  Map<String, String> accountTypes,
  CashFlowView view,
  String today,
) {
  final range = cashFlowRange(view.period, today);
  final picked = view.accounts.isEmpty ? null : view.accounts.toSet();
  bool keeps(String? id) => picked == null || (id != null && picked.contains(id));
  var moneyIn = 0.0;
  var moneyOut = 0.0;
  var invested = 0.0;
  for (final t in txns) {
    if (t.day.compareTo(range.from) < 0 || t.day.compareTo(range.to) > 0) continue;
    final amt = t.amount.isFinite ? t.amount.abs() : 0.0;
    switch (t.type) {
      case 'income':
        if (keeps(t.accountId)) moneyIn += amt;
      case 'expense':
        if (!keeps(t.accountId)) continue;
        if (t.category == investmentCategory) {
          invested += amt;
        } else {
          moneyOut += amt;
        }
      case 'transfer':
        final dest = t.transferToAccountId;
        if (dest == null || accountTypes[dest] != 'investment') continue;
        if (t.accountId != null && accountTypes[t.accountId] == 'investment') continue;
        if (keeps(t.accountId)) invested += amt;
    }
  }
  moneyIn = _round2(moneyIn);
  moneyOut = _round2(moneyOut);
  invested = _round2(invested);
  return CashFlow(
    from: range.from,
    to: range.to,
    moneyIn: moneyIn,
    moneyOut: moneyOut,
    invested: invested,
    left: _round2(moneyIn - moneyOut - invested),
  );
}
