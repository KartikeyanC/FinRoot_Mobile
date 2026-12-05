import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/card_alerts_gateway.dart';
import '../domain/card_alerts.dart';

/// Card alerts by email (R5, 0.1.48), shipped switched off.
///
/// The inbound mail domain from email-ingest's ping, or null: the feature is
/// off, the function isn't deployed, the phone is offline, or anything else
/// went wrong. Asked once per run; a failure is "off", never an error, so
/// nothing retries in the background. Until it names a domain, Cards shows
/// neither "Card alerts by email" nor statements.
final cardAlertsDomainProvider = FutureProvider<String?>(
  (ref) async {
    try {
      return await ref.watch(cardAlertsGatewayProvider).ping();
    } on Object {
      return null;
    }
  },
  name: 'cardAlertsDomain',
  retry: (_, _) => null,
);

/// Whether this person may set card alerts up here: owners and admins (the
/// server lets only them make a forwarding address or read its status).
final cardAlertsCanSetUpProvider = Provider<bool>(
  (ref) => ref.watch(currentRoleProvider)?.canWrite ?? false,
  name: 'cardAlertsCanSetUp',
);

/// The person's own forwarding addresses in this workspace, newest first,
/// read afresh each time Cards opens. Empty while card alerts are off or for
/// a view-only role. Throws [CardMailMissing] before the migration, other
/// failures as they come; no automatic retry (the setup screen's polling and
/// "Check now" read again).
final cardAlertRoutesProvider =
    FutureProvider.autoDispose<List<EmailRouteStatus>>(
      (ref) async {
        final tenantId = ref.watch(currentTenantIdProvider);
        final canSetUp = ref.watch(cardAlertsCanSetUpProvider);
        final domain = await ref.watch(cardAlertsDomainProvider.future);
        if (domain == null || tenantId == null || !canSetUp) return const [];
        return ref.watch(cardAlertsGatewayProvider).routeStatus(tenantId);
      },
      name: 'cardAlertRoutes',
      retry: (_, _) => null,
    );

/// The statements email-ingest read from the workspace's forwarded mail,
/// newest first, read afresh each time Cards opens. Empty while card alerts
/// are off. Throws before the migration or on a failed read, and Cards hides
/// the section; no automatic retry.
final cardStatementsProvider = FutureProvider.autoDispose<List<CardStatement>>(
  (ref) async {
    final tenantId = ref.watch(currentTenantIdProvider);
    final domain = await ref.watch(cardAlertsDomainProvider.future);
    if (domain == null || tenantId == null) return const [];
    return ref.watch(cardAlertsGatewayProvider).statements(tenantId);
  },
  name: 'cardStatements',
  retry: (_, _) => null,
);

/// Makes and stops the forwarding address and marks statements seen. Viewers
/// are refused here first; the server refuses them anyway.
class CardAlertsController {
  CardAlertsController(this._ref);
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

  /// Makes the person's forwarding address (step "address").
  Future<void> connect() async {
    final tenantId = _tenant();
    await _ref.read(cardAlertsGatewayProvider).createRoute(tenantId);
    _ref.invalidate(cardAlertRoutesProvider);
  }

  /// Stops every one of the person's addresses here: mail sent to them
  /// bounces from now on.
  Future<void> stop(Iterable<String> routeIds) async {
    _tenant();
    final gateway = _ref.read(cardAlertsGatewayProvider);
    for (final id in routeIds) {
      await gateway.revokeRoute(id);
    }
    _ref.invalidate(cardAlertRoutesProvider);
  }

  /// Marks these statements seen (admins only, like the server).
  Future<void> markSeen(Iterable<String> ids) async {
    _tenant();
    final list = ids.toList();
    if (list.isEmpty) return;
    await _ref.read(cardAlertsGatewayProvider).markSeen(list);
    _ref.invalidate(cardStatementsProvider);
  }

  /// Reads the address's status again (a confirmation code, a first mail).
  void refresh() => _ref.invalidate(cardAlertRoutesProvider);
}

final cardAlertsControllerProvider = Provider<CardAlertsController>(
  (ref) => CardAlertsController(ref),
  name: 'cardAlertsController',
);
