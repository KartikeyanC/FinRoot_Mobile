import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../../plans/domain/plan_limits.dart';
import '../../workspace/application/workspace_providers.dart';
import '../../workspace/domain/membership.dart';
import '../data/spaces_gateway.dart';
import '../domain/spaces.dart';

/// The Spaces this person is in. Throws [SpacesMissing] before the migration.
final spacesProvider = FutureProvider<List<Space>>((ref) async {
  if (!ref.watch(isSignedInProvider)) return const [];
  return ref.watch(spacesGatewayProvider).list();
}, name: 'spaces');

/// The Spaces tables answered: show the More entry.
final spacesAvailableProvider = Provider<bool>(
  (ref) => ref.watch(spacesProvider).hasValue,
  name: 'spacesAvailable',
);

final spaceTotalsProvider =
    FutureProvider.family<List<SpaceMemberTotals>, String>(
      (ref, id) => ref.watch(spacesGatewayProvider).totals(id),
      name: 'spaceTotals',
    );

final spaceHistoryProvider = FutureProvider.family<List<SpaceMonth>, String>(
  (ref, id) async {
    // History is read after totals, which records this month's copy.
    await ref.watch(spaceTotalsProvider(id).future);
    return ref.watch(spacesGatewayProvider).history(id);
  },
  name: 'spaceHistory',
);

final spaceShareProvider = FutureProvider.family<SpaceShare?, String>(
  (ref, id) => ref.watch(spacesGatewayProvider).myShare(id),
  name: 'spaceShare',
);

/// How many Spaces the current workspace's plan allows (0: not on this plan).
final spaceLimitProvider = FutureProvider<int>((ref) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return 0;
  return ref
      .watch(spacesGatewayProvider)
      .planLimit(tenantId, PlanLimitKey.spaces.wire);
}, name: 'spaceLimit');

/// Workspaces whose totals this person may share: ones they own or manage.
final shareableWorkspacesProvider = Provider<List<Membership>>((ref) {
  final all = ref.watch(membershipsProvider).value ?? const <Membership>[];
  return [
    for (final m in all)
      if (m.role == WorkspaceRole.owner || m.role == WorkspaceRole.admin) m,
  ];
}, name: 'shareableWorkspaces');
