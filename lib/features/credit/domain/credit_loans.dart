// R10 (0.1.53), Fold parity #37: loans from a credit report become Debts.
// Pure. The web has the same rules (src/lib/credit/creditLoans.ts) and both
// run the "loans" cases of the shared credit vectors.
//
// A loan becomes an installment plan the way Debts already keeps one:
// - EMI, tenure and opening date known: the whole plan from the month after
//   opening, the EMIs due before today marked paid (back-filled);
// - EMI known, tenure not: what is left, balance ÷ EMI months from the next
//   due date (an estimate: the balance has no interest in it);
// - no EMI: nothing until the person types one.
// Cards and overdrafts are never debts here; their bill is on the Cards page.

import '../../documents/domain/doc_text.dart' show jsRound;
import 'credit_report.dart';

const kDebtCategory = 'Debt & Shared Tabs';
const _maxMonths = 360;

/// A loan as Debts would keep it.
class LoanPlan {
  const LoanPlan({
    required this.lender,
    required this.category,
    required this.totalAmount,
    required this.duration,
    required this.monthly,
    required this.firstDueDate,
    required this.paidBefore,
    required this.notes,
    required this.basis,
  });

  final String lender;
  final String category;
  final double totalAmount;
  final num duration;
  final double monthly;

  /// "yyyy-mm-dd".
  final String firstDueDate;

  /// How many of the first installments were paid before today.
  final int paidBefore;
  final String notes;

  /// "full": the whole plan from the report; "remaining": what is left,
  /// worked out from the balance.
  final String basis;

  Map<String, Object?> toJson() => {
    'lender': lender,
    'category': category,
    'totalAmount': totalAmount,
    'duration': duration,
    'monthly': monthly,
    'firstDueDate': firstDueDate,
    'paidBefore': paidBefore,
    'notes': notes,
    'basis': basis,
  };
}

String _pad(int n) => n.toString().padLeft(2, '0');

String _iso(int y, int m, int d) {
  final last = DateTime.utc(y, m + 1, 0).day;
  return '$y-${_pad(m)}-${_pad(d < last ? d : last)}';
}

/// [day] of the month [n] months after the month of [from].
String _monthsAfter(String from, int n, int day) {
  final y = int.parse(from.substring(0, 4));
  final m = int.parse(from.substring(5, 7)) - 1 + n;
  return _iso(y + (m / 12).floor(), ((m % 12) + 12) % 12 + 1, day);
}

/// Whether the report's account can be a debt at all.
bool isLoan(CreditAccount a) =>
    a.open &&
    a.kind != 'credit-card' &&
    a.kind != 'overdraft' &&
    (a.balance ?? 0) > 0;

/// The note that marks a debt as this account, so it is not added twice.
String loanNote(CreditAccount a) {
  final what = a.typeLabel ?? 'Loan';
  return a.last4 != null
      ? '$what · from your credit report · account ••${a.last4}'
      : '$what · from your credit report';
}

final _companyWords = RegExp(
  r'\b(ltd|limited|pvt|private|bank|finance|financial|services|co)\b\.?',
);
final _notAlnum = RegExp('[^a-z0-9]');

String _norm(String s) =>
    s.toLowerCase().replaceAll(_companyWords, '').replaceAll(_notAlnum, '');

final _noteLast4 = RegExp(r'••(\d{4})');

/// Whether one of the existing debts is already this account.
bool alreadyTracked(
  CreditAccount a,
  Iterable<({String lender, String? notes})> debts,
) {
  final key = _norm(a.lender);
  return debts.any((d) {
    if (a.last4 != null && (d.notes ?? '').contains('••${a.last4}')) {
      return true;
    }
    if (key.isEmpty || _norm(d.lender) != key) return false;
    // Same lender: the same account unless both name different numbers.
    final m = _noteLast4.firstMatch(d.notes ?? '');
    return m == null || a.last4 == null || m.group(1) == a.last4;
  });
}

/// The plan for one loan, or null when there is no EMI to build it from.
/// [emi] overrides the report's (the person typed it). [today] is
/// "yyyy-mm-dd".
LoanPlan? loanPlan(CreditAccount a, String today, [double? emi]) {
  final monthly = jsRound((emi ?? a.emi ?? 0) * 100) / 100;
  if (!(monthly > 0) || !isLoan(a)) return null;
  final day = a.opened != null ? int.parse(a.opened!.substring(8, 10)) : 5;
  final notes = loanNote(a);

  final tenure = a.tenureMonths ?? 0;
  final opened = a.opened;
  if (opened != null && tenure > 0 && tenure <= _maxMonths) {
    final first = _monthsAfter(opened, 1, day);
    var paidBefore = 0;
    while (paidBefore < tenure &&
        _monthsAfter(opened, paidBefore + 1, day).compareTo(today) < 0) {
      paidBefore++;
    }
    if (paidBefore < tenure) {
      return LoanPlan(
        lender: a.lender,
        category: kDebtCategory,
        monthly: monthly,
        notes: notes,
        totalAmount: jsRound(monthly * tenure * 100) / 100,
        duration: tenure,
        firstDueDate: first,
        paidBefore: paidBefore,
        basis: 'full',
      );
    }
  }

  final byBalance = ((a.balance ?? 0) / monthly).ceil();
  final left = byBalance < 1
      ? 1
      : (byBalance > _maxMonths ? _maxMonths : byBalance);
  var first = _iso(
    int.parse(today.substring(0, 4)),
    int.parse(today.substring(5, 7)),
    day,
  );
  if (first.compareTo(today) < 0) first = _monthsAfter(today, 1, day);
  return LoanPlan(
    lender: a.lender,
    category: kDebtCategory,
    monthly: monthly,
    notes: notes,
    totalAmount: jsRound(monthly * left * 100) / 100,
    duration: left,
    firstDueDate: first,
    paidBefore: 0,
    basis: 'remaining',
  );
}
