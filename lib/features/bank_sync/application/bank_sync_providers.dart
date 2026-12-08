import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../../plans/domain/plan_limits.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/bank_sync_gateway.dart';
import '../domain/bank_sync.dart';

/// Bank sync is switched on: aa-connect has its vendor keys and the R9
/// migration is applied (ping). Pinged only when signed in and online, with
/// a 10 s timeout, once per run — like Ask FinRoot.
final bankSyncAvailableProvider = FutureProvider<bool>((ref) async {
  if (!ref.watch(isSignedInProvider) || !ref.watch(isOnlineProvider)) {
    return false;
  }
  return ref.watch(bankSyncGatewayProvider).available();
}, name: 'bankSyncAvailable');

/// The current workspace's connections this person can see (RLS: their own;
/// admins see all).
final bankConnectionsProvider = FutureProvider<List<AaConnection>>((ref) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return const [];
  return ref.watch(bankSyncGatewayProvider).connections(tenantId);
}, name: 'bankConnections');

final bankHoldingsProvider = FutureProvider.family<List<AaHolding>, String>(
  (ref, connectionId) =>
      ref.watch(bankSyncGatewayProvider).holdings(connectionId),
  name: 'bankHoldings',
);

/// "2 of 5 syncs today".
final bankSyncQuotaProvider = FutureProvider<AaQuota?>((ref) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return null;
  return ref.watch(bankSyncGatewayProvider).quota(tenantId);
}, name: 'bankSyncQuota');

/// #66: days late before a refund may be asked for (0: no promise shown).
final syncRefundDaysProvider = FutureProvider<int>((ref) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return 0;
  return ref
      .watch(bankSyncGatewayProvider)
      .planLimit(tenantId, PlanLimitKey.syncRefundDays.wire);
}, name: 'syncRefundDays');
