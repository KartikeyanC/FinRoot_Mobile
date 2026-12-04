import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/device/device_prefs.dart';
import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../../domain/constants.dart';
import '../../accounts/application/accounts_providers.dart';
import '../../accounts/domain/account.dart';
import '../../categories/data/category_settings.dart';
import '../../quick_add/data/custom_subcategories.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../../upi_pay/data/shop_memory.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/merchant_engine.dart';
import '../domain/phone_categories.dart';

/// The workspace's merchant rules (`tenant_settings` key `merchant_rules`),
/// read and written through the same rows and cache as the other workspace
/// settings ([categorySettingProvider]). RLS: any member reads, an admin or
/// owner writes.
final merchantRulesProvider = Provider<List<MerchantRule>>(
  (ref) => parseMerchantRules(
    ref.watch(categorySettingProvider(merchantRulesSettingKey)).value,
  ),
  name: 'merchantRules',
);

class MerchantRulesWriter {
  MerchantRulesWriter(this._ref);
  final Ref _ref;

  /// "Always put X in Y": a `vpa` rule when there is a UPI ID, else a
  /// `payee` rule for the cleaned payee. [category] is the stored form.
  Future<void> learn({
    required String payee,
    required TxnType type,
    required String category,
    required String? subcategory,
    String? vpa,
  }) => update(
    (rules) => withLearnedRule(
      rules,
      payee: payee,
      vpa: vpa,
      type: type,
      category: category,
      subcategory: subcategory,
    ),
  );

  /// Adds [rule], or replaces the one with its id.
  Future<void> put(MerchantRule rule) => update((rules) {
    final i = rules.indexWhere((r) => r.id == rule.id);
    if (i < 0) return trimRules([...rules, rule]);
    return [...rules]..[i] = rule;
  });

  Future<void> delete(String id) =>
      update((rules) => [...rules.where((r) => r.id != id)]);

  /// Reads the row fresh before writing, so a rule saved meanwhile (here or
  /// on the web) is kept.
  Future<void> update(
    List<MerchantRule> Function(List<MerchantRule> rules) change,
  ) async {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    final role = _ref.read(currentRoleProvider);
    if (role != null && !role.canWrite) {
      throw const PermissionFailure(
        message: 'Only an admin or owner can change merchant rules.',
      );
    }
    if (!_ref.read(isOnlineProvider)) throw const NetworkFailure();
    final gateway = _ref.read(categorySettingsGatewayProvider);
    final current = parseMerchantRules(
      await gateway.load(tenantId, merchantRulesSettingKey),
    );
    await gateway.save(
      tenantId,
      _ref.read(currentUserIdProvider),
      merchantRulesSettingKey,
      merchantRulesToJson(change(current)),
    );
    _ref.invalidate(categorySettingProvider(merchantRulesSettingKey));
  }
}

final merchantRulesWriterProvider = Provider<MerchantRulesWriter>(
  MerchantRulesWriter.new,
  name: 'merchantRulesWriter',
);

/// The rows the engine learns from: the newest the phone has cached.
final merchantHistoryRowsProvider = StreamProvider<List<TransactionEntity>>((
  ref,
) {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return Stream.value(const <TransactionEntity>[]);
  return ref
      .watch(transactionsRepositoryProvider)
      .watchRecent(tenantId, limit: 1500);
}, name: 'merchantHistoryRows');

/// [merchantHistoryRowsProvider] in the engine's stored form.
final merchantHistoryProvider = Provider<List<HistoryTxn>>((ref) {
  final rows = ref.watch(merchantHistoryRowsProvider).value ?? const [];
  if (rows.isEmpty) return const [];
  return historyFrom(
    rows,
    customSubs: ref.watch(customSubcategoriesProvider).value ?? const {},
  );
}, name: 'merchantHistory');

SharedPreferences? _prefsOrNull(Ref ref) {
  try {
    return ref.read(sharedPreferencesProvider);
  } on Object {
    return null; // widget tests without device prefs
  }
}

/// The old Scan & pay shop memory for this workspace, until it became rules.
final legacyShopRulesProvider = Provider<List<MerchantRule>>((ref) {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return const [];
  final prefs = _prefsOrNull(ref);
  if (LegacyShopMemory.isMigrated(prefs, tenantId)) return const [];
  final entries = LegacyShopMemory.entriesFor(prefs, tenantId);
  if (entries.isEmpty) return const [];
  return withShopMemory(const [], entries, newId: () => 'shop-memory');
}, name: 'legacyShopRules');

/// Turns this phone's old shop memory for the workspace into `vpa` rules,
/// once (§0). Needs an admin or owner and a connection; otherwise it tries
/// again next time.
class ShopMemoryMigrator {
  ShopMemoryMigrator(this._ref);
  final Ref _ref;

  /// True when the entries are now rules (or there were none).
  Future<bool> run() async {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) return false;
    final prefs = _prefsOrNull(_ref);
    if (prefs == null) return false;
    if (LegacyShopMemory.isMigrated(prefs, tenantId)) return true;
    final entries = LegacyShopMemory.entriesFor(prefs, tenantId);
    if (entries.isEmpty) {
      await LegacyShopMemory.markMigrated(prefs, tenantId);
      return true;
    }
    final role = _ref.read(currentRoleProvider);
    if (role == null || !role.canWrite || !_ref.read(isOnlineProvider)) {
      return false;
    }
    try {
      await _ref
          .read(merchantRulesWriterProvider)
          .update((rules) => withShopMemory(rules, entries));
    } on Object {
      return false;
    }
    await LegacyShopMemory.markMigrated(prefs, tenantId);
    _ref.invalidate(legacyShopRulesProvider);
    return true;
  }
}

final shopMemoryMigratorProvider = Provider<ShopMemoryMigrator>(
  ShopMemoryMigrator.new,
  name: 'shopMemoryMigrator',
);

/* ------------------------------------------------ own transfers (#15) */

/// Pairs the person said are not a transfer (device-local, per workspace):
/// the row ids, never offered again.
class NotTransfers extends Notifier<Set<String>> {
  static String key(String tenantId) =>
      'finroot.merchants.not_transfers.$tenantId';

  @override
  Set<String> build() {
    final tenantId = ref.watch(currentTenantIdProvider);
    if (tenantId == null) return const {};
    return {...?_prefsOrNull(ref)?.getStringList(key(tenantId))};
  }

  Future<void> dismiss(TransferPair pair) async {
    final next = {...state, pair.outId, pair.inId};
    state = next;
    final tenantId = ref.read(currentTenantIdProvider);
    final prefs = _prefsOrNull(ref);
    if (tenantId == null || prefs == null) return;
    // The newest 400 ids are plenty: older pairs leave the 3-day window.
    final list = next.toList();
    await prefs.setStringList(
      key(tenantId),
      list.length > 400 ? list.sublist(list.length - 400) : list,
    );
  }
}

final notTransfersProvider = NotifierProvider<NotTransfers, Set<String>>(
  NotTransfers.new,
  name: 'notTransfers',
);

/// A probable move between the person's own accounts.
class OwnTransferOffer {
  const OwnTransferOffer({required this.out, required this.into});
  final TransactionEntity out;
  final TransactionEntity into;

  TransferPair get pair =>
      (outId: out.id, inId: into.id, amount: out.amount.amount.toDouble());
}

final ownTransferOffersProvider = Provider<List<OwnTransferOffer>>((ref) {
  final rows = ref.watch(merchantHistoryRowsProvider).value ?? const [];
  if (rows.isEmpty) return const [];
  final accounts = {
    for (final a
        in ref.watch(workspaceAccountsProvider).value ??
            const <AccountEntity>[])
      a.id,
  };
  if (accounts.length < 2) return const [];
  final byId = {for (final r in rows) r.id: r};
  final pairs = findOwnTransfers([
    for (final r in rows)
      TransferCandidate(
        id: r.id,
        type: r.type,
        amount: r.amount.amount.toDouble(),
        // Only the workspace's own accounts count.
        accountId: accounts.contains(r.accountId) ? r.accountId : null,
        date: isoDay(r.occurredAt.toLocal()),
        isTransfer: r.type == TxnType.transfer,
      ),
  ], skip: ref.watch(notTransfersProvider));
  return [
    for (final p in pairs)
      OwnTransferOffer(out: byId[p.outId]!, into: byId[p.inId]!),
  ];
}, name: 'ownTransferOffers');

/* --------------------------------------------- hidden charges (#16) */

typedef HiddenCharges = ({
  double total,
  int count,
  List<TransactionEntity> rows,
});

/// Expenses this calendar year filed under Bank Charges, or that read like
/// a bank charge.
final hiddenChargesProvider = StreamProvider<HiddenCharges>((ref) {
  final tenantId = ref.watch(currentTenantIdProvider);
  const none = (total: 0.0, count: 0, rows: <TransactionEntity>[]);
  if (tenantId == null) return Stream.value(none);
  final start = DateTime(DateTime.now().year);
  return ref
      .watch(transactionsRepositoryProvider)
      .watchSince(tenantId, start, type: TxnType.expense)
      .map((all) {
        final rows = [...all.where(isBankCharge)]
          ..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
        var total = 0.0;
        for (final r in rows) {
          total += r.amount.amount.toDouble();
        }
        return (total: total, count: rows.length, rows: rows);
      });
}, name: 'hiddenCharges');
