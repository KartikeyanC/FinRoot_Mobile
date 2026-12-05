import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/constants.dart';
import '../../cards/application/card_settings.dart';
import '../../cards/domain/card_cycle.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/transactions_repository.dart';
import '../domain/ledger_range.dart';
import '../domain/transaction.dart';

/// A credit card's billing cycle on the ledger (R4, #33). Offered only while
/// the ledger is filtered to one card that has a statement day; null is
/// "Any time".
enum LedgerCycle {
  thisCycle('This cycle'),
  lastCycle('Last cycle');

  const LedgerCycle(this.label);
  final String label;
}

/// What the Transactions ledger is currently showing.
class LedgerFilter {
  const LedgerFilter({
    this.type,
    this.search = '',
    this.accountId,
    this.range,
    this.categories = const {},
    this.bookmarked = false,
    this.cycle,
  });

  /// null = all types.
  final TxnType? type;
  final String search;

  /// Set when the ledger was opened from an account (M8 accounts → ledger).
  final String? accountId;

  /// null = any date.
  final LedgerRange? range;

  /// Empty = every category; otherwise rows in any of these.
  final Set<String> categories;

  /// Only bookmarked rows (R4, #23).
  final bool bookmarked;

  /// A card's cycle in place of a date range; see [LedgerCycle].
  final LedgerCycle? cycle;

  bool get isActive =>
      type != null ||
      search.trim().isNotEmpty ||
      accountId != null ||
      range != null ||
      categories.isNotEmpty ||
      bookmarked ||
      cycle != null;

  /// The date / category part is set (what the chip row shows and Clear resets).
  bool get hasRangeOrCategory => range != null || categories.isNotEmpty;

  /// The chip row has something: a date, categories or Bookmarked.
  bool get hasChips => hasRangeOrCategory || bookmarked;

  LedgerFilter copyWith({
    Object? type = _keep,
    String? search,
    Object? accountId = _keep,
    Object? range = _keep,
    Set<String>? categories,
    bool? bookmarked,
    Object? cycle = _keep,
  }) {
    return LedgerFilter(
      type: type == _keep ? this.type : type as TxnType?,
      search: search ?? this.search,
      accountId: accountId == _keep ? this.accountId : accountId as String?,
      range: range == _keep ? this.range : range as LedgerRange?,
      categories: categories ?? this.categories,
      bookmarked: bookmarked ?? this.bookmarked,
      cycle: cycle == _keep ? this.cycle : cycle as LedgerCycle?,
    );
  }

  static const _keep = Object();
}

class LedgerFilterNotifier extends Notifier<LedgerFilter> {
  @override
  LedgerFilter build() => const LedgerFilter();

  void setType(TxnType? type) => state = state.copyWith(type: type);
  void setSearch(String search) => state = state.copyWith(search: search);
  /// A cycle belongs to one card: another account drops it.
  void setAccount(String? accountId) => state = state.copyWith(
    accountId: accountId,
    cycle: accountId == state.accountId ? state.cycle : null,
  );

  /// A date range and a card cycle are two ways to pick dates: one at a time.
  void setRange(LedgerRange? range) => state = state.copyWith(
    range: range,
    cycle: range == null ? state.cycle : null,
  );
  void setCycle(LedgerCycle? cycle) => state = state.copyWith(
    cycle: cycle,
    range: cycle == null ? state.range : null,
  );
  void setBookmarked(bool on) => state = state.copyWith(bookmarked: on);
  void setCategories(Set<String> categories) =>
      state = state.copyWith(categories: Set.unmodifiable(categories));
  void removeCategory(String category) => state = state.copyWith(
    categories: Set.unmodifiable({...state.categories}..remove(category)),
  );
  void clear() => state = const LedgerFilter();
}

final ledgerFilterProvider =
    NotifierProvider<LedgerFilterNotifier, LedgerFilter>(
      LedgerFilterNotifier.new,
      name: 'ledgerFilter',
    );

/// The card cycle the ledger is narrowed to: set when it is filtered to one
/// card with a statement day and This cycle / Last cycle is picked.
final ledgerCardCycleProvider = Provider<({String cycle, int statementDay})?>((
  ref,
) {
  final f = ref.watch(ledgerFilterProvider);
  final id = f.accountId;
  final pick = f.cycle;
  if (id == null || pick == null) return null;
  final sday = ref.watch(cardDetailsProvider)[id]?.statementDay;
  if (sday == null) return null;
  final now = cycleOf(localDay(DateTime.now()), sday);
  return (
    cycle: pick == LedgerCycle.thisCycle ? now : shiftCycle(now, -1),
    statementDay: sday,
  );
}, name: 'ledgerCardCycle');

DateTime _dayStart(String day) => DateTime(
  int.parse(day.substring(0, 4)),
  int.parse(day.substring(5, 7)),
  int.parse(day.substring(8, 10)),
);

/// The filtered ledger, live from the cache.
final ledgerProvider = StreamProvider<List<TransactionEntity>>((ref) {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return Stream.value(const <TransactionEntity>[]);
  final f = ref.watch(ledgerFilterProvider);
  final ids = f.bookmarked ? ref.watch(bookmarksProvider) : null;
  final card = ref.watch(ledgerCardCycleProvider);
  var from = f.range?.from;
  var toExclusive = f.range?.toExclusive;
  if (card != null) {
    // A spend can be counted one cycle either side of its date (#25), so
    // read the cycles around it and keep what counts in this one.
    from = _dayStart(
      cycleRange(shiftCycle(card.cycle, -1), card.statementDay).start,
    );
    final end = _dayStart(
      cycleRange(shiftCycle(card.cycle, 1), card.statementDay).end,
    );
    toExclusive = DateTime(end.year, end.month, end.day + 1);
  }
  final rows = ref
      .watch(transactionsRepositoryProvider)
      .watchLedger(
        tenantId,
        type: f.type,
        search: f.search,
        accountId: f.accountId,
        from: from,
        toExclusive: toExclusive,
        categories: f.categories,
        ids: ids,
      );
  if (card == null) return rows;
  final moves = ref.watch(cycleMovesProvider);
  return rows.map(
    (list) => [
      for (final t in list)
        if (txnCycle(t.id, localDay(t.occurredAt), card.statementDay, moves) ==
            card.cycle)
          t,
    ],
  );
}, name: 'ledger');

/// Every category the cache holds, for the ledger's category filter.
final ledgerCategoriesProvider = StreamProvider<List<String>>((ref) {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return Stream.value(const <String>[]);
  return ref.watch(transactionsRepositoryProvider).watchCategories(tenantId);
}, name: 'ledgerCategories');

final transactionByIdProvider =
    StreamProvider.family<TransactionEntity?, String>((ref, id) {
      return ref.watch(transactionsRepositoryProvider).watchById(id);
    }, name: 'transactionById');
