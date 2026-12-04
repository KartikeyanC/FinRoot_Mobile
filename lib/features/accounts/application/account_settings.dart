import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../categories/data/category_settings.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/bank_details.dart';
import '../domain/low_balance.dart';
import 'accounts_providers.dart';

/// Two per-account workspace settings in `tenant_settings`, read and written
/// through the same rows and cache as the other workspace settings
/// ([categorySettingProvider]): "Warn me below" amounts
/// ([lowBalanceAlertsSettingKey]) and bank details
/// ([accountDetailsSettingKey]). RLS: any member reads, an admin or owner
/// writes.

/// `{accountId: rupees}` — accounts with a "Warn me below" amount.
final lowBalanceAlertsProvider = Provider<Map<String, double>>(
  (ref) => parseLowBalanceAlerts(
    ref.watch(categorySettingProvider(lowBalanceAlertsSettingKey)).value,
  ),
  name: 'lowBalanceAlerts',
);

/// `{accountId: BankDetails}`.
final accountDetailsProvider = Provider<Map<String, BankDetails>>(
  (ref) => parseAccountDetails(
    ref.watch(categorySettingProvider(accountDetailsSettingKey)).value,
  ),
  name: 'accountDetails',
);

class AccountSettingsWriter {
  AccountSettingsWriter(this._ref);
  final Ref _ref;

  /// Sets (or, with null / 0, removes) [accountId]'s "Warn me below" amount.
  Future<void> setLowBalance(String accountId, double? threshold) =>
      _update(lowBalanceAlertsSettingKey, (raw) {
        final next = withLowBalanceAlert(
          parseLowBalanceAlerts(raw),
          accountId,
          threshold,
        );
        return {for (final e in next.entries) e.key: e.value};
      });

  /// Saves [accountId]'s bank details; empty details remove the entry.
  Future<void> setBankDetails(String accountId, BankDetails details) => _update(
    accountDetailsSettingKey,
    (raw) => withAccountDetails(parseAccountDetails(raw), accountId, details),
  );

  /// Reads the row fresh before writing, so another account's entry saved
  /// meanwhile (here or on the web) is kept.
  Future<void> _update(String key, Object Function(Object? raw) change) async {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    if (!_ref.read(isOnlineProvider)) throw const NetworkFailure();
    final gateway = _ref.read(categorySettingsGatewayProvider);
    final current = await gateway.load(tenantId, key);
    await gateway.save(
      tenantId,
      _ref.read(currentUserIdProvider),
      key,
      change(current),
    );
    _ref.invalidate(categorySettingProvider(key));
  }
}

final accountSettingsWriterProvider = Provider<AccountSettingsWriter>(
  AccountSettingsWriter.new,
  name: 'accountSettingsWriter',
);

/// Accounts under their "Warn me below" amount, in list order.
final lowBalanceListProvider = Provider<List<LowBalance>>((ref) {
  final alerts = ref.watch(lowBalanceAlertsProvider);
  if (alerts.isEmpty) return const [];
  final accounts = ref.watch(workspaceAccountsProvider).value ?? const [];
  final balances = ref.watch(accountBalancesProvider);
  return lowBalanceAccounts([
    for (final a in accounts)
      if (a.type != 'credit')
        (
          id: a.id,
          name: a.name,
          balance: (balances[a.id] ?? a.openingBalance)?.amount.toDouble() ?? 0,
        ),
  ], alerts);
}, name: 'lowBalanceList');
