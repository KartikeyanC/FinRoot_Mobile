import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/device/device_prefs.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/money/money_format.dart';
import '../../../core/providers/providers.dart';
import '../../accounts/application/account_settings.dart';
import '../../accounts/domain/low_balance.dart';
import '../../categories/data/category_settings.dart';
import '../../summary/application/summary_providers.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/notification_service.dart';
import 'notification_settings.dart';

/// "Warn me below" on this phone: a notification the moment an account drops
/// under its amount, once per crossing (R1 spec §2). Re-checked whenever the
/// balances are worked out again — after a sync or a save.
///
/// The accounts already alerted are remembered per workspace on this device;
/// one is forgotten once its balance is back at or above the amount, so the
/// next drop alerts again. Off when Settings → Notifications → Low balance is.
final lowBalanceWatchProvider = NotifierProvider<LowBalanceWatch, void>(
  LowBalanceWatch.new,
  name: 'lowBalanceWatch',
);

const _kAlerted = 'finroot.notify.low_balance_alerted.';

/// Ids clear of the schedule's and the price alerts'.
int lowBalanceNotificationId(String accountId) =>
    0x20000000 | (accountId.hashCode & 0x0FFFFFFF);

String lowBalanceTitle(LowBalance l) =>
    '${l.name} is below ${MoneyFormat.compact(l.threshold)}';

String lowBalanceBody(LowBalance l) =>
    'Balance ${MoneyFormat.compact(l.balance)}. Top it up before your next '
    'auto-debit.';

class LowBalanceWatch extends Notifier<void> {
  final _log = AppLog.of('notifications.low-balance');
  Timer? _debounce;

  @override
  void build() {
    ref.onDispose(() => _debounce?.cancel());
    ref.listen(lowBalanceListProvider, (_, _) => _schedule());
    ref.listen(
      notificationSettingsProvider.select((s) => s.lowBalance),
      (_, _) => _schedule(),
    );
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 800), () {
      unawaited(check());
    });
  }

  SharedPreferences? _prefs() {
    try {
      return ref.read(sharedPreferencesProvider);
    } on Object {
      return null;
    }
  }

  /// Notifies the accounts that newly dropped below their amount.
  Future<void> check() async {
    if (!ref.read(isSignedInProvider)) return;
    if (!ref.read(notificationSettingsProvider).lowBalance) return;
    final tenantId = ref.read(currentTenantIdProvider);
    // Until the server roll-up has loaded the balances are only the opening
    // balances: deciding on those would alert wrongly.
    if (tenantId == null || ref.read(workspaceSummaryProvider).value == null) {
      return;
    }
    // Nor before the amounts themselves are read: an empty list then would
    // forget who was alerted, and alert them all again.
    if (!ref
        .read(categorySettingProvider(lowBalanceAlertsSettingKey))
        .hasValue) {
      return;
    }
    final prefs = _prefs();
    if (prefs == null) return;

    final key = '$_kAlerted$tenantId';
    final low = ref.read(lowBalanceListProvider);
    final r = lowBalanceCrossings(
      low,
      (prefs.getStringList(key) ?? const []).toSet(),
    );
    if (r.notify.isNotEmpty) {
      final service = ref.read(notificationServiceProvider);
      for (final l in r.notify) {
        await service.showNow(
          id: lowBalanceNotificationId(l.id),
          title: lowBalanceTitle(l),
          body: lowBalanceBody(l),
        );
      }
      _log.info('${r.notify.length} low-balance notification(s) posted');
    }
    await prefs.setStringList(key, r.remember.toList()..sort());
  }
}
