import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design/design.dart';
import '../../accounts/application/accounts_providers.dart';
import '../../accounts/domain/account.dart';
import '../../cards/application/card_settings.dart';
import '../../cards/domain/card_cycle.dart';
import '../../goals/application/goals_providers.dart';
import '../../goals/domain/goal.dart';
import '../../privacy/income_privacy.dart';
import '../../trackers/data/trackers_repository.dart';
import '../../trackers/domain/tracker.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../../transactions/presentation/transaction_detail_sheet.dart';
import '../../transactions/presentation/widgets/transaction_tile.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/plain_query.dart';

/// True when [text] contains [query], ignoring case.
bool matchesQuery(String? text, String query) =>
    text != null && text.toLowerCase().contains(query.trim().toLowerCase());

/// Every cached transaction, newest first: the search reads them all before
/// it filters, so the count and totals cover everything that matches (R4,
/// #21). Works offline.
final searchableTransactionsProvider =
    StreamProvider.autoDispose<List<TransactionEntity>>((ref) {
      final tenantId = ref.watch(currentTenantIdProvider);
      if (tenantId == null) return Stream.value(const []);
      return ref
          .watch(transactionsRepositoryProvider)
          .watchLedger(tenantId, limit: 100000);
    }, name: 'searchableTransactions');

/// Every tracker, whatever its status (the Trackers tab filters by status).
final searchTrackersProvider = StreamProvider.autoDispose<List<TrackerEntity>>((
  ref,
) {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return Stream.value(const []);
  return ref
      .watch(trackersRepositoryProvider)
      .watchAll(tenantId, statuses: const {'active', 'completed', 'archived'});
}, name: 'searchTrackers');

/// How many matching transactions show at first, and per "Show more".
const _page = 20;

/// Bookmarks listed while the box is empty.
const _bookmarksWhenEmpty = 6;

/// One search box over the whole workspace: transactions (in plain words,
/// "swiggy over 500 last month", R4), accounts, trackers and goals.
/// Everything comes from the phone's cache. An empty box lists bookmarks.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key, this.now = DateTime.now});

  /// "Today" for words like "last month"; tests fix it.
  final DateTime Function() now;

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _box = TextEditingController();
  Timer? _debounce;
  var _query = '';
  var _limit = _page;

  @override
  void dispose() {
    _debounce?.cancel();
    _box.dispose();
    super.dispose();
  }

  void _changed(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        setState(() {
          _query = v.trim();
          _limit = _page;
        });
      }
    });
  }

  /// Puts [q] in the box and searches it at once.
  void _search(String q) {
    _debounce?.cancel();
    _box.text = q;
    setState(() {
      _query = q;
      _limit = _page;
    });
  }

  @override
  Widget build(BuildContext context) {
    final q = _query;
    final parsed = parsePlainQuery(q, localDay(widget.now()));
    final accounts =
        ref.watch(workspaceAccountsProvider).value ?? const <AccountEntity>[];
    final trackerList =
        ref.watch(searchTrackersProvider).value ?? const <TrackerEntity>[];
    final marked = ref.watch(bookmarkedIdsProvider);
    final masked = ref.watch(incomePrivacyProvider).masked;

    final accountHits = [
      for (final a in accounts)
        if (q.isNotEmpty &&
            (matchesQuery(a.name, q) || matchesQuery(a.typeLabel, q)))
          a,
    ];
    final trackers = [
      for (final t in trackerList)
        if (q.isNotEmpty &&
            (matchesQuery(t.name, q) || matchesQuery(t.description, q)))
          t,
    ];
    final goals = [
      for (final g in ref.watch(goalsProvider).value ?? const <GoalEntity>[])
        if (q.isNotEmpty &&
            (matchesQuery(g.title, q) || matchesQuery(g.category, q)))
          g,
    ];

    // The words each row is read by: its note, category, payment mode,
    // tracker and accounts, as on the web.
    final names = {for (final a in accounts) a.id: a.name};
    final trackerNames = {for (final t in trackerList) t.id: t.name};
    SearchRow rowOf(TransactionEntity t) => (
      type: t.type.wire,
      amount: t.amount.amount.toDouble(),
      day: localDay(t.occurredAt),
      text: [
        t.description,
        t.category,
        t.paymentMode,
        if (t.trackerId != null) trackerNames[t.trackerId],
        if (t.accountId != null) names[t.accountId],
        if (t.transferToAccountId != null) names[t.transferToAccountId],
      ].whereType<String>().join(' '),
      bookmarked: marked.contains(t.id),
    );
    final all =
        ref.watch(searchableTransactionsProvider).value ??
        const <TransactionEntity>[];
    final empty = parsed.isEmpty;
    final txns = empty
        ? [
            for (final t in all)
              if (marked.contains(t.id)) t,
          ]
        : [
            for (final t in all)
              if (matchesPlainQuery(rowOf(t), parsed)) t,
          ];
    final totals = queryTotals([
      for (final t in txns)
        (type: t.type.wire, amount: t.amount.amount.toDouble()),
    ]);
    final cap = empty ? _bookmarksWhenEmpty : _limit;
    final shown = txns.take(cap).toList();
    final left = txns.length - shown.length;

    final none =
        accountHits.isEmpty &&
        trackers.isEmpty &&
        goals.isEmpty &&
        txns.isEmpty;
    final palette = context.palette;

    final field = Container(
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: AppRadius.chip,
        border: Border.all(color: palette.line),
      ),
      padding: const EdgeInsets.only(left: AppSpacing.lg, right: AppSpacing.xs),
      child: Row(
        children: [
          Icon(Icons.search_outlined, color: palette.muted),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: TextField(
              controller: _box,
              autofocus: true,
              onChanged: (v) {
                setState(() {});
                _changed(v);
              },
              textInputAction: TextInputAction.search,
              style: AppTypography.body.copyWith(
                color: palette.ink,
                fontSize: 15,
              ),
              decoration: InputDecoration(
                hintText: 'Try "swiggy over 500 last month"',
                hintStyle: AppTypography.body.copyWith(
                  color: palette.faint,
                  fontSize: 15,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
            ),
          ),
          if (_box.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear',
              icon: Icon(Icons.close_rounded, color: palette.muted),
              onPressed: () {
                _box.clear();
                _changed('');
                setState(() {});
              },
            ),
        ],
      ),
    );

    Widget txnCard(List<TransactionEntity> list) => AppCard(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
      child: Column(
        children: [
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) Divider(height: 1, color: palette.line),
            TransactionTile(
              list[i],
              onTap: () => openTransactionDetail(context, list[i].id),
            ),
          ],
        ],
      ),
    );

    const listPadding = EdgeInsets.fromLTRB(
      AppSpacing.screenGutter,
      0,
      AppSpacing.screenGutter,
      AppSpacing.huge,
    );

    final Widget body;
    if (q.isEmpty) {
      body = txns.isEmpty
          ? const _Hint(
              icon: Icons.search_outlined,
              title: 'Search your workspace',
              message:
                  'Type to search transactions, accounts, trackers and goals. '
                  'Plain words work: "fuel in nov", "rent above 10k", '
                  '"bookmarked".',
            )
          : ListView(
              padding: listPadding,
              children: [
                _Heading('Bookmarked', txns.length),
                txnCard(shown),
                if (left > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      key: const ValueKey('search-all-bookmarks'),
                      onPressed: () => _search('bookmarked'),
                      child: Text('See all ${txns.length} bookmarks'),
                    ),
                  ),
              ],
            );
    } else if (none) {
      final hint = _Hint(
        icon: Icons.search_off_outlined,
        title: 'No matches',
        message: 'Nothing matches "$q". Try other words.',
      );
      body = parsed.labels.isEmpty
          ? hint
          : ListView(
              padding: listPadding,
              children: [_Understood(parsed: parsed), hint],
            );
    } else {
      body = ListView(
        padding: listPadding,
        children: [
          _Understood(parsed: parsed),
          if (accountHits.isNotEmpty) ...[
            _Heading('Accounts', accountHits.length),
            for (final a in accountHits)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: ListRow(
                  icon: Icons.account_balance_wallet_outlined,
                  title: a.name,
                  subtitle: a.typeLabel,
                  chevron: true,
                  onTap: () => context.push('/accounts'),
                ),
              ),
          ],
          if (trackers.isNotEmpty) ...[
            _Heading('Trackers', trackers.length),
            for (final t in trackers)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: ListRow(
                  icon: Icons.track_changes_outlined,
                  title: t.name,
                  subtitle: t.status == 'active'
                      ? t.type
                      : '${t.type} · ${t.status}',
                  chevron: true,
                  onTap: () => context.push('/tracker/${t.id}'),
                ),
              ),
          ],
          if (goals.isNotEmpty) ...[
            _Heading('Goals', goals.length),
            for (final g in goals)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: ListRow(
                  icon: Icons.flag_outlined,
                  title: g.title,
                  subtitle: g.category,
                  chevron: true,
                  onTap: () => context.push('/goals'),
                ),
              ),
          ],
          if (txns.isNotEmpty) ...[
            const SectionTitle('Transactions'),
            Padding(
              padding: const EdgeInsets.only(
                left: 4,
                bottom: AppSpacing.sm,
              ),
              child: Text(
                [
                  '${totals.count} found',
                  if (totals.moneyOut > 0) '${rupees(totals.moneyOut)} out',
                  if (totals.moneyIn > 0 && !masked)
                    '${rupees(totals.moneyIn)} in',
                ].join(' · '),
                key: const ValueKey('search-totals'),
                style: AppTypography.bodyStrong.copyWith(color: palette.ink),
              ),
            ),
            txnCard(shown),
            if (left > 0)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const ValueKey('search-show-more'),
                  onPressed: () => setState(() => _limit += _page),
                  child: Text(
                    'Show ${left < _page ? left : _page} more of $left',
                  ),
                ),
              ),
          ],
        ],
      );
    }

    return AppPage(
      title: 'Search',
      header: field,
      padBody: false,
      body: body,
    );
  }
}

/// What the words were read as: "Money out", "₹500 or more", "Last month",
/// then the plain words, as chips.
class _Understood extends StatelessWidget {
  const _Understood({required this.parsed});

  final PlainQuery parsed;

  @override
  Widget build(BuildContext context) {
    if (parsed.labels.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    return Semantics(
      container: true,
      label: 'Search understood as',
      child: Padding(
        padding: const EdgeInsets.only(top: AppSpacing.sm),
        child: Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: [
            for (final l in parsed.labels)
              StatusPill(
                l,
                background: palette.tint,
                foreground: palette.accentText,
              ),
            for (final w in parsed.words)
              StatusPill(
                '"$w"',
                background: palette.subtle,
                foreground: palette.muted,
              ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.label, this.count);
  final String label;
  final int count;

  @override
  Widget build(BuildContext context) => SectionTitle(
    label,
    trailing: StatusPill(
      '$count',
      background: context.palette.tint,
      foreground: context.palette.accentText,
    ),
  );
}

class _Hint extends StatelessWidget {
  const _Hint({
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) =>
      EmptyView(icon: icon, title: title, message: message);
}
