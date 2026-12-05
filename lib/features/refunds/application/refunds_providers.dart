import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../budget/application/budget_providers.dart';
import '../../summary/application/summary_providers.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/refunds_gateway.dart';
import '../domain/refunds.dart';

/// Refund Center (R5, 0.1.48): every claim and link in the workspace. Throws
/// [RefundsMissing] until migration 20261205140000 is applied.
final refundsProvider = FutureProvider<RefundsData>((ref) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return const RefundsData(claims: [], links: []);
  return ref.watch(refundsGatewayProvider).list(tenantId);
}, name: 'refunds');

/// The refund tables answered: show "Will be paid back", the More entry and
/// the badges. False while loading, offline, or before the migration.
final refundsAvailableProvider = Provider<bool>(
  (ref) => ref.watch(refundsProvider).hasValue,
  name: 'refundsAvailable',
);

/// Transaction id → the amount linked to it (either side). Empty until the
/// refund tables answer.
final refundedByTxnProvider = Provider<Map<String, double>>((ref) {
  final data = ref.watch(refundsProvider).value;
  return data == null ? const {} : refundedByTxn(data.links);
}, name: 'refundedByTxn');

/// The claim on an expense, if any.
final refundClaimForExpenseProvider = Provider.family<RefundClaim?, String>((
  ref,
  expenseId,
) {
  final claims = ref.watch(refundsProvider).value?.claims ?? const [];
  for (final c in claims) {
    if (c.expenseId == expenseId) return c;
  }
  return null;
}, name: 'refundClaimForExpense');

/// The claimed expenses and repayments by id, and the money that came in from
/// a day before the oldest open claim's expense (candidates for matching).
final refundTxnsProvider =
    FutureProvider<({Map<String, RefundTxn> byId, List<RefundTxn> incomes})>((
      ref,
    ) async {
      final tenantId = ref.watch(currentTenantIdProvider);
      final data = await ref.watch(refundsProvider.future);
      if (tenantId == null || data.claims.isEmpty) {
        return (byId: const <String, RefundTxn>{}, incomes: const <RefundTxn>[]);
      }
      final ids = {
        for (final c in data.claims) c.expenseId,
        for (final l in data.links) l.refundTxId,
      }.toList()..sort();
      final gateway = ref.watch(refundsGatewayProvider);
      final first = await gateway.txns(tenantId, ids, null);
      DateTime? oldest;
      for (final c in data.claims) {
        if (c.isClosed) continue;
        final at = first.byId[c.expenseId]?.occurredAt;
        if (at != null && (oldest == null || at.isBefore(oldest))) oldest = at;
      }
      if (oldest == null) return first;
      final withIncomes = await gateway.txns(
        tenantId,
        const [],
        oldest.subtract(const Duration(days: 1)),
      );
      return (byId: first.byId, incomes: withIncomes.incomes);
    }, name: 'refundTxns');

/// Saves, closes, deletes, links and unlinks. Viewers are refused here first;
/// RLS refuses them anyway.
class RefundsController {
  RefundsController(this._ref);
  final Ref _ref;

  String _tenant() {
    final role = _ref.read(currentRoleProvider);
    if (role != null && !role.canWrite) {
      throw const PermissionFailure(
        message: 'Your role in this workspace is view-only.',
      );
    }
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    return tenantId;
  }

  void _changed() {
    _ref.invalidate(refundsProvider);
    // Spending, income and budgets are net of links on the server.
    _ref.invalidate(workspaceSummaryProvider);
    _ref.invalidate(budgetSpendRowsProvider);
  }

  Future<void> saveClaim({
    String? id,
    required String expenseId,
    required double expectedAmount,
    String? person,
    String? groupName,
    String? note,
  }) async {
    final tenantId = _tenant();
    await _ref
        .read(refundsGatewayProvider)
        .saveClaim(
          tenantId,
          id: id,
          expenseId: expenseId,
          expectedAmount: expectedAmount,
          person: person,
          groupName: groupName,
          note: note,
        );
    _changed();
  }

  Future<void> closeClaim(String id, {required bool closed}) async {
    _tenant();
    await _ref.read(refundsGatewayProvider).closeClaim(id, closed: closed);
    _changed();
  }

  Future<void> deleteClaim(String id) async {
    _tenant();
    await _ref.read(refundsGatewayProvider).deleteClaim(id);
    _changed();
  }

  Future<void> link({
    required RefundClaim claim,
    required String refundTxId,
    required double amount,
  }) async {
    final tenantId = _tenant();
    await _ref
        .read(refundsGatewayProvider)
        .link(tenantId, claim: claim, refundTxId: refundTxId, amount: amount);
    _changed();
  }

  Future<void> unlink(String linkId) async {
    _tenant();
    await _ref.read(refundsGatewayProvider).unlink(linkId);
    _changed();
  }
}

final refundsControllerProvider = Provider<RefundsController>(
  (ref) => RefundsController(ref),
  name: 'refundsController',
);
