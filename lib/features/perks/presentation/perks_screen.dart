import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../design/design.dart';
import '../../bank_sync/application/bank_sync_providers.dart';
import '../../billing/presentation/billing_screen.dart';
import '../../plans/domain/plan_limits.dart';
import '../data/perks_gateway.dart';
import '../domain/perks.dart';

/// R8 (0.1.51), Fold parity #62: Perks (web Perks.tsx). What a paid plan
/// unlocks, the limits of the plan in force, and offers the Product Owner
/// adds in the console.
class PerksScreen extends ConsumerWidget {
  const PerksScreen({super.key});

  static const route = '/perks';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perks = ref.watch(perksProvider);
    // Bank sync limits (R9) only once Bank sync is switched on; the refund
    // promise is shown on the Bank sync screen, not as a limit.
    final bankSyncOn = ref.watch(bankSyncAvailableProvider).value == true;
    final palette = context.palette;
    final now = DateTime.now();
    final today =
        '${now.year.toString().padLeft(4, '0')}-'
        '${now.month.toString().padLeft(2, '0')}-'
        '${now.day.toString().padLeft(2, '0')}';

    return AppPage(
      title: 'Perks',
      subtitle: 'What your plan includes',
      padBody: false,
      body: perks.when(
        loading: () => const LoadingView(),
        error: (e, st) => ErrorView(
          e,
          stackTrace: st,
          onRetry: () => ref.invalidate(perksProvider),
        ),
        data: (d) {
          final offers = liveOffers(d.offers, today);
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(perksProvider),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenGutter,
                AppSpacing.sm,
                AppSpacing.screenGutter,
                AppSpacing.huge,
              ),
              children: [
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        d.paid
                            ? 'You are on ${d.planName ?? 'a paid plan'}'
                            : 'You are on the free plan',
                        style: AppTypography.section.copyWith(color: palette.ink),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        d.paid
                            ? 'Thank you for paying for FinRoot. These are yours.'
                            : 'A paid plan unlocks the things below.',
                        style: AppTypography.body.copyWith(color: palette.muted),
                      ),
                      if (d.limits.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        for (final k in PlanLimitKey.values)
                          if (k != PlanLimitKey.syncRefundDays &&
                              (bankSyncOn ||
                                  (k != PlanLimitKey.aaConnections &&
                                      k != PlanLimitKey.aaRefreshesDaily)))
                            Padding(
                              padding: const EdgeInsets.only(top: AppSpacing.xs),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      k.label,
                                      style: AppTypography.body.copyWith(color: palette.ink),
                                    ),
                                  ),
                                  Text(
                                    limitText(d.limits[k] ?? 0),
                                    style: AppTypography.bodyStrong.copyWith(
                                      color: palette.ink,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                      ],
                      if (!d.paid) ...[
                        const SizedBox(height: AppSpacing.md),
                        FilledButton(
                          onPressed: () => context.push(BillingScreen.route),
                          child: const Text('See plans'),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Included with a paid plan',
                  style: AppTypography.label.copyWith(color: palette.muted),
                ),
                const SizedBox(height: AppSpacing.sm),
                AppCard(
                  child: Column(
                    children: [
                      for (final (title, body) in kPaidFeatures)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(
                            d.paid ? Icons.check_circle : Icons.lock_outline,
                            color: d.paid ? palette.accent : palette.muted,
                          ),
                          title: Text(title),
                          subtitle: Text(body),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                Text(
                  'Offers',
                  style: AppTypography.label.copyWith(color: palette.muted),
                ),
                const SizedBox(height: AppSpacing.sm),
                if (offers.isEmpty)
                  AppCard(
                    child: Text(
                      'No offers right now. New ones show up here.',
                      style: AppTypography.body.copyWith(color: palette.muted),
                    ),
                  )
                else
                  for (final o in offers)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: _OfferCard(offer: o, unlocked: d.paid),
                    ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.offer, required this.unlocked});

  final PerkOffer offer;
  final bool unlocked;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final o = offer;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(o.title, style: AppTypography.bodyStrong.copyWith(color: palette.ink)),
          if (o.body.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(o.body, style: AppTypography.body.copyWith(color: palette.muted)),
          ],
          if (o.until.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Until ${o.until}',
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
          ],
          if (!unlocked && o.code.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'The code is for paid plans.',
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
          ],
          if ((unlocked && o.code.isNotEmpty) || o.url.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                if (unlocked && o.code.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      await Clipboard.setData(ClipboardData(text: o.code));
                      messenger.showSnackBar(
                        const SnackBar(content: Text('Code copied')),
                      );
                    },
                    icon: const Icon(Icons.copy_outlined, size: 18),
                    label: Text(o.code),
                  ),
                if (o.url.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => launchUrl(
                      Uri.parse(o.url),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Open offer'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
