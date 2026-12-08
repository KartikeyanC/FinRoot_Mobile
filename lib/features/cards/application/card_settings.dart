import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../accounts/domain/account_closed.dart';
import '../../categories/data/category_settings.dart';
import '../../transactions/domain/bookmarks.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/card_bill.dart';
import '../domain/card_cycle.dart';

/// The five R4 workspace settings (Fold-parity plan, 0.1.47), read and
/// written through the same `tenant_settings` rows and cache as the other
/// workspace settings ([categorySettingProvider]). The web reads and writes
/// the same keys. RLS: any member reads, an admin or owner writes.

/// `{accountId: CardDetails}`: a card's limit and statement day.
final cardDetailsProvider = Provider<Map<String, CardDetails>>(
  (ref) => parseCardDetails(
    ref.watch(categorySettingProvider(cardDetailsSettingKey)).value,
  ),
  name: 'cardDetails',
);

/// `{accountId: CardDue}`: when a card's bill is due (the web's reminder).
final cardDuesProvider = Provider<Map<String, CardDue>>(
  (ref) => parseCardDues(
    ref.watch(categorySettingProvider(cardDueDaysSettingKey)).value,
  ),
  name: 'cardDues',
);

/// `{transactionId: "yyyy-mm"}`: card spends counted in another cycle.
final cycleMovesProvider = Provider<Map<String, String>>(
  (ref) => parseCycleMoves(
    ref.watch(categorySettingProvider(cardCycleMovesSettingKey)).value,
  ),
  name: 'cycleMoves',
);

/// `{accountId: "yyyy-mm-dd"}`: accounts marked closed.
final closedAccountsProvider = Provider<Map<String, String>>(
  (ref) => parseClosedAccounts(
    ref.watch(categorySettingProvider(closedAccountsSettingKey)).value,
  ),
  name: 'closedAccounts',
);

/// Bookmarked transaction ids, newest first.
final bookmarksProvider = Provider<List<String>>(
  (ref) => parseBookmarks(
    ref.watch(categorySettingProvider(bookmarksSettingKey)).value,
  ),
  name: 'bookmarks',
);

/// The same, as a set for lookups.
final bookmarkedIdsProvider = Provider<Set<String>>(
  (ref) => ref.watch(bookmarksProvider).toSet(),
  name: 'bookmarkedIds',
);

/// R10: `{accountId: upiId}`, the UPI ID each card's bank gave for paying
/// its bill ("Pay by UPI"). Stored as `{accountId: {upiId}}`.
final cardBillPayProvider = Provider<Map<String, String>>(
  (ref) => parseCardBillPay(
    ref.watch(categorySettingProvider(cardBillPaySettingKey)).value,
  ),
  name: 'cardBillPay',
);

class CardSettingsWriter {
  CardSettingsWriter(this._ref);
  final Ref _ref;

  /// Saves [accountId]'s limit and statement day; empty details remove it.
  Future<void> setCardDetails(String accountId, CardDetails? details) =>
      _update(cardDetailsSettingKey, (raw) {
        final next = withCardDetails(parseCardDetails(raw), accountId, details);
        return {for (final e in next.entries) e.key: e.value.toJson()};
      });

  /// Saves (or, with null, removes) [accountId]'s due day. Entries the phone
  /// can't read are kept as they were.
  Future<void> setCardDue(String accountId, CardDue? due) =>
      _update(cardDueDaysSettingKey, (raw) {
        final next = <String, Object?>{
          if (raw is Map)
            for (final e in raw.entries)
              if (e.key is String) e.key as String: e.value,
        };
        if (due == null) {
          next.remove(accountId);
        } else {
          next[accountId] = due.toJson();
        }
        return next;
      });

  /// Counts [txnId] (a spend on [day]) in [cycle]; its own cycle removes the
  /// move.
  Future<void> moveToCycle(
    String txnId,
    String day,
    int statementDay,
    String? cycle,
  ) => _update(
    cardCycleMovesSettingKey,
    (raw) => withMove(parseCycleMoves(raw), txnId, day, statementDay, cycle),
  );

  /// Marks [accountId] closed on [day], or reopens it when [day] is null.
  Future<void> setClosed(String accountId, String? day) => _update(
    closedAccountsSettingKey,
    (raw) => withClosed(parseClosedAccounts(raw), accountId, day),
  );

  /// Bookmarks every id in [ids] ([on]) or removes them.
  Future<void> setBookmarked(Iterable<String> ids, bool on) => _update(
    bookmarksSettingKey,
    (raw) => withBookmarks(parseBookmarks(raw), ids, on),
  );

  /// Saves [accountId]'s bill-pay UPI ID, or removes it with null. IDs the
  /// phone can't read are dropped, as the web does.
  Future<void> setCardUpi(String accountId, String? upiId) => _update(
    cardBillPaySettingKey,
    (raw) =>
        cardBillPayToJson(withCardUpi(parseCardBillPay(raw), accountId, upiId)),
  );

  /// Reads the row fresh before writing, so an entry saved meanwhile (here
  /// or on the web) is kept.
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

final cardSettingsWriterProvider = Provider<CardSettingsWriter>(
  CardSettingsWriter.new,
  name: 'cardSettingsWriter',
);
