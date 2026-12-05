import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/device/device_prefs.dart';
import '../../cards/domain/card_cycle.dart';
import '../../refunds/application/refunds_providers.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/cash_flow.dart';

/// The Cash flow card's period and accounts (R4, #31), remembered on this
/// device under [cashFlowViewPrefKey] as `{period, accounts}` JSON, like the
/// web keeps its own per browser. Changes write through at once.
class CashFlowViewController extends Notifier<CashFlowView> {
  @override
  CashFlowView build() =>
      CashFlowView.parse(_prefs()?.getString(cashFlowViewPrefKey));

  /// Device prefs, or null where none were provided (widget tests): the
  /// choice then lasts for this run only.
  SharedPreferences? _prefs() {
    try {
      return ref.read(sharedPreferencesProvider);
    } on Object {
      return null;
    }
  }

  Future<void> set(CashFlowView next) async {
    state = next;
    await _prefs()?.setString(cashFlowViewPrefKey, next.encode());
  }

  Future<void> setPeriod(CashFlowPeriod period) =>
      set(state.copyWith(period: period));

  /// Picks or unpicks [accountId]; none picked means every account.
  Future<void> toggleAccount(String accountId) {
    final next = state.accounts.contains(accountId)
        ? [
            for (final id in state.accounts)
              if (id != accountId) id,
          ]
        : [...state.accounts, accountId];
    return set(state.copyWith(accounts: next));
  }

  Future<void> allAccounts() => set(state.copyWith(accounts: const []));
}

final cashFlowViewProvider =
    NotifierProvider<CashFlowViewController, CashFlowView>(
      CashFlowViewController.new,
      name: 'cashFlowView',
    );

DateTime _dayStart(String day) => DateTime(
  int.parse(day.substring(0, 4)),
  int.parse(day.substring(5, 7)),
  int.parse(day.substring(8, 10)),
);

/// The cached transactions in [period]'s days, as the cash flow reads them.
final cashFlowTransactionsProvider = StreamProvider.autoDispose
    .family<List<CashFlowTxn>, CashFlowPeriod>((ref, period) {
      final tenantId = ref.watch(currentTenantIdProvider);
      if (tenantId == null) return Stream.value(const <CashFlowTxn>[]);
      final range = cashFlowRange(period, localDay(DateTime.now()));
      final end = _dayStart(range.to);
      // R5: repayments matched in the Refund Center count against their
      // expense (empty until the refund tables answer).
      final refunded = ref.watch(refundedByTxnProvider);
      return ref
          .watch(transactionsRepositoryProvider)
          .watchBetween(
            tenantId,
            from: _dayStart(range.from),
            toExclusive: DateTime(end.year, end.month, end.day + 1),
          )
          .map(
            (rows) => [
              for (final t in rows)
                cashFlowTxnOf(t, refunded: refunded[t.id] ?? 0),
            ],
          );
    }, name: 'cashFlowTransactions');

/// A cached transaction as [cashFlow] reads it, by its local day, net of what
/// the Refund Center matched to it ([cashFlowNet]).
CashFlowTxn cashFlowTxnOf(TransactionEntity t, {double refunded = 0}) => (
  type: t.type.wire,
  amount: cashFlowNet(t.type.wire, t.amount.amount.toDouble(), refunded),
  day: localDay(t.occurredAt),
  category: t.category,
  accountId: t.accountId,
  transferToAccountId: t.transferToAccountId,
);
