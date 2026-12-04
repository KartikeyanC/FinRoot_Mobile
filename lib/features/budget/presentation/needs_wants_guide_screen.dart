import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/design.dart';
import '../data/custom_budgets.dart';
import '../domain/needs_wants_guide.dart';

const _hints = {
  'Needs':
      'You could not skip it this month: food at home, rent, medicine, getting '
      'to work, bills you owe.',
  'Play':
      'Life goes on without it: eating out, trips, gadgets, streaming, '
      'celebrations.',
  'Education': 'Learning has a budget of its own.',
  'Giving': 'So does money you give away.',
};

/// The reference list: what is usually a need, and what is usually a want. The
/// same words as the web's `NeedsWantsGuide`.
class NeedsWantsGuideScreen extends ConsumerWidget {
  const NeedsWantsGuideScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final muted = AppTypography.body.copyWith(color: palette.muted);
    return AppPage(
      title: 'Need or want?',
      padBody: false,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          AppSpacing.xs,
          AppSpacing.screenGutter,
          AppSpacing.huge,
        ),
        children: [
          Text(
            'A guide to choose by. It changes nothing on its own, and your '
            'household may see some of these differently.',
            style: muted,
          ),
          for (final MapEntry(key: bucket, value: groups)
              in kNeedsWantsGuide.entries) ...[
            SectionTitle(ref.bucketName(bucket)),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(_hints[bucket] ?? '', style: muted),
                  for (final e in groups.entries) ...[
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      e.key,
                      style: AppTypography.bodyStrong.copyWith(
                        color: palette.ink,
                      ),
                    ),
                    Text(e.value.join(', '), style: muted),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
