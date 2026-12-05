import 'package:finroot_mobile/features/refunds/data/refunds_gateway.dart';
import 'package:finroot_mobile/features/refunds/domain/refunds.dart';

/// In-memory refunds: claims, links and the transactions they point at.
class FakeRefundsGateway implements RefundsGateway {
  FakeRefundsGateway({
    this.missing = false,
    List<RefundClaim>? claims,
    List<RefundLink>? links,
    this.rows = const [],
  }) : claims = claims ?? [],
       links = links ?? [];

  final bool missing;
  final List<RefundClaim> claims;
  final List<RefundLink> links;
  final List<RefundTxn> rows;
  final closed = <String, bool>{};
  final linked = <(String, String, double)>[];

  @override
  Future<RefundsData> list(String tenantId) async {
    if (missing) throw const RefundsMissing();
    return RefundsData(claims: [...claims], links: [...links]);
  }

  @override
  Future<({Map<String, RefundTxn> byId, List<RefundTxn> incomes})> txns(
    String tenantId,
    List<String> ids,
    DateTime? incomeSince,
  ) async => (
    byId: <String, RefundTxn>{
      for (final t in rows)
        if (ids.contains(t.id)) t.id: t,
    },
    incomes: <RefundTxn>[
      for (final t in rows)
        if (incomeSince != null &&
            t.type == 'income' &&
            !t.occurredAt.isBefore(incomeSince))
          t,
    ],
  );

  @override
  Future<void> saveClaim(
    String tenantId, {
    String? id,
    required String expenseId,
    required double expectedAmount,
    String? person,
    String? groupName,
    String? note,
  }) async {}

  @override
  Future<void> closeClaim(String id, {required bool closed}) async {
    this.closed[id] = closed;
  }

  @override
  Future<void> deleteClaim(String id) async {}

  @override
  Future<void> link(
    String tenantId, {
    required RefundClaim claim,
    required String refundTxId,
    required double amount,
  }) async {
    linked.add((claim.id, refundTxId, amount));
  }

  @override
  Future<void> unlink(String linkId) async {}
}
