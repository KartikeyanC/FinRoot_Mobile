import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/time/relative_time.dart';
import '../../../design/design.dart';
import '../application/refunds_providers.dart';
import '../domain/refunds.dart';
import 'refund_sheets.dart';

// R5 Refund Center (Fold-parity #49, #50): the match sheet, the twin of
// the web's MatchDialog in RefundDialogs.tsx. Split from refund_sheets.dart
// to keep each file under the 30 kB limit.

/// Which side the match starts from: an expense's claim, or a payment.
class RefundMatchSide {
  const RefundMatchSide.claim(RefundClaim this.claim, RefundTxn this.expense)
    : repayment = null;
  const RefundMatchSide.repayment(RefundTxn this.repayment)
    : claim = null,
      expense = null;

  final RefundClaim? claim;
  final RefundTxn? expense;
  final RefundTxn? repayment;

  bool get fromClaim => claim != null;
}

Future<void> showRefundMatchSheet(BuildContext context, RefundMatchSide side) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MatchSheet(side: side),
    );

class _Choice {
  const _Choice(this.id, this.title, this.sub, this.offer);
  final String id;
  final String title;
  final String sub;
  final double offer;
}

class _MatchSheet extends ConsumerStatefulWidget {
  const _MatchSheet({required this.side});
  final RefundMatchSide side;

  @override
  ConsumerState<_MatchSheet> createState() => _MatchSheetState();
}

class _MatchSheetState extends ConsumerState<_MatchSheet> {
  final _amount = TextEditingController();
  String? _picked;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  ({List<_Choice> likely, List<_Choice> other}) _choices(
    List<RefundClaim> claims,
    List<RefundLink> links,
    Map<String, RefundTxn> byId,
    List<RefundTxn> incomes,
  ) {
    final side = widget.side;
    if (side.fromClaim) {
      final claim = side.claim!;
      final expense = side.expense!;
      final likely = suggestRepayments(claim, expense, incomes, links);
      final likelyIds = {for (final r in likely) r.id};
      final start = expense.occurredAt.subtract(const Duration(days: 1));
      final end = expense.occurredAt.add(
        const Duration(days: suggestWindowDays),
      );
      final other = [
        for (final r in incomes)
          if (!likelyIds.contains(r.id) &&
              !r.occurredAt.isBefore(start) &&
              !r.occurredAt.isAfter(end) &&
              defaultLinkAmount(claim, expense, r, links) > 0 &&
              !links.any((l) => l.claimId == claim.id && l.refundTxId == r.id))
            r,
      ];
      _Choice toChoice(RefundTxn r) {
        final left = repaymentLeft(r, links);
        return _Choice(
          r.id,
          refundLabel(r),
          '${RelativeTime.dayLabel(r.occurredAt)} · ${refundMoney(r.amount)} '
          'came in${left < r.amount ? ' · ${refundMoney(left)} left' : ''}',
          defaultLinkAmount(claim, expense, r, links),
        );
      }

      return (
        likely: [for (final r in likely) toChoice(r)],
        other: [for (final r in other.take(40)) toChoice(r)],
      );
    }
    final repayment = side.repayment!;
    final expenses = <String, RefundTxn>{
      for (final c in claims)
        if (byId[c.expenseId] != null) c.expenseId: byId[c.expenseId]!,
    };
    final likely = suggestClaims(repayment, claims, expenses, links);
    final likelyIds = {for (final c in likely) c.id};
    final other = [
      for (final c in claims)
        if (!c.isClosed &&
            !likelyIds.contains(c.id) &&
            expenses[c.expenseId] != null &&
            !links.any(
              (l) => l.claimId == c.id && l.refundTxId == repayment.id,
            ) &&
            defaultLinkAmount(c, expenses[c.expenseId]!, repayment, links) > 0)
          c,
    ];
    _Choice toChoice(RefundClaim c) {
      final e = expenses[c.expenseId]!;
      final p = claimProgress(c, links);
      return _Choice(
        c.id,
        '${refundLabel(e)}${c.person != null ? ' · ${c.person}' : ''}',
        '${RelativeTime.dayLabel(e.occurredAt)} · '
            '${refundMoney(p.pending)} still to come'
            '${c.groupName != null ? ' · ${c.groupName}' : ''}',
        defaultLinkAmount(c, e, repayment, links),
      );
    }

    return (
      likely: [for (final c in likely) toChoice(c)],
      other: [for (final c in other.take(40)) toChoice(c)],
    );
  }

  double _cap(
    List<RefundClaim> claims,
    List<RefundLink> links,
    Map<String, RefundTxn> byId,
    List<RefundTxn> incomes,
  ) {
    final side = widget.side;
    final picked = _picked;
    if (picked == null) return 0;
    if (side.fromClaim) {
      final r = incomes.where((x) => x.id == picked).firstOrNull;
      if (r == null) return 0;
      final a = repaymentLeft(r, links);
      final b = expenseRoom(side.expense!, links);
      return a < b ? a : b;
    }
    final c = claims.where((x) => x.id == picked).firstOrNull;
    final e = c == null ? null : byId[c.expenseId];
    if (e == null) return 0;
    final a = repaymentLeft(side.repayment!, links);
    final b = expenseRoom(e, links);
    return a < b ? a : b;
  }

  Future<void> _match(List<RefundClaim> claims, double cap) async {
    final side = widget.side;
    final picked = _picked;
    final v = parseRefundAmount(_amount.text);
    if (picked == null || v == null || v <= 0 || v > cap + 0.0001) return;
    final claim = side.fromClaim
        ? side.claim
        : claims.where((c) => c.id == picked).firstOrNull;
    if (claim == null) return;
    final refundId = side.fromClaim ? picked : side.repayment!.id;
    setState(() => _busy = true);
    final ok = await runRefundChange(
      context,
      () => ref
          .read(refundsControllerProvider)
          .link(claim: claim, refundTxId: refundId, amount: v),
      done: '${refundMoney(v)} matched',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final side = widget.side;
    final data = ref.watch(refundsProvider).value;
    final txns = ref.watch(refundTxnsProvider);
    final claims = data?.claims ?? const <RefundClaim>[];
    final links = data?.links ?? const <RefundLink>[];
    final byId = txns.value?.byId ?? const <String, RefundTxn>{};
    final incomes = txns.value?.incomes ?? const <RefundTxn>[];
    final choices = _choices(claims, links, byId, incomes);
    final cap = _cap(claims, links, byId, incomes);
    final v = parseRefundAmount(_amount.text);
    final tooMuch = v != null && v > cap + 0.0001;
    final existing = side.fromClaim
        ? [
            for (final l in links)
              if (l.claimId == side.claim!.id) l,
          ]
        : [
            for (final l in links)
              if (l.refundTxId == side.repayment!.id) l,
          ];

    void pick(_Choice c) => setState(() {
      _picked = c.id;
      _amount.text = c.offer.toStringAsFixed(2);
    });

    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.xl,
        right: AppSpacing.xl,
        top: AppSpacing.lg,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xl,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              side.fromClaim
                  ? 'Match a payment to “${refundLabel(side.expense)}”'
                  : 'What did “${refundLabel(side.repayment)}” pay back?',
              style: AppTypography.title.copyWith(color: palette.ink),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              side.fromClaim
                  ? 'Pick the money that came in for it. It can be in parts, '
                        'and from any account.'
                  : 'Pick the expense this money was for. Part of it can go '
                        'to one expense and the rest to another.',
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
            if (existing.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              const Eyebrow('Already matched'),
              for (final l in existing)
                _ExistingLink(
                  link: l,
                  other: side.fromClaim
                      ? byId[l.refundTxId]
                      : byId[l.expenseId],
                  busy: _busy,
                  onUnlink: () async {
                    setState(() => _busy = true);
                    await runRefundChange(
                      context,
                      () => ref.read(refundsControllerProvider).unlink(l.id),
                      done: 'Unmatched',
                    );
                    if (mounted) setState(() => _busy = false);
                  },
                ),
            ],
            const SizedBox(height: AppSpacing.md),
            if (txns.isLoading && !txns.hasValue)
              const Padding(
                padding: EdgeInsets.all(AppSpacing.lg),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (choices.likely.isEmpty && choices.other.isEmpty)
              Text(
                side.fromClaim
                    ? 'No money came in between a day before this expense and '
                          '$suggestWindowDays days after it. Add the income '
                          'first, then match it.'
                    : 'No expense is waiting to be paid back. On an expense, '
                          'choose “Will be paid back” first.',
                style: AppTypography.body.copyWith(color: palette.muted),
              )
            else ...[
              _ChoiceList(
                title: 'Likely',
                items: choices.likely,
                picked: _picked,
                onPick: pick,
              ),
              _ChoiceList(
                title: 'Others',
                items: choices.other,
                picked: _picked,
                onPick: pick,
              ),
            ],
            if (_picked != null) ...[
              const SizedBox(height: AppSpacing.md),
              TextField(
                key: const Key('refund-link-amount'),
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Amount paid back',
                  prefixText: '₹ ',
                  helperText: tooMuch
                      ? null
                      : 'At most ${refundMoney(cap)}: what the payment has '
                            'left, within the expense.',
                  errorText: tooMuch
                      ? 'At most ${refundMoney(cap)}: what the payment has '
                            'left, within the expense.'
                      : null,
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: FilledButton.icon(
                    onPressed:
                        _busy ||
                            _picked == null ||
                            v == null ||
                            v <= 0 ||
                            tooMuch
                        ? null
                        : () => _match(claims, cap),
                    icon: const Icon(Icons.undo_rounded),
                    label: const Text('Match'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ExistingLink extends StatelessWidget {
  const _ExistingLink({
    required this.link,
    required this.other,
    required this.busy,
    required this.onUnlink,
  });

  final RefundLink link;
  final RefundTxn? other;
  final bool busy;
  final VoidCallback onUnlink;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final o = other;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        children: [
          Expanded(
            child: Text(
              o == null
                  ? 'A transaction'
                  : '${refundLabel(o)} · ${RelativeTime.dayLabel(o.occurredAt)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.body.copyWith(color: palette.ink),
            ),
          ),
          Text(
            refundMoney(link.amount),
            style: AppTypography.bodyStrong.copyWith(color: palette.ink),
          ),
          IconButton(
            tooltip: 'Unmatch',
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: busy ? null : onUnlink,
          ),
        ],
      ),
    );
  }
}

class _ChoiceList extends StatelessWidget {
  const _ChoiceList({
    required this.title,
    required this.items,
    required this.picked,
    required this.onPick,
  });

  final String title;
  final List<_Choice> items;
  final String? picked;
  final ValueChanged<_Choice> onPick;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            top: AppSpacing.sm,
            bottom: AppSpacing.xs,
          ),
          child: Eyebrow(title),
        ),
        for (final c in items)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.xs),
            child: Semantics(
              selected: picked == c.id,
              inMutuallyExclusiveGroup: true,
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => onPick(c),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: picked == c.id ? palette.accentText : palette.line,
                      width: picked == c.id ? 1.5 : 1,
                    ),
                    color: picked == c.id ? palette.tint : null,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyStrong.copyWith(
                                color: palette.ink,
                              ),
                            ),
                            Text(
                              c.sub,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.caption.copyWith(
                                color: palette.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Text(
                        refundMoney(c.offer),
                        style: AppTypography.caption.copyWith(
                          color: context.finance.income,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
