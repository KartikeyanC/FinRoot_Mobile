import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/error/failure.dart';
import '../../../design/design.dart';
import '../../../navigation/quick_add_entry.dart';
import '../../payment_capture/application/payment_capture_controller.dart';
import '../../payment_capture/domain/detected_payment.dart';
import '../../payment_capture/presentation/detected_payments_banner.dart';
import '../../payment_capture/presentation/detected_payments_screen.dart';
import '../../quick_add/application/quick_add_controller.dart';
import '../../quick_add/domain/quick_add_draft.dart';
import '../../transactions/domain/transaction.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/review_providers.dart';
import 'review_cards.dart';

/// To review (R3): what arrived on its own, waiting for one look. Imported
/// rows are already in the ledger (they count in totals) and need a Confirm,
/// an edit or a delete; payments noticed on this phone are not saved yet and
/// need a Confirm (saved with the guessed category), a Change (Quick Add) or
/// an Ignore.
class ReviewScreen extends ConsumerStatefulWidget {
  const ReviewScreen({super.key});

  static const route = '/review';

  @override
  ConsumerState<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends ConsumerState<ReviewScreen> {
  // Payments arrive while FinRoot is in the background.
  late final _lifecycle = AppLifecycleListener(
    onResume: () => ref.read(paymentCaptureProvider.notifier).refresh(),
  );

  /// Ids being confirmed or deleted: their buttons wait, and they are hidden
  /// the moment the action succeeds (before the cache says so).
  final _busy = <String>{};
  final _gone = <String>{};

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _run(
    List<String> ids,
    Future<void> Function() action, {
    String? done,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy.addAll(ids));
    try {
      await action();
      if (!mounted) return;
      setState(() => _gone.addAll(ids));
      if (done != null) {
        messenger.showSnackBar(SnackBar(content: Text(done)));
      }
    } on Failure catch (f) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            f is NetworkFailure
                ? 'Confirming needs a connection. Try again when you are online.'
                : f.message,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy.removeAll(ids));
    }
  }

  Future<void> _confirm(List<String> ids) => _run(
    ids,
    () => ref.read(reviewActionsProvider).confirm(ids),
    done: ids.length == 1 ? 'Confirmed' : '${ids.length} confirmed',
  );

  Future<void> _edit(TransactionEntity t) async {
    final saved = await openQuickAdd(
      context,
      kind: QuickAddKind.values.byName(t.type.name),
      editing: t,
    );
    // An edit is a check: the row leaves To review.
    if (saved == true && mounted) await _confirm([t.id]);
  }

  Future<void> _delete(TransactionEntity t, {required bool duplicate}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          duplicate ? 'Delete this copy?' : 'Delete this transaction?',
        ),
        content: Text(
          duplicate
              ? 'The other one stays in your ledger.'
              : 'It will be removed everywhere once the change syncs.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: AppButtonStyles.destructive,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(
      [t.id],
      () => ref.read(quickAddControllerProvider).deleteTransaction(t.id),
      done: 'Deleted',
    );
  }

  Future<void> _confirmDetected(DetectedPayment p) => _run([p.id], () async {
    final saved = await ref.read(reviewActionsProvider).saveDetected(p);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved.guessed
                ? 'Saved in ${saved.category}'
                : 'Saved in Other: tap it in Transactions to pick a category',
          ),
        ),
      );
    }
  });

  Future<void> _changeDetected(DetectedPayment p) =>
      addDetectedPayment(context, ref, p);

  Future<void> _ignoreDetected(DetectedPayment p) =>
      _run([p.id], () => ref.read(paymentCaptureProvider.notifier).resolve(p));

  @override
  Widget build(BuildContext context) {
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? true;
    final rowsAsync = ref.watch(needsReviewProvider);
    final rows = [
      for (final t in rowsAsync.value ?? const <TransactionEntity>[])
        if (!_gone.contains(t.id)) t,
    ];
    final dupes = ref.watch(reviewDuplicatesProvider);
    final capture = ref.watch(paymentCaptureProvider).value;
    final detected = [
      for (final p in capture?.payments ?? const <DetectedPayment>[])
        if (!_gone.contains(p.id)) p,
    ];
    final ledger = ref.watch(recentLedgerForMatchingProvider).value ?? const [];
    final open = [
      for (final t in rows)
        if (!_busy.contains(t.id)) t.id,
    ];

    final children = <Widget>[
      if (!canWrite)
        const Padding(
          padding: EdgeInsets.only(bottom: AppSpacing.md),
          child: InfoPill(
            icon: Icons.visibility_outlined,
            text: 'View only: an owner or admin confirms these.',
          ),
        ),
      if (detected.isNotEmpty) ...[
        SectionTitle('From your payment apps (${detected.length})'),
        for (final p in detected) ...[
          DetectedReviewCard(
            key: ValueKey('detected-${p.id}'),
            payment: p,
            canWrite: canWrite,
            alreadyRecorded: looksAlreadyRecorded(p, ledger),
            onConfirm: _busy.contains(p.id) ? null : () => _confirmDetected(p),
            onChange: _busy.contains(p.id) ? null : () => _changeDetected(p),
            onIgnore: _busy.contains(p.id) ? null : () => _ignoreDetected(p),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
      ],
      if (rows.isNotEmpty) ...[
        SectionTitle(
          'Imported (${rows.length})',
          trailing: canWrite && open.length > 1
              ? TextButton(
                  key: const Key('review-confirm-all'),
                  onPressed: () => _confirm(open),
                  child: Text('Confirm all ${open.length}'),
                )
              : null,
        ),
        for (final t in rows) ...[
          PendingRowCard(
            key: ValueKey('row-${t.id}'),
            txn: t,
            canWrite: canWrite,
            duplicateOf: dupes[t.id],
            onConfirm: _busy.contains(t.id) ? null : () => _confirm([t.id]),
            onEdit: _busy.contains(t.id) ? null : () => _edit(t),
            onDelete: _busy.contains(t.id)
                ? null
                : () => _delete(t, duplicate: dupes[t.id] != null),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
      ],
      if (rows.isEmpty && detected.isEmpty && !rowsAsync.isLoading)
        const EmptyView(
          title: 'Nothing to review',
          message:
              'Imported statements land here so you can check each '
              'transaction. Payments FinRoot notices on this phone show up '
              'here too.',
        ),
      if (capture?.status.supported ?? false)
        Align(
          child: TextButton.icon(
            onPressed: () => context.push(DetectedPaymentsBanner.route),
            icon: const Icon(Icons.bolt_outlined, size: 18),
            label: const Text('Payment detection settings'),
          ),
        ),
    ];

    return AppPage(
      title: 'To review',
      subtitle: 'Check what arrived on its own, then confirm it',
      padBody: false,
      body: RefreshIndicator(
        onRefresh: ref.read(paymentCaptureProvider.notifier).refresh,
        child: ContentBounds(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.screenGutter,
              AppSpacing.xs,
              AppSpacing.screenGutter,
              AppSpacing.huge,
            ),
            children: children,
          ),
        ),
      ),
    );
  }
}
