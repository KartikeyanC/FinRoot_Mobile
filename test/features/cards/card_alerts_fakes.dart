import 'package:finroot_mobile/features/cards/data/card_alerts_gateway.dart';
import 'package:finroot_mobile/features/cards/domain/card_alerts.dart';

/// In-memory card alerts: the ping, the person's addresses and statements.
class FakeCardAlertsGateway implements CardAlertsGateway {
  FakeCardAlertsGateway({
    this.domain = 'in.example.app',
    this.pingThrows = false,
    this.missing = false,
    List<EmailRouteStatus>? routes,
    List<CardStatement>? statements,
  }) : routes = routes ?? [],
       rows = statements ?? [];

  String? domain;
  bool pingThrows;

  /// The migration is not applied: the RPC and the table are missing.
  bool missing;
  List<EmailRouteStatus> routes;

  /// The workspace's `card_statements` rows.
  List<CardStatement> rows;

  int pings = 0;
  int routeReads = 0;
  int statementReads = 0;
  final created = <String>[];
  final revoked = <String>[];
  final seen = <List<String>>[];

  @override
  Future<String?> ping() async {
    pings++;
    if (pingThrows) throw Exception('offline');
    return domain;
  }

  @override
  Future<List<EmailRouteStatus>> routeStatus(String tenantId) async {
    routeReads++;
    if (missing) throw const CardMailMissing();
    return [...routes];
  }

  @override
  Future<NewEmailRoute> createRoute(String tenantId) async {
    created.add(tenantId);
    const r = EmailRouteStatus(
      routeId: 'r1',
      routeKey: 'fr-0123456789abcdef01',
      createdAt: '2026-12-05T10:00:00+00:00',
    );
    routes = [r];
    return (routeId: r.routeId, routeKey: r.routeKey);
  }

  @override
  Future<void> revokeRoute(String routeId) async {
    revoked.add(routeId);
    routes = [
      for (final r in routes)
        if (r.routeId != routeId) r,
    ];
  }

  @override
  Future<List<CardStatement>> statements(String tenantId) async {
    statementReads++;
    if (missing) throw const CardMailMissing();
    return [...rows];
  }

  @override
  Future<void> markSeen(List<String> ids) async {
    seen.add(ids);
    rows = [
      for (final s in rows)
        if (ids.contains(s.id))
          CardStatement(
            id: s.id,
            accountId: s.accountId,
            issuer: s.issuer,
            cardLast4: s.cardLast4,
            statementDate: s.statementDate,
            dueDate: s.dueDate,
            totalDue: s.totalDue,
            minimumDue: s.minimumDue,
            currency: s.currency,
            receivedAt: s.receivedAt,
            seenAt: '2026-12-05T12:00:00+00:00',
          )
        else
          s,
    ];
  }
}
