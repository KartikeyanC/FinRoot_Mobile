import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../../../core/time/relative_time.dart';
import '../../../design/design.dart';
import '../../split/presentation/split_state_views.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/refunds_providers.dart';
import '../data/refunds_gateway.dart';
import '../domain/refunds.dart';
import 'refund_match_sheet.dart';
import 'refund_sheets.dart';

/// R5 (0.1.48), Fold-parity #49 and #50: the Refund Center (web Refunds.tsx).
/// Every expense you expect money back for, what has come back, and refund
/// groups with what is settled, still to come, and any surplus. Online-only,
/// like Who owes what.
class RefundsScreen extends ConsumerWidget {
  const RefundsScreen({super.key});

  static const route = '/refunds';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(isOnlineProvider);
    final refunds = ref.watch(refundsProvider);
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? true;

    Widget body;
    if (!online && !refunds.hasValue) {
      body = const OnlineOnlyView(feature: 'Refunds');
    } else {
      body = refunds.when(
        loading: () => const LoadingView(),
        error: (e, _) => e is RefundsMissing
            ? const EmptyView(
                icon: Icons.construction_outlined,
                title: "Refunds aren't switched on yet",
                message: kRefundsMissingMessage,
              )
            : ErrorView(e, onRetry: () => ref.invalidate(refundsProvider)),
        data: (d) => _RefundsBody(
          data: d,
          canWrite: canWrite && online,
          offline: !online,
        ),
      );
    }

    return AppPage(
      title: 'Refunds',
      subtitle: 'Money you expect back',
      padBody: false,
      body: RefreshIndicator(
        onRefresh: () async => ref.invalidate(refundsProvider),
        child: body,
      ),
    );
  }
}

class _RefundsBody extends ConsumerStatefulWidget {
  const _RefundsBody({
    required this.data,
    required this.canWrite,
    required this.offline,
  });

  final RefundsData data;
  final bool canWrite;
  final bool offline;

  @override
  ConsumerState<_RefundsBody> createState() => _RefundsBodyState();
}

class _RefundsBodyState extends ConsumerState<_RefundsBody> {
  bool _settled = false;
  String? _group;

  @override
  Widget build(BuildContext context) {
    final claims = widget.data.claims;
    final links = widget.data.links;
    final byId =
        ref.watch(refundTxnsProvider).value?.byId ??
        const <String, RefundTxn>{};
    final finance = context.finance;

    const pad = EdgeInsets.fromLTRB(
      AppSpacing.screenGutter,
      AppSpacing.xs,
      AppSpacing.screenGutter,
      96,
    );
    if (claims.isEmpty) {
      return ListView(
        padding: pad,
        children: const [
          CardEmpty(
            icon: Icons.undo_rounded,
            title: 'Nothing to get back yet',
            message:
                'Open any expense and choose “Will be paid back”. When the '
                'money comes in, match it to the expense and it stops '
                'counting as spending.',
          ),
        ],
      );
    }

    final total = pendingTotal(claims, links);
    var backPaise = 0;
    for (final l in links) {
      backPaise += (l.amount * 100).round();
    }
    final settledCount = claims
        .where((c) => claimProgress(c, links).settled)
        .length;
    final groups = groupSummaries(claims, links);
    final shown = _group == null
        ? claims
        : [
            for (final c in claims)
              if ((c.groupName ?? '').trim() == _group) c,
          ];
    final open = [
      for (final c in shown)
        if (!claimProgress(c, links).settled) c,
    ];
    final settled = [
      for (final c in shown)
        if (claimProgress(c, links).settled) c,
    ];

    return ListView(
      padding: pad,
      children: [
        if (widget.offline)
          const Padding(
            padding: EdgeInsets.only(bottom: AppSpacing.sm),
            child: InlineNote(
              "You're offline — matching needs a connection.",
              warning: true,
              icon: Icons.cloud_off_outlined,
            ),
          ),
        StatStrip([
          Stat(refundMoney(total.amount), 'Still to come'),
          Stat(refundMoney(backPaise / 100), 'Came back', color: finance.income),
          Stat('$settledCount of ${claims.length}', 'Settled'),
        ]),
        if (groups.isNotEmpty) ...[
          SectionHeader(
            'Refund groups',
            action: _group == null
                ? null
                : TextButton(
                    onPressed: () => setState(() => _group = null),
                    child: const Text('Show all'),
                  ),
          ),
          for (final g in groups)
            _GroupCard(
              g: g,
              on: _group == g.name,
              onTap: () =>
                  setState(() => _group = _group == g.name ? null : g.name),
            ),
        ],
        const SizedBox(height: AppSpacing.md),
        FilterPills<bool>(
          options: [
            FilterPill(false, 'Waiting (${open.length})'),
            FilterPill(true, 'Settled (${settled.length})'),
          ],
          selected: _settled,
          onSelected: (v) => setState(() => _settled = v),
        ),
        const SizedBox(height: AppSpacing.sm),
        if (!_settled && open.isEmpty)
          const CardEmpty(
            icon: Icons.check_circle_outline,
            title: 'Everything here has come back',
          )
        else if (_settled && settled.isEmpty)
          const CardEmpty(icon: Icons.history_rounded, title: 'Nothing settled yet')
        else
          for (final c in _settled ? settled : open)
            _ClaimCard(
              claim: c,
              expense: byId[c.expenseId],
              links: links,
              canWrite: widget.canWrite,
            ),
      ],
    );
  }
}

class _GroupCard extends StatelessWidget {
  const _GroupCard({required this.g, required this.on, required this.onTap});

  final RefundGroupSummary g;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    Widget figure(String label, double v) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: AppTypography.caption.copyWith(color: palette.muted),
          ),
          Text(
            refundMoney(v),
            style: AppTypography.bodyStrong.copyWith(color: palette.ink),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Semantics(
        selected: on,
        button: true,
        child: AppCard(
          onTap: onTap,
          color: on ? palette.tint : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      g.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(
                        color: palette.ink,
                      ),
                    ),
                  ),
                  Text(
                    '${g.settled} of ${g.claims} settled',
                    style: AppTypography.caption.copyWith(color: palette.muted),
                  ),
                ],
              ),
              RefundProgressBar(received: g.received, expected: g.expected),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  figure('Back', g.received),
                  figure('To come', g.pending),
                  figure('Surplus', g.surplus),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ClaimCard extends ConsumerWidget {
  const _ClaimCard({
    required this.claim,
    required this.expense,
    required this.links,
    required this.canWrite,
  });

  final RefundClaim claim;
  final RefundTxn? expense;
  final List<RefundLink> links;
  final bool canWrite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final finance = context.finance;
    final c = claim;
    final e = expense;
    final p = claimProgress(c, links);
    final meta = [
      if (e != null) RelativeTime.dayLabel(e.occurredAt),
      if (e != null) 'spent ${refundMoney(e.amount)}',
      if (c.person != null) c.person!,
      if (c.groupName != null) c.groupName!,
      if (c.isClosed) 'marked done',
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        refundLabel(e),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.bodyStrong.copyWith(
                          color: palette.ink,
                        ),
                      ),
                      if (meta.isNotEmpty)
                        Text(
                          meta,
                          style: AppTypography.caption.copyWith(
                            color: palette.muted,
                          ),
                        ),
                      if (c.note != null)
                        Text(
                          c.note!,
                          style: AppTypography.caption.copyWith(
                            color: palette.muted,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${refundMoney(p.received)} of ${refundMoney(p.expected)}',
                      style: AppTypography.bodyStrong.copyWith(
                        color: palette.ink,
                      ),
                    ),
                    if (p.surplus > 0)
                      Text(
                        '+${refundMoney(p.surplus)} more than expected',
                        style: AppTypography.caption.copyWith(
                          color: finance.income,
                        ),
                      ),
                    if (!p.settled)
                      Text(
                        '${refundMoney(p.pending)} to come',
                        style: AppTypography.caption.copyWith(
                          color: palette.muted,
                        ),
                      ),
                  ],
                ),
              ],
            ),
            RefundProgressBar(received: p.received, expected: p.expected),
            if (canWrite) ...[
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  if (!p.settled)
                    FilledButton.tonalIcon(
                      style: refundCompactButton,
                      onPressed: e == null
                          ? null
                          : () => showRefundMatchSheet(
                              context,
                              RefundMatchSide.claim(c, e),
                            ),
                      icon: const Icon(Icons.undo_rounded, size: 18),
                      label: const Text('Match a payment'),
                    ),
                  OutlinedButton(
                    style: refundCompactButton,
                    onPressed: e == null
                        ? null
                        : () => showRefundClaimSheet(
                            context,
                            expense: e,
                            claim: c,
                          ),
                    child: const Text('Edit'),
                  ),
                  if (!p.settled)
                    TextButton.icon(
                      onPressed: () => runRefundChange(
                        context,
                        () => ref
                            .read(refundsControllerProvider)
                            .closeClaim(c.id, closed: true),
                        done: 'Marked done',
                      ),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: const Text('Done, nothing more is coming'),
                    ),
                  if (c.isClosed)
                    TextButton.icon(
                      onPressed: () => runRefundChange(
                        context,
                        () => ref
                            .read(refundsControllerProvider)
                            .closeClaim(c.id, closed: false),
                        done: 'Reopened',
                      ),
                      icon: const Icon(Icons.replay_rounded, size: 18),
                      label: const Text('Reopen'),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
