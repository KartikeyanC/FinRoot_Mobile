import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/error_mapper.dart';
import '../../../core/error/failure.dart';
import '../../../domain/constants.dart';
import '../../sync/application/mutation_enqueuer.dart';
import '../../sync/application/sync_engine.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/transaction.dart';

/// "Category" on the ledger's selection bar (R4, #26): files each ticked
/// transaction under one category, everything else as it was. Each change is
/// queued like an edit in Quick Add, so it shows at once and syncs.
class BulkCategoryEditor {
  BulkCategoryEditor(this._ref);
  final Ref _ref;

  Future<void> recategorize(TransactionEntity txn, String category) async {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    final role = _ref.read(currentRoleProvider);
    if (role != null && !role.canWrite) {
      throw const PermissionFailure(
        message: 'Your role in this workspace is view-only.',
      );
    }
    if (txn.type == TxnType.transfer || txn.category == category) return;
    final draft = TransactionDraft(
      type: txn.type.wire,
      amount: txn.amount.toStorageString(),
      currency: txn.amount.currency,
      category: category,
      occurredAt: txn.occurredAt,
      description: txn.description,
      accountId: txn.accountId,
      paymentMode: txn.paymentMode,
      transferToAccountId: txn.transferToAccountId,
      trackerId: txn.trackerId,
    );
    try {
      await _ref.read(mutationEnqueuerProvider).update(tenantId, txn.id, draft);
    } catch (error, stack) {
      if (error is Failure) rethrow;
      throw mapError(error, stack);
    }
  }

  /// Pushes the queued changes now rather than at the next sync.
  void syncSoon() => unawaited(_ref.read(syncEngineProvider.notifier).syncNow());
}

final bulkCategoryEditorProvider = Provider<BulkCategoryEditor>(
  BulkCategoryEditor.new,
  name: 'bulkCategoryEditor',
);
