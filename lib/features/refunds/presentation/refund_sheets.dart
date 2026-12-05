import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money_format.dart';
import '../../../core/time/relative_time.dart';
import '../../../design/design.dart';
import '../../accounts/presentation/wealth_kit.dart' show SlimBar;
import '../../transactions/domain/transaction.dart';
import '../application/refunds_providers.dart';
import '../data/refunds_gateway.dart';
import '../domain/refunds.dart';
import 'refund_match_sheet.dart';

/// R5 Refund Center sheets (Fold-parity #49, #50), the twins of the web's
/// RefundDialogs.tsx:
///   [showRefundClaimSheet]  "Will be paid back" on an expense.
///   [showRefundMatchSheet]  match money that came in to an expense, from
///                           either side (refund_match_sheet.dart).

String refundMoney(double v) => MoneyFormat.money(v);

/// A row's label: the note as typed, else its category.
String refundLabel(RefundTxn? t) {
  if (t == null) return 'Expense';
  final n = TxnNote.parse(t.description).text;
  if (n.isNotEmpty) return n;
  final c = t.category?.trim() ?? '';
  if (c.isNotEmpty) return c;
  return t.type == 'income' ? 'Money in' : 'Expense';
}

/// The fields the Refund Center reads, from a local transaction.
RefundTxn refundTxnOf(TransactionEntity t) => RefundTxn(
  id: t.id,
  type: t.type.wire,
  amount: t.amount.amount.toDouble().abs(),
  occurredAt: t.occurredAt,
  description: t.description,
  category: t.category,
);

/// Buttons that sit side by side in a card: the theme's are full width.
const refundCompactButton = ButtonStyle(
  minimumSize: WidgetStatePropertyAll(Size(0, 48)),
);

/// "1,500.50" → 1500.5; null when it isn't a number.
double? parseRefundAmount(String s) =>
    double.tryParse(s.trim().replaceAll(RegExp(r'[,\s₹]'), ''));

/// Runs a change and says how it went. True when it worked.
Future<bool> runRefundChange(
  BuildContext context,
  Future<void> Function() change, {
  required String done,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await change();
    messenger.showSnackBar(SnackBar(content: Text(done)));
    return true;
  } on RefundsMissing {
    messenger.showSnackBar(
      const SnackBar(content: Text(kRefundsMissingMessage)),
    );
  } on Failure catch (f) {
    messenger.showSnackBar(SnackBar(content: Text(f.message)));
  }
  return false;
}

/// A thin green bar: how much has come back.
class RefundProgressBar extends StatelessWidget {
  const RefundProgressBar({
    super.key,
    required this.received,
    required this.expected,
  });

  final double received;
  final double expected;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Paid back so far',
    value: expected > 0 ? '${(received / expected * 100).round()}%' : '0%',
    child: Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: SlimBar(
        value: expected > 0 ? received / expected : 0,
        color: context.finance.income,
        height: 6,
      ),
    ),
  );
}

// ------------------------------------------------------------ claim sheet

Future<void> showRefundClaimSheet(
  BuildContext context, {
  required RefundTxn expense,
  RefundClaim? claim,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ClaimSheet(expense: expense, claim: claim),
);

class _ClaimSheet extends ConsumerStatefulWidget {
  const _ClaimSheet({required this.expense, this.claim});
  final RefundTxn expense;
  final RefundClaim? claim;

  @override
  ConsumerState<_ClaimSheet> createState() => _ClaimSheetState();
}

class _ClaimSheetState extends ConsumerState<_ClaimSheet> {
  late final _amount = TextEditingController(
    text: (widget.claim?.expectedAmount ?? widget.expense.amount.abs())
        .toStringAsFixed(2),
  );
  late final _person = TextEditingController(text: widget.claim?.person ?? '');
  late final _group = TextEditingController(
    text: widget.claim?.groupName ?? '',
  );
  late final _note = TextEditingController(text: widget.claim?.note ?? '');
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _amount.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _amount.dispose();
    _person.dispose();
    _group.dispose();
    _note.dispose();
    super.dispose();
  }

  double get _max => widget.expense.amount.abs();

  Future<void> _save() async {
    final v = parseRefundAmount(_amount.text);
    if (v == null || v <= 0 || v > _max) return;
    setState(() => _busy = true);
    final ok = await runRefundChange(
      context,
      () => ref
          .read(refundsControllerProvider)
          .saveClaim(
            id: widget.claim?.id,
            expenseId: widget.expense.id,
            expectedAmount: v,
            person: _person.text,
            groupName: _group.text,
            note: _note.text,
          ),
      done: widget.claim == null ? 'Marked as will be paid back' : 'Saved',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop();
  }

  Future<void> _stop() async {
    final claim = widget.claim;
    if (claim == null) return;
    setState(() => _busy = true);
    final ok = await runRefundChange(
      context,
      () => ref.read(refundsControllerProvider).deleteClaim(claim.id),
      done: 'No longer expecting money back',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final data = ref.watch(refundsProvider).value;
    final claims = data?.claims ?? const <RefundClaim>[];
    final links = data?.links ?? const <RefundLink>[];
    final claim = widget.claim;
    final progress = claim == null ? null : claimProgress(claim, links);
    final people = <String>{
      for (final c in claims)
        if ((c.person?.trim() ?? '').isNotEmpty) c.person!.trim(),
    }.take(6).toList();
    final groups = groupNames(claims).take(6).toList();
    final v = parseRefundAmount(_amount.text);
    final tooMuch = v != null && v > _max;
    final e = widget.expense;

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
              claim == null ? 'Will be paid back' : 'Paid back',
              style: AppTypography.title.copyWith(color: palette.ink),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${refundLabel(e)} · ${refundMoney(_max)} · '
              '${RelativeTime.dayLabel(e.occurredAt)}. Spending counts only '
              "what you don't get back.",
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
            if (progress != null) ...[
              const SizedBox(height: AppSpacing.md),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Back so far',
                            style: AppTypography.caption.copyWith(
                              color: palette.muted,
                            ),
                          ),
                        ),
                        Text(
                          '${refundMoney(progress.received)} of '
                          '${refundMoney(progress.expected)}',
                          style: AppTypography.bodyStrong.copyWith(
                            color: palette.ink,
                          ),
                        ),
                      ],
                    ),
                    RefundProgressBar(
                      received: progress.received,
                      expected: progress.expected,
                    ),
                    if (!claim!.isClosed && progress.pending > 0) ...[
                      const SizedBox(height: AppSpacing.sm),
                      OutlinedButton(
                        onPressed: () {
                          final nav = Navigator.of(context);
                          final outer = nav.context;
                          nav.pop();
                          showRefundMatchSheet(
                            outer,
                            RefundMatchSide.claim(claim, e),
                          );
                        },
                        child: const Text('Match a payment that came in'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.lg),
            TextField(
              key: const Key('refund-amount'),
              controller: _amount,
              autofocus: claim == null,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'How much will come back',
                prefixText: '₹ ',
                errorText: tooMuch
                    ? 'At most ${refundMoney(_max)}, the expense itself.'
                    : null,
                helperText: tooMuch
                    ? null
                    : 'Your own share stays in spending.',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('refund-person'),
              controller: _person,
              maxLength: 80,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'From whom (optional)',
                hintText: 'A friend, a shop, your employer',
                counterText: '',
              ),
            ),
            _Suggestions(values: people, onPick: (s) => _person.text = s),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('refund-group'),
              controller: _group,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Refund group (optional)',
                hintText: 'Goa trip, Flat for March',
                helperText: 'Keeps the expenses of one trip or plan together.',
                counterText: '',
              ),
            ),
            _Suggestions(values: groups, onPick: (s) => _group.text = s),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('refund-note'),
              controller: _note,
              maxLength: 500,
              decoration: const InputDecoration(
                labelText: 'Note (optional)',
                counterText: '',
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy || v == null || v <= 0 || tooMuch
                        ? null
                        : _save,
                    child: const Text('Save'),
                  ),
                ),
              ],
            ),
            if (claim != null) ...[
              const SizedBox(height: AppSpacing.sm),
              TextButton(
                onPressed: _busy ? null : _stop,
                style: TextButton.styleFrom(
                  foregroundColor: context.finance.danger,
                ),
                child: const Text('Stop expecting it'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Suggestions extends StatelessWidget {
  const _Suggestions({required this.values, required this.onPick});
  final List<String> values;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    if (values.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Wrap(
        spacing: AppSpacing.xs,
        runSpacing: AppSpacing.xs,
        children: [
          for (final v in values)
            ActionChip(label: Text(v), onPressed: () => onPick(v)),
        ],
      ),
    );
  }
}
