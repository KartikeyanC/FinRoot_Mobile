import 'package:flutter/material.dart';

import '../../../design/design.dart';
import '../../billing/domain/billing.dart' show kBillingSupportEmail;

/// Settings → Your data (R1 spec §7): where the money data lives, what
/// FinRoot reads and never does, how to take it with you or leave. Plain and
/// true — no claims FinRoot can't back. The web has the same words at
/// /your-data.
class YourDataScreen extends StatelessWidget {
  const YourDataScreen({super.key});

  static const sections = <(String, IconData, List<String>)>[
    (
      'Where it lives',
      Icons.storage_outlined,
      [
        "Your workspace's data is stored in FinRoot's Supabase database "
            '(Postgres).',
        'Row-level security protects it: only members of your workspace can '
            "read it, and viewers can't change it.",
      ],
    ),
    (
      'What FinRoot reads',
      Icons.visibility_outlined,
      [
        'Only what you type, import, scan or share.',
        'The phone reads a bank SMS only when you share it to FinRoot, or if '
            'you installed the separate auto-detect app.',
        "Bill scans are sent to Google's Gemini to read the bill, and are not "
            'kept by FinRoot beyond the expense you save.',
      ],
    ),
    (
      'What FinRoot never does',
      Icons.block_outlined,
      [
        'Sell your data.',
        'Show ads.',
        'Track you with analytics scripts. Figures for the team come from '
            'dates on records, never amounts.',
      ],
    ),
    (
      'Take it with you',
      Icons.download_outlined,
      [
        'On the phone: export to CSV (More → Export), and back up to Google '
            'Drive (More → Sync & backup).',
        'On the web: export to CSV, Excel, PDF or a full JSON copy.',
      ],
    ),
    (
      'Leave',
      Icons.logout_outlined,
      [
        'On the web: Settings → Delete your account. The request can be '
            'cancelled for 30 days.',
      ],
    ),
    (
      'Screen curtains, not encryption',
      Icons.lock_outline_rounded,
      [
        'App lock and Hide income stop someone looking at this phone. They '
            "don't encrypt your data.",
      ],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return AppPage(
      title: 'Your data',
      subtitle: 'Where your money data lives and how to take it with you',
      padBody: false,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          0,
          AppSpacing.screenGutter,
          AppSpacing.huge,
        ),
        children: [
          for (final (title, icon, points) in sections) ...[
            const SizedBox(height: AppSpacing.sm),
            AppCard(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconTile(icon: icon),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Text(
                          title,
                          style: AppTypography.bodyStrong.copyWith(
                            color: palette.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.md),
                  for (final p in points)
                    Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                      child: Text(
                        p,
                        style: AppTypography.body.copyWith(color: palette.ink),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          Text(
            'Questions? Write to $kBillingSupportEmail.',
            key: const ValueKey('your-data-contact'),
            style: AppTypography.caption.copyWith(color: palette.muted),
          ),
        ],
      ),
    );
  }
}
