import 'package:intl/intl.dart';

import '../../../core/money/money_format.dart';

/// Home "Free to spend": what is in the accounts, less card dues and the bills
/// still to pay this month. The same arithmetic as the web
/// (`freeToSpend`, R1 spec §1); both apps test the same cases.

/// One account as the sum needs it. [balance] is in rupees.
typedef FreeAccount = ({String id, String type, double balance, bool archived});

/// One thing coming due. [amount] is already in rupees; [date] is the local
/// calendar day.
typedef FreeDue = ({double amount, DateTime date, bool paid});

class FreeToSpend {
  const FreeToSpend({
    required this.cash,
    required this.cardDues,
    required this.bills,
    required this.billCount,
    required this.free,
    required this.monthEnd,
  });

  /// Σ balance of the accounts that are not credit cards.
  final double cash;

  /// Σ what is owed on credit cards (a negative card balance).
  final double cardDues;

  /// Σ unpaid dues up to [monthEnd], overdue ones included.
  final double bills;
  final int billCount;

  /// `cash − cardDues − bills`. May be negative.
  final double free;

  /// The last day of today's month.
  final DateTime monthEnd;
}

/// The figure, or null when there is no account that holds money (only
/// credit cards, or none): Home then hides the line.
FreeToSpend? freeToSpend({
  required List<FreeAccount> accounts,
  required List<FreeDue> dues,
  required DateTime today,
}) {
  // Archived accounts still count in the totals, as everywhere else.
  final live = accounts;
  if (!live.any((a) => a.type != 'credit')) return null;

  var cash = 0.0;
  var cardDues = 0.0;
  for (final a in live) {
    final b = a.balance.isFinite ? a.balance : 0.0;
    if (a.type == 'credit') {
      if (b < 0) cardDues += -b;
    } else {
      cash += b;
    }
  }

  final monthEnd = DateTime(today.year, today.month + 1, 0);
  var bills = 0.0;
  var count = 0;
  for (final d in dues) {
    if (d.paid || !d.amount.isFinite || d.amount <= 0) continue;
    final day = DateTime(d.date.year, d.date.month, d.date.day);
    if (day.isAfter(monthEnd)) continue;
    bills += d.amount;
    count++;
  }

  return FreeToSpend(
    cash: cash,
    cardDues: cardDues,
    bills: bills,
    billCount: count,
    free: cash - cardDues - bills,
    monthEnd: monthEnd,
  );
}

/// The one line under the figure, e.g.
/// "₹52,000 in accounts − ₹8,000 card dues − ₹12,400 in 3 bills before 31 Dec".
/// A part that is 0 is left out; with no card dues and no bills it reads
/// "Nothing due before 31 Dec".
String freeToSpendCaption(FreeToSpend f) {
  final before = DateFormat('d MMM').format(f.monthEnd);
  if (f.cardDues <= 0 && f.bills <= 0) return 'Nothing due before $before';
  final parts = <String>[
    if (f.cash != 0) '${MoneyFormat.compact(f.cash)} in accounts',
    if (f.cardDues > 0) '${MoneyFormat.compact(f.cardDues)} card dues',
    if (f.bills > 0)
      '${MoneyFormat.compact(f.bills)} in ${f.billCount} '
          '${f.billCount == 1 ? 'bill' : 'bills'} before $before',
  ];
  return parts.join(' − ');
}
