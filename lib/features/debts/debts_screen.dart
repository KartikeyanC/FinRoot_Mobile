import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/error/failure.dart';
import '../../core/money/money_format.dart';
import '../../design/design.dart';
import '../accounts/presentation/wealth_kit.dart';
import '../sync/application/sync_engine.dart';
import '../workspace/application/workspace_providers.dart';
import 'debt_editor.dart';
import 'debt_form_sheet.dart';
import 'debts.dart';
import 'emi_schedule_sheet.dart';
import 'net_worth_switch.dart';

final _due = DateFormat('d MMM yyyy');

/// Debts / EMIs — the web dashboard's Debts page on the phone: what's paid,
/// what's left, the next instalment and "Mark paid"; add a debt with the +
/// button, tap one to edit or delete it. Each loan has a "Count in net
/// worth" switch (R6).
///
/// Opened from a Net worth row with [focusId] (`/debts?debt=<id>`), it
/// scrolls to that loan and rings it for a moment.
class DebtsScreen extends ConsumerStatefulWidget {
  const DebtsScreen({super.key, this.focusId});

  /// The loan to scroll to and ring.
  final String? focusId;

  @override
  ConsumerState<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends ConsumerState<DebtsScreen> {
  final _focusKey = GlobalKey();
  String? _pending;
  String? _ringed;
  Timer? _ringTimer;

  @override
  void initState() {
    super.initState();
    _pending = widget.focusId;
  }

  @override
  void dispose() {
    _ringTimer?.cancel();
    super.dispose();
  }

  /// Once the loan is on screen: scroll to it, ring it, and let it go.
  void _focus(List<Debt> list) {
    final id = _pending;
    if (id == null || !list.any((d) => d.id == id)) return;
    _pending = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _ringed = id);
      final target = _focusKey.currentContext;
      if (target != null) {
        unawaited(
          Scrollable.ensureVisible(
            target,
            alignment: 0.3,
            duration: const Duration(milliseconds: 300),
          ),
        );
      }
      _ringTimer?.cancel();
      _ringTimer = Timer(const Duration(milliseconds: 2500), () {
        if (mounted) setState(() => _ringed = null);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final debts = ref.watch(debtsProvider);
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? false;
    final hasAny = debts.value?.isNotEmpty ?? false;
    return AppPage(
      title: 'Debts',
      padBody: false,
      floatingActionButton: canWrite && hasAny
          ? AddFab(label: 'Debt', onPressed: () => openDebtForm(context))
          : null,
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(syncEngineProvider.notifier).syncNow(force: true),
        child: debts.when(
          loading: () => const LoadingView(),
          error: (e, _) => ErrorView(e),
          data: (list) {
            if (list.isEmpty) {
              return EmptyView(
                title: 'No debts',
                message:
                    'Add a loan or EMI plan to see what is paid, what is '
                    'left and when the next EMI is due.',
                icon: Icons.account_balance_outlined,
                action: canWrite
                    ? FilledButton(
                        key: const ValueKey('debt-add-empty'),
                        onPressed: () => openDebtForm(context),
                        child: const Text('Add a debt'),
                      )
                    : null,
              );
            }
            _focus(list);
            final open = list.where((d) => !d.isClosed).toList();
            final owed = open.fold<double>(0, (s, d) => s + d.remaining);
            final monthly = open.fold<double>(0, (s, d) => s + d.monthly);
            return ListView(
              // Every card laid out while one is to be scrolled to.
              scrollCacheExtent: widget.focusId == null
                  ? null
                  : const ScrollCacheExtent.pixels(100000),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenGutter,
                AppSpacing.xs,
                AppSpacing.screenGutter,
                96,
              ),
              children: [
                MetricCard(
                  eyebrow: 'Still owed',
                  figure: MoneyFormat.short(owed),
                  figureSuffix: 'across ${open.length} open',
                  status: '${MoneyFormat.money(monthly)} in EMIs a month',
                  statusColor: context.palette.muted,
                ),
                SectionTitle(
                  'Loans',
                  trailing: Text(
                    '${open.length} of ${list.length} open',
                    style: AppTypography.label.copyWith(
                      color: context.palette.muted,
                    ),
                  ),
                ),
                for (final d in list) ...[
                  _DebtCard(
                    d,
                    key: d.id == widget.focusId ? _focusKey : null,
                    ringed: d.id == _ringed,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _DebtCard extends ConsumerWidget {
  const _DebtCard(this.debt, {super.key, this.ringed = false});
  final Debt debt;

  /// Opened from its Net worth row: ringed for a moment.
  final bool ringed;

  Future<void> _markPaid(
    BuildContext context,
    WidgetRef ref,
    DebtInstallment i,
  ) async {
    final money = MoneyFormat.money(i.amount, currency: debt.currency);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Mark EMI ${i.month} paid?'),
        content: Text(
          '$money to ${debt.lender}. This only ticks it off; '
          'add the expense too if you want it in your transactions.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Mark paid'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref
          .read(debtEditorProvider)
          .updateInstallment(debt, i.month, paid: true);
    } on Failure catch (f) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(f.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final finance = context.finance;
    final next = debt.nextDue;
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? false;
    final overdue =
        next?.dueDate != null && next!.dueDate!.isBefore(DateTime.now());

    final Widget pill = debt.isClosed
        ? TonePill('Closed', Tones.mint(context))
        : overdue
        ? TonePill('Overdue', Tones.coral(context))
        : TonePill('Active', Tones.sky(context));
    final tone = debt.isClosed
        ? Tones.mint(context)
        : overdue
        ? Tones.coral(context)
        : Tones.sky(context);

    final card = AppCard(
      onTap: canWrite ? () => openDebtForm(context, editing: debt) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ToneTile(icon: Icons.account_balance_outlined, tone: tone),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      debt.lender,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(
                        color: palette.ink,
                        fontSize: 15,
                      ),
                    ),
                    if (debt.category.isNotEmpty)
                      Text(
                        debt.category,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label.copyWith(
                          color: palette.muted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              pill,
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Text.rich(
            TextSpan(
              text: MoneyFormat.short(debt.paidAmount, currency: debt.currency),
              style: AppTypography.title.copyWith(
                color: palette.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              children: [
                TextSpan(
                  text:
                      '  paid of ${MoneyFormat.short(debt.total, currency: debt.currency)}',
                  style: AppTypography.body.copyWith(color: palette.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          SlimBar(
            value: debt.progress.toDouble(),
            color: debt.isClosed ? finance.success : tone.fg,
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            '${debt.paidCount} of ${debt.duration} EMIs paid · '
            '${MoneyFormat.money(debt.remaining, currency: debt.currency)} left',
            style: AppTypography.label.copyWith(
              color: palette.muted,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (next != null) ...[
            const SizedBox(height: AppSpacing.md),
            Divider(height: 1, color: palette.line),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Next: EMI ${next.month} · ${MoneyFormat.money(next.amount, currency: debt.currency)}'
                    '${next.dueDate == null ? '' : ' · due ${_due.format(next.dueDate!)}'}',
                    style: AppTypography.bodyStrong.copyWith(
                      color: overdue ? finance.expense : palette.ink,
                    ),
                  ),
                ),
                if (canWrite) ...[
                  const SizedBox(width: AppSpacing.sm),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => _markPaid(context, ref, next),
                    child: const Text('Mark paid'),
                  ),
                ],
              ],
            ),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: ValueKey('debt-emis-${debt.id}'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              onPressed: () => openEmiSchedule(context, debt.id),
              icon: const Icon(Icons.list_alt_outlined, size: 18),
              label: Text(canWrite ? 'All EMIs · change amounts' : 'All EMIs'),
            ),
          ),
          if (debt.notes != null && debt.notes!.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              debt.notes!,
              style: AppTypography.label.copyWith(
                color: palette.muted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          CountInNetWorthSwitch(debt: debt, canWrite: canWrite),
        ],
      ),
    );
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      foregroundDecoration: BoxDecoration(
        borderRadius: AppRadius.card,
        border: Border.all(
          color: ringed ? palette.accent : Colors.transparent,
          width: 2,
        ),
      ),
      child: card,
    );
  }
}
