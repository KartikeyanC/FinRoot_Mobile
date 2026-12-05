import '../../../domain/constants.dart';
import '../../transactions/domain/transaction.dart';
import 'card_cycle.dart';

/// One tile of the Cards screen (#32): what a credit card has spent this
/// cycle and last, what it owes, how much of the limit that is, and the next
/// due date. Pure; the web's twin is `src/lib/cards/cardSummary.ts`, with the
/// same cases in both test suites.
///
/// Spending on a card is its expenses less its refunds (income on the card)
/// in the cycle; a bill payment is a transfer INTO the card and is never
/// spending. What it owes is the card's live balance turned round (a card
/// balance goes below zero as it is used), never less than zero.
class CardSummary {
  const CardSummary({
    required this.cycle,
    required this.range,
    required this.spent,
    required this.lastCycle,
    required this.lastSpent,
    required this.paid,
    required this.owed,
    required this.limit,
    required this.used,
    required this.available,
    required this.dueDate,
    required this.dueIn,
  });

  /// The cycle today is in, `yyyy-mm`, when a statement day is set.
  final String? cycle;
  final ({String start, String end})? range;
  final double spent;

  /// The cycle before: the last statement.
  final String? lastCycle;
  final double lastSpent;

  /// Paid into the card during this cycle.
  final double paid;
  final double owed;
  final double? limit;

  /// owed ÷ limit; may pass 1 when over the limit.
  final double? used;
  final double? available;

  /// The next bill due date on or after today, `yyyy-mm-dd`.
  final String? dueDate;

  /// Days from today to [dueDate]; 0 on the day.
  final int? dueIn;
}

double _amount(TransactionEntity t) {
  final v = t.amount.amount.toDouble();
  return v.isFinite ? v : 0;
}

double _spendOf(
  String cardId,
  List<TransactionEntity> txns,
  bool Function(TransactionEntity) inCycle,
) {
  var sum = 0.0;
  for (final t in txns) {
    if (t.accountId != cardId || !inCycle(t)) continue;
    if (t.type == TxnType.expense) {
      sum += _amount(t);
    } else if (t.type == TxnType.income) {
      sum -= _amount(t);
    }
  }
  return sum;
}

int _daysBetween(String from, String to) {
  DateTime p(String s) => DateTime.utc(
    int.parse(s.substring(0, 4)),
    int.parse(s.substring(5, 7)),
    int.parse(s.substring(8, 10)),
  );
  return p(to).difference(p(from)).inDays;
}

/// The next due date on or after [today] for a bill due on [day] each month.
String nextDueDate(int day, String today) {
  final cycle = today.substring(0, 7);
  final here = statementDate(cycle, day);
  return here.compareTo(today) >= 0
      ? here
      : statementDate(shiftCycle(cycle, 1), day);
}

CardSummary cardSummary({
  required String cardId,
  required double balance,
  required CardDetails? details,
  required int? dueDay,
  required List<TransactionEntity> txns,
  required Map<String, String> moves,
  required DateTime today,
}) {
  final day = localDay(today);
  final sday = details?.statementDay;
  final owed = balance.isFinite && balance < 0 ? -balance : 0.0;
  final limit = (details?.limit ?? 0) > 0 ? details!.limit : null;

  String? cycle;
  String? lastCycle;
  ({String start, String end})? range;
  var spent = 0.0;
  var lastSpent = 0.0;
  var paid = 0.0;
  if (sday != null) {
    cycle = cycleOf(day, sday);
    lastCycle = shiftCycle(cycle, -1);
    range = cycleRange(cycle, sday);
    String cycleFor(TransactionEntity t) =>
        txnCycle(t.id, localDay(t.occurredAt), sday, moves);
    spent = _spendOf(cardId, txns, (t) => cycleFor(t) == cycle);
    lastSpent = _spendOf(cardId, txns, (t) => cycleFor(t) == lastCycle);
    for (final t in txns) {
      if (t.type != TxnType.transfer || t.transferToAccountId != cardId) {
        continue;
      }
      final d = localDay(t.occurredAt);
      if (d.compareTo(range.start) >= 0 && d.compareTo(range.end) <= 0) {
        paid += _amount(t);
      }
    }
  }

  String? dueDate;
  if (dueDay != null) {
    if (sday != null && cycle != null && lastCycle != null) {
      final lastDue = dueDateOf(lastCycle, sday, dueDay);
      dueDate = lastDue.compareTo(day) >= 0
          ? lastDue
          : dueDateOf(cycle, sday, dueDay);
    } else {
      dueDate = nextDueDate(dueDay, day);
    }
  }

  return CardSummary(
    cycle: cycle,
    range: range,
    spent: spent,
    lastCycle: lastCycle,
    lastSpent: lastSpent,
    paid: paid,
    owed: owed,
    limit: limit,
    used: limit != null ? owed / limit : null,
    available: limit != null ? limit - owed : null,
    dueDate: dueDate,
    dueIn: dueDate != null ? _daysBetween(day, dueDate) : null,
  );
}
