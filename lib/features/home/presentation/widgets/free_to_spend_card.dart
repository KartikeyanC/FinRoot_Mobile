import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/money/money_format.dart';
import '../../../../design/design.dart';
import '../../../accounts/application/account_settings.dart';
import '../../../accounts/domain/low_balance.dart';
import '../../application/free_to_spend_provider.dart';
import '../../domain/free_to_spend.dart';

/// Home "Free to spend", under the net worth card: the money in accounts less
/// card dues and the bills still due this month, with the sum spelled out on
/// one line. Accounts under their "Warn me below" amount get a red line each.
/// Draws nothing when there is no account that holds money.
class FreeToSpendCard extends ConsumerWidget {
  const FreeToSpendCard({super.key});

  /// Whether the card draws anything right now.
  static bool shows(WidgetRef ref) => ref.watch(freeToSpendProvider) != null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(freeToSpendProvider);
    if (f == null) return const SizedBox.shrink();
    return FreeToSpendView(
      figures: f,
      low: ref.watch(lowBalanceListProvider),
      onTap: () => context.push('/accounts'),
    );
  }
}

/// The card itself, from plain figures (tested on its own).
class FreeToSpendView extends StatelessWidget {
  const FreeToSpendView({
    super.key,
    required this.figures,
    this.low = const [],
    this.onTap,
  });

  final FreeToSpend figures;
  final List<LowBalance> low;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final red = context.finance.expense;
    final negative = figures.free < 0;
    return AppCard(
      key: const ValueKey('free-to-spend'),
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Eyebrow('Free to spend'),
          const SizedBox(height: AppSpacing.sm),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              MoneyFormat.money(figures.free),
              key: const ValueKey('free-to-spend-figure'),
              maxLines: 1,
              style: AppTypography.display.copyWith(
                color: negative ? red : palette.ink,
                fontSize: 26,
                height: 32 / 26,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            freeToSpendCaption(figures),
            key: const ValueKey('free-to-spend-caption'),
            style: AppTypography.label.copyWith(
              color: palette.muted,
              fontWeight: FontWeight.w500,
            ),
          ),
          for (final l in low) ...[
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Icon(Icons.warning_amber_rounded, size: 16, color: red),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    '${l.name} · Below ${MoneyFormat.compact(l.threshold)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label.copyWith(
                      color: red,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
