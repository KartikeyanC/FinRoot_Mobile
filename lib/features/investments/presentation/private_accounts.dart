import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/design.dart';
import '../../app_lock/app_lock.dart';
import '../../app_lock/confirm_its_you.dart';
import '../../privacy/investment_privacy.dart';
import '../application/investments_providers.dart';
import '../domain/holding_accounts.dart';

/// The eye on the Investments screen. A tap hides or shows every amount; a
/// long-press, after proof it is you, opens the private accounts. Nothing on
/// it says private accounts exist: no tooltip, no screen-reader hint
/// (Settings has the same door with a label).
class InvestmentEyeButton extends ConsumerWidget {
  const InvestmentEyeButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(amountsHiddenProvider);
    final palette = context.palette;
    void toggle() =>
        ref.read(investmentPrivacyProvider.notifier).setAmountsHidden(!hidden);
    return Semantics(
      button: true,
      label: hidden ? 'Show amounts' : 'Hide amounts',
      onTap: toggle,
      excludeSemantics: true,
      child: Material(
        color: hidden ? palette.tint : palette.card,
        shape: CircleBorder(
          side: BorderSide(color: hidden ? palette.accent : palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('investments-eye'),
          onTap: toggle,
          onLongPress: () => openPrivateAccounts(context, ref),
          child: SizedBox.square(
            dimension: AppSpacing.minTouchTarget,
            child: Icon(
              hidden
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 22,
              color: hidden ? palette.accentText : palette.ink,
            ),
          ),
        ),
      ),
    );
  }
}

/// Proves it is the owner, shows the private accounts, and lets them choose
/// which accounts are private.
Future<void> openPrivateAccounts(BuildContext context, WidgetRef ref) async {
  final privacy = ref.read(investmentPrivacyProvider.notifier);
  if (!ref.read(investmentPrivacyProvider).unlocked) {
    if (!await confirmItsYou(context, ref)) return;
    privacy.unlock();
  }
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) =>
        const ClosesWhenPrivateLocks(child: _PrivateAccountsSheet()),
  );
}

class _PrivateAccountsSheet extends ConsumerWidget {
  const _PrivateAccountsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final privacy = ref.watch(investmentPrivacyProvider);
    final all = ref.watch(allInvestmentsProvider);
    final accounts = accountsIn(all.value ?? const []);
    final pin = ref.watch(appLockProvider).mode == AppLockMode.pin;
    final muted = AppTypography.body.copyWith(color: palette.muted);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          0,
          AppSpacing.screenGutter,
          AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Private accounts',
              style: AppTypography.title.copyWith(color: palette.ink),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'A private account stays hidden here and in Home, Net worth, '
              'Freedom and price alerts. It shows after you confirm it\'s '
              'you, and hides again when you leave FinRoot.',
              style: muted,
            ),
            const SizedBox(height: AppSpacing.md),
            if (accounts.isEmpty)
              Text(
                all.isLoading
                    ? 'Loading your accounts…'
                    : all.hasError
                    ? 'Couldn\'t load your accounts. Check the connection and '
                          'try again.'
                    : 'Add a holding first. Its broker is the account.',
                style: muted,
              )
            else
              AppCard(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Column(
                  children: [
                    for (final a in accounts)
                      SwitchListTile(
                        key: Key('private-$a'),
                        title: Text(accountLabel(a)),
                        subtitle: Text(
                          privacy.privateAccounts.contains(a)
                              ? 'Private'
                              : 'Always shown',
                        ),
                        value: privacy.privateAccounts.contains(a),
                        onChanged: (on) => ref
                            .read(investmentPrivacyProvider.notifier)
                            .setPrivate(a, on),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: AppSpacing.md),
            Text(
              [
                if (!pin)
                  'Opens with this phone\'s own lock. If someone at home knows '
                      'it, set a FinRoot PIN in Settings, App lock.',
                'This hides the account on this phone only. The website, '
                    'backups and other members of this workspace still show '
                    'it.',
              ].join('\n\n'),
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Private accounts showing · Hide now", while one is. Nothing otherwise.
class PrivateAccountsBanner extends ConsumerWidget {
  const PrivateAccountsBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final privacy = ref.watch(investmentPrivacyProvider);
    final records = ref.watch(allInvestmentsProvider).value ?? const [];
    final showing =
        privacy.unlocked &&
        accountsIn(records).any(privacy.privateAccounts.contains);
    if (!showing) return const SizedBox.shrink();
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Container(
        decoration: BoxDecoration(
          color: palette.tint,
          borderRadius: BorderRadius.circular(14),
        ),
        padding: const EdgeInsets.only(left: AppSpacing.md),
        child: Row(
          children: [
            Icon(Icons.lock_open_outlined, size: 16, color: palette.accentText),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                'Private accounts showing',
                style: AppTypography.label.copyWith(
                  color: palette.ink,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            TextButton(
              key: const Key('hide-private-now'),
              onPressed: ref.read(investmentPrivacyProvider.notifier).lock,
              child: const Text('Hide now'),
            ),
          ],
        ),
      ),
    );
  }
}
