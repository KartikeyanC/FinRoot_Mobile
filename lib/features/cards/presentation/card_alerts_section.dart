import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../application/card_alerts_providers.dart';
import '../data/card_alerts_gateway.dart';
import '../domain/card_alerts.dart';
import '../domain/card_cycle.dart';
import 'card_alerts_sheet.dart';

/// R5 (0.1.48) on the Cards screen: the "Card alerts by email" card, shown
/// only when email-ingest's ping names a domain and the person may set it
/// up (owners and admins). Nothing at all otherwise.
class CardAlertsEntry extends ConsumerWidget {
  const CardAlertsEntry({super.key, this.gapAbove = false});

  /// Space above it (when it follows the "No credit cards yet" card).
  final bool gapAbove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final domain = ref.watch(cardAlertsDomainProvider).value;
    final canSetUp = ref.watch(cardAlertsCanSetUpProvider);
    if (domain == null || !canSetUp) return const SizedBox.shrink();
    final routes = ref.watch(cardAlertRoutesProvider);
    // Ping on, tables not there yet: still off.
    if (!routes.hasValue && routes.error is CardMailMissing) {
      return const SizedBox.shrink();
    }

    final palette = context.palette;
    final list = routes.value;
    final route = list == null ? null : currentRoute(list);
    final step = list == null
        ? null
        : cardAlertStep(
            hasRoute: route != null,
            forwardCode: route?.forwardCode,
            lastMailAt: route?.lastMailAt,
          );
    final last = cardAlertsLastMail(route?.lastMailAt);
    final status = switch (step) {
      CardAlertStep.working =>
        last == null ? 'Working' : 'Working · last mail $last',
      CardAlertStep.confirm ||
      CardAlertStep.code => 'Almost there · finish setting up in Gmail',
      _ => 'Spends and statements from your bank mails',
    };
    final connect = step == null || step == CardAlertStep.address;
    void open() => openCardAlerts(context);

    return Padding(
      padding: EdgeInsets.only(
        top: gapAbove ? AppSpacing.md : 0,
        bottom: AppSpacing.md,
      ),
      child: AppCard(
        key: const ValueKey('card-alerts-entry'),
        onTap: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const IconTile(icon: Icons.forward_to_inbox_outlined),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Card alerts by email',
                        style: AppTypography.bodyStrong.copyWith(
                          color: palette.ink,
                        ),
                      ),
                      Text(
                        status,
                        style: AppTypography.caption.copyWith(
                          color: step == CardAlertStep.working
                              ? context.finance.success
                              : palette.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!connect)
                  Icon(Icons.chevron_right_rounded, color: palette.faint),
              ],
            ),
            if (connect) ...[
              const SizedBox(height: AppSpacing.md),
              FilledButton.tonal(
                key: const ValueKey('card-alerts-connect'),
                onPressed: open,
                child: const Text('Connect card alerts'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// "Statements": the newest statement of each card that arrived by mail,
/// soonest due first, with "New" on the unseen ones. Hidden while card
/// alerts are off, before the migration and when the read fails.
class CardStatementsSection extends ConsumerWidget {
  const CardStatementsSection({super.key, required this.thisYear});

  final int thisYear;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = ref.watch(cardStatementsProvider).value;
    if (rows == null || rows.isEmpty) return const SizedBox.shrink();
    final canWrite = ref.watch(cardAlertsCanSetUpProvider);
    final (:latest, :unseen) = latestStatements(rows);
    final unseenIds = [
      for (final s in rows)
        if (s.seenAt == null) s.id,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          'Statements',
          trailing: canWrite && unseen > 0
              ? TextButton(
                  key: const ValueKey('statements-mark-seen'),
                  onPressed: () => runCardAlertsChange(
                    context,
                    () => ref
                        .read(cardAlertsControllerProvider)
                        .markSeen(unseenIds),
                    done: 'Marked as seen',
                  ),
                  child: const Text('Mark all as seen'),
                )
              : null,
        ),
        for (final s in latest) _StatementRow(statement: s, thisYear: thisYear),
      ],
    );
  }
}

class _StatementRow extends StatelessWidget {
  const _StatementRow({required this.statement, required this.thisYear});

  final CardStatement statement;
  final int thisYear;

  String _day(String ymd) {
    try {
      return shortDay(ymd, thisYear: thisYear);
    } on Object {
      return ymd;
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final s = statement;
    String money(double v) => MoneyFormat.money(v, currency: s.currency);
    final parts = [
      'Due ${_day(s.dueDate)}',
      if (s.minimumDue != null) 'minimum ${money(s.minimumDue!)}',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ListRow(
        key: ValueKey('statement-${s.id}'),
        leading: const IconTile(icon: Icons.receipt_long_outlined),
        title: statementCardLabel(s.issuer, s.cardLast4),
        subtitle: parts.join(' · '),
        trailing: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              money(s.totalDue),
              style: AppTypography.bodyStrong.copyWith(color: palette.ink),
            ),
            if (s.seenAt == null) ...[
              const SizedBox(height: 2),
              StatusPill(
                'New',
                background: palette.tint,
                foreground: palette.accentText,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
