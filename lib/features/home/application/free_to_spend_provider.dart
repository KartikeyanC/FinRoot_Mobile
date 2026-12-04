import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/currency.dart';
import '../../../domain/constants.dart';
import '../../accounts/application/accounts_providers.dart';
import '../../calendar/calendar_events.dart';
import '../../debts/debts.dart';
import '../../insurance/insurance.dart';
import '../../insurance/premium_due.dart';
import '../../investments/application/investments_providers.dart';
import '../../investments/domain/maturity_due.dart';
import '../../menus/application/menu_providers.dart';
import '../../recurring/application/recurring_providers.dart';
import '../../reminders/application/reminders_providers.dart';
import '../../subscriptions/subscriptions.dart';
import '../domain/free_to_spend.dart';

/// Everything still to pay up to the end of [today]'s month, in rupees: the
/// same things the calendar and upcoming lists show coming due — reminders,
/// recurring payments, subscription renewals, insurance premiums and EMIs —
/// by the calendar's rules (`calendar_events.dart`). Overdue reminders,
/// recurring payments and EMIs are included; subscriptions and premiums count
/// from today (a past renewal was charged). Income and deposit maturities are
/// money coming in, so they are never here.
List<FreeDue> collectDues(Ref ref, DateTime today) {
  final day = DateTime(today.year, today.month, today.day);
  final end = DateTime(day.year, day.month + 1); // first day of next month
  final ever = DateTime(1970);
  bool open(FeatureMenu m) =>
      ref.watch(menuStatusProvider(m)) != MenuStatus.locked;

  FreeDue due(CalendarEvent e) =>
      (amount: toInr(e.amount ?? 0, e.currency), date: e.day, paid: e.paid);

  return [
    if (open(FeatureMenu.reminders))
      for (final e in remindersIn(
        ref.watch(remindersProvider).value ?? const [],
        ever,
        end,
      ))
        due(e),
    if (open(FeatureMenu.expenses)) ...[
      for (final e in recurringIn(
        ref.watch(recurringItemsProvider).value ?? const [],
        ever,
        end,
      ))
        if (!e.income) due(e),
      for (final e in subscriptionsIn(
        ref.watch(trackedSubscriptionsProvider).value ?? const [],
        day,
        end,
      ))
        due(e),
      for (final p
          in ref.watch(insuranceProvider).value ?? const <InsurancePolicy>[])
        if (nextPremiumDue(p.due, p.frequency, day) case final d?
            when d.isBefore(end))
          (amount: p.premium, date: d, paid: false),
      for (final e in emisIn(
        ref.watch(debtsProvider).value ?? const [],
        ever,
        end,
      ))
        due(e),
    ],
  ];
}

/// Home's "Free to spend", or null when there is no account that holds
/// money (Home hides the line then). Nothing else is read until there is one.
final freeToSpendProvider = Provider<FreeToSpend?>((ref) {
  final accounts = ref.watch(workspaceAccountsProvider).value ?? const [];
  if (!accounts.any((a) => a.type != 'credit')) return null;
  final balances = ref.watch(accountBalancesProvider);
  final today = DateTime.now();
  return freeToSpend(
    accounts: [
      for (final a in accounts)
        (
          id: a.id,
          type: a.type,
          balance: toInr(
            (balances[a.id] ?? a.openingBalance)?.amount.toDouble() ?? 0,
            (balances[a.id] ?? a.openingBalance)?.currency ?? 'INR',
          ),
          archived: false,
        ),
    ],
    dues: collectDues(ref, today),
    today: today,
  );
}, name: 'freeToSpend');

/// Deposits and bonds maturing in the next 30 days, for Home's upcoming list.
/// Money coming in: never part of [collectDues].
final homeMaturitiesProvider = Provider<List<MaturityItem>>((ref) {
  if (ref.watch(menuStatusProvider(FeatureMenu.investments)) ==
      MenuStatus.locked) {
    return const [];
  }
  return maturityDue(
    ref.watch(investmentsProvider).value ?? const [],
    DateTime.now(),
  );
}, name: 'homeMaturities');
