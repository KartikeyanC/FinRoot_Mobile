import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../merchants/application/merchant_providers.dart';
import '../../payment_capture/application/payment_capture_controller.dart';
import '../../payment_capture/domain/detected_payment.dart';
import '../../quick_add/application/quick_add_controller.dart';
import '../../quick_add/data/custom_categories.dart';
import '../../quick_add/data/custom_subcategories.dart';
import '../../sync/application/sync_engine.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../transactions/domain/transaction.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/review_gateway.dart';
import '../domain/detected_save.dart';
import '../domain/review_duplicates.dart';

/// Rows waiting in To review (imports, and later email / bank sync).
final needsReviewProvider = StreamProvider<List<TransactionEntity>>((ref) {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return Stream.value(const []);
  return ref.watch(transactionsRepositoryProvider).watchNeedsReview(tenantId);
}, name: 'needsReview');

/// Every cached row on the days the pending rows fall on: what the soft
/// duplicate check compares them with.
final reviewNeighboursProvider = StreamProvider<List<TransactionEntity>>((ref) {
  final tenantId = ref.watch(currentTenantIdProvider);
  final pending = ref.watch(needsReviewProvider).value ?? const [];
  if (tenantId == null || pending.isEmpty) return Stream.value(const []);
  var from = pending.first.occurredAt.toLocal();
  var to = from;
  for (final t in pending) {
    final at = t.occurredAt.toLocal();
    if (at.isBefore(from)) from = at;
    if (at.isAfter(to)) to = at;
  }
  return ref
      .watch(transactionsRepositoryProvider)
      .watchBetween(
        tenantId,
        from: DateTime(from.year, from.month, from.day),
        toExclusive: DateTime(to.year, to.month, to.day + 1),
      );
}, name: 'reviewNeighbours');

/// For each pending row id, the row it most likely repeats.
final reviewDuplicatesProvider = Provider<Map<String, TransactionEntity>>((
  ref,
) {
  final pending = ref.watch(needsReviewProvider).value ?? const [];
  final around = ref.watch(reviewNeighboursProvider).value ?? const [];
  final out = <String, TransactionEntity>{};
  for (final p in pending) {
    final d = findDuplicate(p, around);
    if (d != null) out[p.id] = d;
  }
  return out;
}, name: 'reviewDuplicates');

/// Everything waiting: imported rows plus payments detected on this phone.
final reviewCountProvider = Provider<int>((ref) {
  final rows = ref.watch(needsReviewProvider).value?.length ?? 0;
  final detected =
      ref.watch(paymentCaptureProvider).value?.payments.length ?? 0;
  return rows + detected;
}, name: 'reviewCount');

/// Confirm, Confirm all and the one-tap save of a detected payment.
class ReviewActions {
  ReviewActions(this._ref);

  final Ref _ref;

  /// Confirms pending rows. Needs a connection (see [ReviewGateway]).
  Future<void> confirm(List<String> ids) async {
    if (ids.isEmpty) return;
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    _requireWriter();
    if (!_ref.read(isOnlineProvider)) throw const NetworkFailure();
    await _ref.read(reviewGatewayProvider).confirm(tenantId, ids);
  }

  /// Saves [p] as it is, with the category the merchant engine guesses,
  /// and takes it out of the detected queue. Returns what was saved.
  Future<DetectedSave> saveDetected(DetectedPayment p) async {
    final save = detectedSaveFor(
      p,
      rules: _ref.read(merchantRulesProvider),
      history: _ref.read(merchantHistoryProvider),
      customCategories:
          _ref.read(customExpenseCategoriesProvider).value ?? const [],
      customSubs: _ref.read(customSubcategoriesProvider).value ?? const {},
    );
    await _ref
        .read(quickAddControllerProvider)
        .submit(
          kind: save.kind,
          amount: save.amount,
          occurredAt: save.occurredAt,
          category: save.category,
          note: save.note,
          paymentMode: save.paymentMode,
        );
    await _ref.read(paymentCaptureProvider.notifier).resolve(p);
    return save;
  }

  /// Payments confirmed from their notification (Android's Confirm button)
  /// while FinRoot was closed: saved now, the same as a one-tap Confirm.
  /// Returns how many were saved.
  Future<int> saveConfirmedFromNotification() async {
    final state = _ref.read(paymentCaptureProvider).value;
    if (state == null || state.confirmedNoticeIds.isEmpty) return 0;
    final role = _ref.read(currentRoleProvider);
    if (role != null && !role.canWrite) return 0;
    var saved = 0;
    for (final p in state.payments) {
      if (!p.noticeIds.any(state.confirmedNoticeIds.contains)) continue;
      try {
        await saveDetected(p);
        saved++;
      } on Failure {
        // Left in the queue: it shows in To review for a manual Confirm.
      }
    }
    if (saved > 0) {
      unawaited(_ref.read(syncEngineProvider.notifier).syncNow());
    }
    return saved;
  }

  void _requireWriter() {
    final role = _ref.read(currentRoleProvider);
    if (role != null && !role.canWrite) {
      throw const PermissionFailure(
        message: 'Your role in this workspace is view-only.',
      );
    }
  }
}

final reviewActionsProvider = Provider<ReviewActions>(
  (ref) => ReviewActions(ref),
  name: 'reviewActions',
);
