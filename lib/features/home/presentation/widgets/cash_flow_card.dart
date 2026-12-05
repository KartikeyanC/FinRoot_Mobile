import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/money/money_format.dart';
import '../../../../design/design.dart';
import '../../../accounts/application/accounts_providers.dart';
import '../../../accounts/domain/account.dart';
import '../../../accounts/domain/account_closed.dart';
import '../../../cards/application/card_settings.dart';
import '../../../cards/domain/card_cycle.dart';
import '../../../privacy/income_privacy.dart';
import '../../../transactions/domain/ledger_range.dart';
import '../../application/cash_flow_providers.dart';
import '../../domain/cash_flow.dart';
import 'home_parts.dart';

/// Home's Cash flow card (R4, #31): money in, money out and money invested
/// for the period and accounts picked, and what was left over. The period
/// and accounts are remembered on this phone. The web's twin is the
/// Overview's Cash flow card; the sums are `cash_flow.dart`.
class CashFlowCard extends ConsumerWidget {
  const CashFlowCard({super.key, this.now = DateTime.now});

  /// "Today" for the periods; tests fix it.
  final DateTime Function() now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = ref.watch(cashFlowViewProvider);
    final accountsAsync = ref.watch(workspaceAccountsProvider);
    final accounts = accountsAsync.value ?? const <AccountEntity>[];
    // A picked account since deleted is dropped; none left means all.
    final picked = accountsAsync.hasValue
        ? [
            for (final id in view.accounts)
              if (accounts.any((a) => a.id == id)) id,
          ]
        : view.accounts;
    final txns = ref.watch(cashFlowTransactionsProvider(view.period));
    final masked = ref.watch(incomePrivacyProvider).masked;
    final palette = context.palette;
    final finance = context.finance;
    final today = localDay(now());

    final flow = cashFlow(
      txns.value ?? const <CashFlowTxn>[],
      {for (final a in accounts) a.id: a.type},
      CashFlowView(period: view.period, accounts: picked),
      today,
    );
    final short = flow.left < 0;
    final year = now().year;
    final pastCache = startsBeforeCache(
      DateTime.parse(flow.from),
      now(),
    );
    final accountsLabel = switch (picked.length) {
      0 => 'All accounts',
      1 =>
        accounts.where((a) => a.id == picked.first).firstOrNull?.name ??
            '1 account',
      _ => '${picked.length} accounts',
    };

    Widget figure(String label, String value, {Color? color, Key? key}) =>
        Column(
          key: key,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: AppTypography.title.copyWith(
                  color: color ?? palette.ink,
                ),
              ),
            ),
          ],
        );

    return HomeSection(
      title: 'Cash flow',
      trailing: _AccountsButton(
        label: accountsLabel,
        onTap: () => _pickAccounts(context, ref, accounts, picked),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilterPills<CashFlowPeriod>(
            options: [
              for (final p in CashFlowPeriod.values)
                FilterPill<CashFlowPeriod>(p, p.label),
            ],
            selected: view.period,
            onSelected: ref.read(cashFlowViewProvider.notifier).setPeriod,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '${shortDay(flow.from, thisYear: year)} to '
            '${shortDay(flow.to, thisYear: year)}',
            style: AppTypography.caption.copyWith(color: palette.muted),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (txns.hasError)
            Text(
              "Couldn't read your transactions. Try again in a moment.",
              style: AppTypography.body.copyWith(color: palette.muted),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: figure(
                    'Money in',
                    masked ? kIncomeMask : MoneyFormat.money(flow.moneyIn),
                    color: finance.income,
                    key: const ValueKey('cash-flow-in'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: figure(
                    'Money out',
                    MoneyFormat.money(flow.moneyOut),
                    key: const ValueKey('cash-flow-out'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: figure(
                    'Invested',
                    MoneyFormat.money(flow.invested),
                    color: palette.accentText,
                    key: const ValueKey('cash-flow-invested'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: figure(
                    short ? 'Short by' : 'Left over',
                    masked ? kIncomeMask : MoneyFormat.money(flow.left.abs()),
                    color: short ? finance.expense : null,
                    key: const ValueKey('cash-flow-left'),
                  ),
                ),
              ],
            ),
          ],
          if (pastCache) ...[
            const SizedBox(height: AppSpacing.md),
            Text(
              'Counts what this phone holds: about the last six months.',
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _pickAccounts(
    BuildContext context,
    WidgetRef ref,
    List<AccountEntity> accounts,
    List<String> picked,
  ) {
    final choices = openForPicking(
      accounts,
      (a) => a.id,
      ref.read(closedAccountsProvider),
      keep: picked,
    );
    return showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _AccountsSheet(choices: choices),
    );
  }
}

class _AccountsButton extends StatelessWidget {
  const _AccountsButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Semantics(
      button: true,
      label: 'Accounts: $label',
      excludeSemantics: true,
      child: Material(
        key: const ValueKey('cash-flow-accounts'),
        color: palette.card,
        shape: StadiumBorder(side: BorderSide(color: palette.line)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: 6,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 150),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.label.copyWith(color: palette.ink),
                    ),
                  ),
                  Icon(
                    Icons.expand_more_rounded,
                    size: 16,
                    color: palette.muted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// All accounts, or the ones ticked. Each tap saves at once.
class _AccountsSheet extends ConsumerWidget {
  const _AccountsSheet({required this.choices});

  final List<AccountEntity> choices;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picked = ref.watch(cashFlowViewProvider).accounts;
    final controller = ref.read(cashFlowViewProvider.notifier);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                AppSpacing.sm,
                AppSpacing.xl,
                AppSpacing.sm,
              ),
              child: Text('Accounts', style: AppTypography.title),
            ),
            ListTile(
              title: const Text('All accounts'),
              trailing: picked.isEmpty
                  ? const Icon(Icons.check_rounded)
                  : null,
              onTap: controller.allAccounts,
            ),
            const Divider(height: 1),
            for (final a in choices)
              CheckboxListTile(
                value: picked.contains(a.id),
                title: Text(a.name),
                subtitle: Text(a.typeLabel),
                onChanged: (_) => controller.toggleAccount(a.id),
              ),
            if (choices.isEmpty)
              const ListTile(title: Text('No accounts yet')),
          ],
        ),
      ),
    );
  }
}
