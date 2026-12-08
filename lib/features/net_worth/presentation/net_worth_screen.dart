import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/relative_time.dart';
import '../../../design/design.dart';
import '../../../domain/constants.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../../home/domain/home_charts.dart';
import '../../menus/application/menu_providers.dart';
import '../../menus/presentation/menu_locked_view.dart';
import '../../privacy/income_privacy.dart' show kIncomeMask;
import '../../privacy/investment_privacy.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/net_worth_editor_controller.dart';
import '../application/net_worth_providers.dart';
import '../domain/net_worth.dart';
import '../domain/net_worth_shares.dart';
import 'entry_form_sheet.dart';
import 'net_worth_open.dart';

/// Net worth (M11) — assets minus liabilities: the rows the person adds, plus
/// accounts, investments and loans pulled in read-only (the web Net Worth page
/// does the same). Menu-gated. Online-only (not cached).
///
/// R6: an item owned in part counts at your share ("50% of ₹X"); a loan can
/// be left out (named under liabilities); every row opens its item.
class NetWorthScreen extends ConsumerWidget {
  const NetWorthScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final locked =
        ref.watch(menuStatusProvider(FeatureMenu.netWorth)) ==
        MenuStatus.locked;
    if (locked) {
      return const AppPage(
        title: 'Net worth',
        body: MenuLockedView(
          feature: 'Net worth',
          icon: Icons.balance_outlined,
        ),
      );
    }

    final entries = ref.watch(netWorthEntriesProvider);
    final all = ref.watch(netWorthAllEntriesProvider);
    final totals = ref.watch(netWorthTotalsProvider);
    final history = ref.watch(netWorthHistoryProvider);
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? true;
    final hasEntries = all.isNotEmpty;
    final leftOut = ref.watch(netWorthLoansLeftOutProvider);

    return AppPage(
      title: 'Net worth',
      padBody: false,
      floatingActionButton: canWrite && hasEntries
          ? AddFab(
              label: 'Item',
              onPressed: () => openNetWorthEntryForm(context),
            )
          : null,
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(netWorthEntriesProvider);
          ref.invalidate(netWorthHistoryProvider);
        },
        child: entries.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(
            e,
            onRetry: () => ref.invalidate(netWorthEntriesProvider),
          ),
          data: (_) => ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenGutter,
              AppSpacing.xs,
              AppSpacing.screenGutter,
              96,
            ),
            children: [
              if (all.isEmpty)
                _Empty(canWrite: canWrite)
              else ...[
                _HeadlineCard(
                  totals: totals,
                  history: history.value ?? const [],
                ),
                _GroupSection(
                  title: 'Assets',
                  entries: all.where((e) => e.isAsset).toList(),
                  total: totals.assets,
                  canWrite: canWrite,
                ),
                _GroupSection(
                  title: 'Liabilities',
                  entries: all.where((e) => !e.isAsset).toList(),
                  total: totals.liabilities,
                  canWrite: canWrite,
                ),
                if (leftOut > 0) _LeftOutNote(count: leftOut),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _HeadlineCard extends ConsumerStatefulWidget {
  const _HeadlineCard({required this.totals, required this.history});
  final NetWorthTotals totals;
  final List<NetWorthPoint> history;

  @override
  ConsumerState<_HeadlineCard> createState() => _HeadlineCardState();
}

/// The headline figure over capsule columns from the ₹0 line, one per month
/// (design v2). While net worth is below zero they hang down, so you watch
/// them shrink. The range row above picks how many months.
class _HeadlineCardState extends ConsumerState<_HeadlineCard> {
  WorthRange _range = WorthRange.y1;
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final finance = context.finance;
    // The eye on Investments: any figure here less the accounts would give
    // the investments away, so all of them hide.
    final m = amountMask(ref, mask: kIncomeMask);
    final totals = widget.totals;
    final history = widget.history;
    final monthly = monthlyNetWorth([
      for (final p in history)
        (on: p.capturedOn, value: p.netWorth.amount.toDouble()),
    ]);
    final byMonth = monthly.length >= 2;
    // Under two months recorded: one column a day, the last fortnight.
    final days = history.length > 14
        ? history.sublist(history.length - 14)
        : history;
    final points = byMonth
        ? [
            for (final m in _range.take(monthly))
              (label: DateFormat('MMM').format(m.month), value: m.value),
          ]
        : [
            for (final p in days)
              (
                label: DateFormat('d MMM').format(p.capturedOn),
                value: p.netWorth.amount.toDouble(),
              ),
          ];

    String? status;
    var up = true;
    if (points.length >= 2) {
      final delta = points.last.value - points.first.value;
      up = delta >= 0;
      final amount = m(MoneyFormat.short(delta.abs()));
      status = byMonth
          ? '${up ? '▲' : '▼'} $amount in ${_range.span}'
          : '${up ? '+' : '-'}$amount since '
                '${RelativeTime.dayLabel(days.first.capturedOn)}';
    }
    final sel = points.isEmpty
        ? 0
        : (_picked ?? points.length - 1).clamp(0, points.length - 1);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (byMonth) ...[
          FilterPills<WorthRange>(
            options: [
              for (final r in WorthRange.values) FilterPill(r, r.label),
            ],
            selected: _range,
            onSelected: (r) => setState(() {
              _range = r;
              _picked = null;
            }),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        MetricCard(
          eyebrow: 'Net worth',
          figure: m(totals.netWorth.formatShort()),
          status: status ?? 'Assets minus liabilities',
          statusColor: status == null
              ? palette.muted
              : (up ? finance.income : finance.expense),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (points.length >= 2) ...[
                CapsuleColumns(
                  key: const Key('net-worth-chart'),
                  columns: [
                    for (final p in points)
                      CapsuleColumn(label: p.label, value: p.value),
                  ],
                  selected: sel,
                  onSelect: (i) => setState(() => _picked = i),
                  zeroLine: true,
                  bubble: (i) {
                    final p = points[i];
                    if (i == 0) return (m(MoneyFormat.money(p.value)), p.label);
                    final ch = p.value - points[i - 1].value;
                    return (
                      m(MoneyFormat.money(p.value)),
                      '${p.label} · ${ch >= 0 ? '▲' : '▼'} ${m(MoneyFormat.short(ch.abs()))}',
                    );
                  },
                  semanticsLabel:
                      'Net worth by ${byMonth ? 'month' : 'day'}: ${[for (final p in points) '${p.label} ${m(MoneyFormat.money(p.value))}'].join(', ')}',
                  height: 188,
                  maxBarWidth: 20,
                  labelStep: points.length > 10
                      ? 3
                      : points.length > 6
                      ? 2
                      : 1,
                ),
                const SizedBox(height: AppSpacing.lg),
              ],
              SplitBar([
                BarSegment(
                  'Assets',
                  totals.assets.amount.toDouble(),
                  palette.accent,
                  amountLabel: m(totals.assets.formatShort()),
                ),
                BarSegment(
                  'Liabilities',
                  totals.liabilities.amount.toDouble(),
                  Tones.coral(context).fg,
                  amountLabel: m(totals.liabilities.formatShort()),
                ),
              ]),
            ],
          ),
        ),
      ],
    );
  }
}

IconData _iconForGroup(String group) => switch (group) {
  'liquid' => Icons.payments_outlined,
  'bank' => Icons.account_balance_outlined,
  'mutual_funds' => Icons.pie_chart_outline,
  'stocks' => Icons.show_chart_rounded,
  'credit_card' => Icons.credit_card_outlined,
  'car_loan' => Icons.directions_car_outlined,
  'home_loan' => Icons.home_outlined,
  'personal_loan' => Icons.person_outline,
  'other_liability' => Icons.receipt_long_outlined,
  _ => Icons.category_outlined,
};

class _GroupSection extends ConsumerWidget {
  const _GroupSection({
    required this.title,
    required this.entries,
    required this.total,
    required this.canWrite,
  });

  final String title;
  final List<NetWorthEntry> entries;
  final Money total;
  final bool canWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final isAsset = entries.first.isAsset;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          title,
          trailing: Text(
            amountMask(ref, mask: kIncomeMask)(total.formatShort()),
            style: AppTypography.bodyStrong.copyWith(
              color: isAsset ? context.palette.ink : context.finance.expense,
            ),
          ),
        ),
        for (final e in entries) _EntryRow(entry: e, canWrite: canWrite),
      ],
    );
  }
}

class _EntryRow extends ConsumerWidget {
  const _EntryRow({required this.entry, required this.canWrite});
  final NetWorthEntry entry;
  final bool canWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tone = entry.isAsset ? Tones.mint(context) : Tones.coral(context);
    final source = entry.source;
    final hidden = ref.watch(amountsHiddenProvider);
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ListRow(
        key: ValueKey('nw-${entry.id}'),
        // R6 (#44): a synced row opens its account, holding or loan; a row
        // entered by hand, its edit sheet (read-only for a viewer).
        onTap: () => openNetWorthRow(context, ref, entry, canWrite: canWrite),
        leading: ToneTile(icon: _iconForGroup(entry.group), tone: tone),
        title: entry.name,
        subtitle: source == null
            ? groupLabel(entry.group)
            : '${groupLabel(entry.group)} · ${source.label}',
        trailing: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * 0.5,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    // R6 (#42): what net worth counts — your share.
                    if (hidden)
                      Text(
                        kIncomeMask,
                        style: AppTypography.bodyStrong.copyWith(
                          color: context.palette.ink,
                        ),
                      )
                    else
                      AmountText(
                        entry.counted.amount.toDouble(),
                        currency: entry.counted.currency,
                        signed: false,
                        color: entry.isAsset ? null : context.finance.expense,
                      ),
                    if (entry.partlyOwned)
                      Text(
                        '${shareLabel(entry.share)}% of '
                        '${hidden ? kIncomeMask : entry.amount.format()}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.caption.copyWith(
                          color: context.palette.muted,
                        ),
                      ),
                  ],
                ),
              ),
              if (canWrite && source == null)
                RowMenu(
                  tooltip: 'Entry actions',
                  onSelected: (v) async {
                    if (v == 'edit') {
                      unawaited(openNetWorthEntryForm(context, editing: entry));
                      return;
                    }
                    final messenger = ScaffoldMessenger.of(context);
                    try {
                      await ref
                          .read(netWorthEditorControllerProvider)
                          .delete(entry.id);
                    } on Failure catch (f) {
                      messenger.showSnackBar(
                        SnackBar(content: Text(f.message)),
                      );
                    }
                  },
                  items: const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(value: 'delete', child: Text('Delete')),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// R6 (#43): loans switched off on Debts, so their absence here is no
/// mystery. Opens Debts, where the switch is.
class _LeftOutNote extends StatelessWidget {
  const _LeftOutNote({required this.count});
  final int count;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        key: const Key('nw-loans-left-out'),
        style: TextButton.styleFrom(
          foregroundColor: context.palette.muted,
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        ),
        onPressed: () => context.push('/debts'),
        icon: const Icon(Icons.visibility_off_outlined, size: 18),
        label: Text(
          '$count ${count == 1 ? 'loan' : 'loans'} left out of net worth',
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.canWrite});
  final bool canWrite;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xl),
      child: CardEmpty(
        icon: Icons.balance_outlined,
        title: 'Build the picture',
        message:
            'Your accounts, investments and loans show up here on their own. '
            'Add anything else you own or owe: the difference is your net '
            'worth, and the app tracks it over time.',
        actionLabel: canWrite ? 'Add an item' : null,
        onAction: canWrite ? () => openNetWorthEntryForm(context) : null,
      ),
    );
  }
}
