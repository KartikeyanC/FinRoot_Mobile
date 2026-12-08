import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../../privacy/income_privacy.dart' show kIncomeMask;
import '../../privacy/investment_privacy.dart';
import '../application/holdings_view.dart';
import '../application/investment_editor_controller.dart';
import '../application/investments_providers.dart';
import '../domain/holding_accounts.dart';
import '../domain/holding_figures.dart';
import '../domain/investment.dart';
import '../domain/stock_lots.dart';
import 'account_shares.dart';
import 'holding_cards.dart';
import 'holding_row.dart';
import 'portfolio_allocation_screen.dart';
import 'returns_card.dart';

/// The holdings, split by type so stocks and mutual funds never blur
/// together:
///
///   All 7 │ Stocks 4 │ Mutual Funds 2 │ Gold 1     ← type tabs (swipe too)
///   [ Invested | Current · P&L · share by account ] ← totals for that type
///   ── Stocks · 4 ───────────────── +2,499.72      ← "All" groups by type
///   rows…
///
/// The tabs only appear when there is more than one type. Picking one
/// filters the rows and the summary card both; "All" keeps every row but
/// under a header per type, each with its own P&L.
///
/// With holdings in more than one demat account, the card also charts each
/// account's share; picking one there narrows everything to it, and "All"
/// tags each row with where it is held.
class HoldingsList extends ConsumerStatefulWidget {
  const HoldingsList({
    super.key,
    required this.items,
    required this.canWrite,
    this.header,
  });

  final List<PortfolioItem> items;
  final bool canWrite;

  /// Shown above everything (the live-prices note).
  final Widget? header;

  @override
  ConsumerState<HoldingsList> createState() => _HoldingsListState();
}

class _HoldingsListState extends ConsumerState<HoldingsList> {
  /// The picked type; null is "All".
  String? _asset;

  /// The picked demat account; null is all of them.
  String? _account;

  /// Rows ticked for a bulk delete (long-press one to start).
  final _selection = BulkSelection();

  @override
  void initState() {
    super.initState();
    _selection.addListener(_changed);
  }

  @override
  void dispose() {
    _selection
      ..removeListener(_changed)
      ..dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  /// A grouped stock is one row but several purchases; deleting the row
  /// deletes every purchase in it.
  Future<void> _deleteSelected(Map<String, PortfolioItem> byKey) async {
    final controller = ref.read(investmentEditorControllerProvider);
    await deleteSelected(
      context,
      selection: _selection,
      one: 'holding',
      many: 'holdings',
      message: "Every purchase in a grouped holding goes with it. This can't be undone.",
      delete: (key) async {
        final item = byKey[key];
        if (item == null) return;
        for (final r in recordsOf(item)) {
          await controller.delete(r.id);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final prices = ref.watch(holdingPricesProvider).value ?? const {};
    final records = widget.items.expand(recordsOf).toList();
    final accounts = accountsIn(records);
    // The picked account may have gone (locked as private): back to all.
    final account = accounts.length > 1 && accounts.contains(_account)
        ? _account
        : null;
    final items = account == null
        ? widget.items
        : groupPortfolio([
            for (final r in records)
              if (accountOf(r) == account) r,
          ]);
    // Every type stays on its tab, counted within the picked account.
    final counts = {for (final t in assetBreakdown(items)) t.asset: t.count};
    final types = [
      for (final t in assetBreakdown(widget.items))
        (asset: t.asset, count: counts[t.asset] ?? 0),
    ];
    // The picked type may have gone (its last holding deleted): back to All.
    final asset = types.any((t) => t.asset == _asset) ? _asset : null;
    final shown = asset == null
        ? items
        : items.where((i) => assetOf(i) == asset).toList();
    final summary = summarisePortfolio(shown.expand(recordsOf), prices);
    final line = Divider(height: 1, thickness: 1, color: context.palette.line);

    String keyOf(PortfolioItem item) => switch (item) {
      GroupedHolding(:final group) => 'g:${group.key}',
      SingleHolding(:final record) => record.id,
    };
    final byKey = {for (final i in items) keyOf(i): i};

    // Colours follow every account, private ones too, so hiding one never
    // repaints the rest.
    final everyAccount = accountsIn(
      ref.watch(allInvestmentsProvider).value ?? records,
    );
    Color colorOf(String a) => accountColor(
      context,
      a,
      everyAccount.contains(a) ? everyAccount : accounts,
    );
    List<HeldIn> heldIn(PortfolioItem item) => [
      if (accounts.length > 1 && account == null)
        for (final a in accountsIn(recordsOf(item)))
          (
            label: accountLabel(a),
            color: colorOf(a),
            qty: recordsOf(item)
                .where((r) => accountOf(r) == a)
                .fold(0, (s, r) => s + toLot(r).qty),
          ),
    ];

    final private = ref.watch(
      investmentPrivacyProvider.select((p) => p.privateAccounts),
    );
    final money = amountMask(ref, mask: kIncomeMask);
    double worth(String a) => summarisePortfolio(
      records.where(
        (r) => accountOf(r) == a && (asset == null || r.asset == asset),
      ),
      prices,
    ).current.amount.toDouble();
    final values = [for (final a in accounts) worth(a)];
    final percents = wholeShares(values);
    final chart = accounts.length < 2
        ? null
        : AccountSharesChart(
            title: asset == null
                ? 'Share by account'
                : '${assetLabel(asset)} by account',
            shares: [
              for (final (i, a) in accounts.indexed)
                (
                  account: a,
                  color: colorOf(a),
                  percent: percents[i],
                  amount: money(MoneyFormat.compact(values[i])),
                  private: private.contains(a),
                ),
            ],
            selected: account,
            // Ticked rows belong to the list they were ticked in.
            onSelected: (a) {
              _selection.clear();
              setState(() => _account = a);
            },
          );

    Widget row(PortfolioItem item) {
      final k = keyOf(item);
      return HoldingRow(
        key: ValueKey(k),
        item: item,
        canWrite: widget.canWrite,
        heldIn: heldIn(item),
        selecting: _selection.active,
        selected: _selection.contains(k),
        onToggle: () => _selection.toggle(k),
        onLongPress: widget.canWrite ? () => _selection.start(k) : null,
      );
    }

    // Long-press starts selecting too, but nothing on screen says so.
    // Cards (R6) are for looking; ticking rows happens in the list.
    final view = ref.watch(holdingsViewProvider);
    final cards = view == HoldingsView.cards && !_selection.active;
    final showSelect =
        widget.canWrite && !_selection.active && shown.isNotEmpty && !cards;

    // Tab 0 is All, then one per type, in the same order as the tab row.
    final index = asset == null
        ? 0
        : types.indexWhere((t) => t.asset == asset) + 1;

    final list = ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenGutter,
            0,
            AppSpacing.screenGutter,
            AppSpacing.lg,
          ),
          child: _SummaryCard(summary: summary, chart: chart),
        ),
        // R11: the way into Portfolio Allocation, on the "All" view only.
        if (asset == null && account == null && !_selection.active)
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpacing.screenGutter,
              0,
              AppSpacing.screenGutter,
              AppSpacing.lg,
            ),
            child: AllocationEntryCard(),
          ),
        line,
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.xxl),
            child: Text(
              'Nothing under ${assetLabel(asset ?? '')} in '
              '${accountLabel(account ?? '')}.',
              textAlign: TextAlign.center,
              style: AppTypography.body.copyWith(color: context.palette.muted),
            ),
          )
        else if (cards)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.screenGutter),
            child: HoldingCards(items: shown, canWrite: widget.canWrite),
          )
        else if (asset == null && types.length > 1)
          for (final t in types.where((t) => t.count > 0)) ...[
            _TypeHeader(
              asset: t.asset,
              count: t.count,
              items: [
                for (final i in items)
                  if (assetOf(i) == t.asset) i,
              ],
              prices: prices,
            ),
            line,
            for (final i in items)
              if (assetOf(i) == t.asset) ...[row(i), line],
          ]
        else
          for (final i in shown) ...[row(i), line],
        // R6: the return on what is shown, against the Nifty 50 — after
        // the holdings, which stay first.
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenGutter,
            AppSpacing.lg,
            AppSpacing.screenGutter,
            AppSpacing.lg,
          ),
          child: ReturnsCard(items: shown),
        ),
      ],
    );

    // The tab row stays put while the list scrolls under it.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenGutter,
            AppSpacing.xs,
            AppSpacing.screenGutter,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_selection.active) ...[
                SelectionBar(
                  selection: _selection,
                  shown: [for (final i in shown) keyOf(i)],
                  onDelete: () => _deleteSelected(byKey),
                ),
                const SizedBox(height: AppSpacing.md),
              ] else
                ?widget.header,
              if (types.length > 1 ||
                  (!_selection.active && shown.isNotEmpty)) ...[
                Row(
                  children: [
                    Expanded(
                      child: types.length > 1
                          ? _TypeTabs(
                              total: items.length,
                              types: types,
                              selected: asset,
                              onSelected: (a) => setState(() => _asset = a),
                            )
                          : const SizedBox.shrink(),
                    ),
                    if (showSelect)
                      TextButton.icon(
                        key: const Key('select-holdings'),
                        onPressed: _selection.begin,
                        icon: const Icon(Icons.checklist_outlined, size: 20),
                        label: const Text('Select'),
                      ),
                    if (!_selection.active && shown.isNotEmpty)
                      IconButton(
                        key: const Key('holdings-view'),
                        tooltip: cards ? 'Show as a list' : 'Show as cards',
                        onPressed: () => ref
                            .read(holdingsViewProvider.notifier)
                            .set(
                              cards ? HoldingsView.list : HoldingsView.cards,
                            ),
                        icon: Icon(
                          cards
                              ? Icons.view_list_rounded
                              : Icons.grid_view_rounded,
                          size: 20,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
              ],
            ],
          ),
        ),
        Expanded(
          // Swipe right-to-left for the next type, left-to-right for the
          // previous one; the tab row follows.
          child: types.length > 1
              ? SwipeTabs(
                  index: index,
                  count: types.length + 1,
                  onChanged: (i) => setState(
                    () => _asset = i == 0 ? null : types[i - 1].asset,
                  ),
                  child: list,
                )
              : list,
        ),
      ],
    );
  }
}

/// "All 7 │ Stocks 4 │ Mutual Funds 2": underlined text tabs, lighter than
/// the Holdings / Price alerts pills above so the two never read as one row.
class _TypeTabs extends StatelessWidget {
  const _TypeTabs({
    required this.total,
    required this.types,
    required this.selected,
    required this.onSelected,
  });

  final int total;
  final List<({String asset, int count})> types;
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    Widget tab(String? asset, String label, int count) {
      final on = asset == selected;
      return RevealWhenSelected(
        selected: on,
        child: Semantics(
          button: true,
          selected: on,
          label: '$label, $count',
          excludeSemantics: true,
          child: InkWell(
            key: Key('asset-tab-${asset ?? 'all'}'),
            onTap: () => onSelected(asset),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.sm,
                AppSpacing.sm,
                AppSpacing.sm,
                6,
              ),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: on ? palette.accentText : Colors.transparent,
                    width: 2,
                  ),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: AppTypography.bodyStrong.copyWith(
                      color: on ? palette.accentText : palette.muted,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: on ? Tones.accent(context).bg : palette.card,
                      borderRadius: BorderRadius.circular(999),
                      border: on ? null : Border.all(color: palette.line),
                    ),
                    child: Text(
                      '$count',
                      style: AppTypography.label.copyWith(
                        color: on ? palette.accentText : palette.muted,
                        fontWeight: FontWeight.w700,
                        fontSize: 11.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          tab(null, 'All', total),
          for (final t in types) ...[
            const SizedBox(width: AppSpacing.xs),
            tab(t.asset, assetLabel(t.asset), t.count),
          ],
        ],
      ),
    );
  }
}

/// The band above each type in "All": the type and its count on the left,
/// that type's P&L and return on the right edge, where the rows' figures sit.
class _TypeHeader extends ConsumerWidget {
  const _TypeHeader({
    required this.asset,
    required this.count,
    required this.items,
    required this.prices,
  });

  final String asset;
  final int count;
  final List<PortfolioItem> items;
  final Map<String, double> prices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final m = amountMask(ref);
    final s = summarisePortfolio(items.expand(recordsOf), prices);
    final gain = s.gain.amount.toDouble();
    final color = gain >= 0 ? context.finance.income : context.finance.expense;
    final pct = s.invested.amount.sign == 0 ? null : s.returnPct;

    return Container(
      key: Key('type-header-$asset'),
      color: palette.card,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.screenGutter,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '${assetLabel(asset)}  ·  $count',
              style: AppTypography.bodyStrong.copyWith(color: palette.ink),
            ),
          ),
          Text(
            '${m(signedAmount(gain, s.current.currency))}  ${signedPct(pct)}',
            style: AppTypography.label.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// Invested | Current on top, then P&L with its return as a pill.
class _SummaryCard extends ConsumerWidget {
  const _SummaryCard({required this.summary, this.chart});
  final PortfolioSummary summary;

  /// How the total splits between demat accounts, when there are several.
  final Widget? chart;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final m = amountMask(ref);
    final up = summary.gain.amount.sign >= 0;
    final cur = summary.current.currency;
    const tabular = [FontFeature.tabularFigures()];
    final label = AppTypography.label.copyWith(
      color: palette.muted,
      fontWeight: FontWeight.w500,
      fontSize: 13,
    );
    final figure = AppTypography.title.copyWith(
      color: palette.ink,
      fontFeatures: tabular,
    );

    Widget cell(String name, double v, CrossAxisAlignment align) => Column(
      crossAxisAlignment: align,
      children: [
        Text(name, style: label),
        const SizedBox(height: 4),
        Text(m(plainAmount(v, cur)), style: figure),
      ],
    );

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            runSpacing: AppSpacing.sm,
            spacing: AppSpacing.md,
            children: [
              cell(
                'Invested',
                summary.invested.amount.toDouble(),
                CrossAxisAlignment.start,
              ),
              cell(
                'Current',
                summary.current.amount.toDouble(),
                CrossAxisAlignment.end,
              ),
            ],
          ),
          Divider(height: AppSpacing.xl, color: palette.line),
          Row(
            children: [
              Text(
                'P&L',
                style: AppTypography.body.copyWith(color: palette.muted),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.end,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: 4,
                  children: [
                    Text(
                      m(signedAmount(summary.gain.amount.toDouble(), cur)),
                      key: const Key('summary-pnl'),
                      style: AppTypography.title.copyWith(
                        color: up
                            ? context.finance.income
                            : context.finance.expense,
                        fontFeatures: tabular,
                      ),
                    ),
                    TonePill(
                      signedPct(
                        summary.invested.amount.sign == 0
                            ? null
                            : summary.returnPct,
                      ),
                      up ? Tones.mint(context) : Tones.coral(context),
                      dot: false,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (chart case final chart?) ...[
            Divider(height: AppSpacing.xl, color: palette.line),
            chart,
          ],
        ],
      ),
    );
  }
}
