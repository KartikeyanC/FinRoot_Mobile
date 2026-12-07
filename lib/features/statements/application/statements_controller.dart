import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../accounts/domain/account.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/statements_gateway.dart';
import '../domain/share_crypto.dart';
import '../domain/share_links.dart';
import '../domain/statement_ledger.dart';
import '../domain/statement_pdf.dart';

/// The web's account type labels (ACCOUNT_TYPES), so a statement's header
/// reads the same from either app.
const Map<String, String> _webTypeLabels = {
  'bank': 'Bank Account',
  'debit': 'Debit Card',
  'credit': 'Credit Card',
  'wallet': 'Digital Wallet / UPI',
  'cash': 'Cash',
  'investment': 'Investment / Demat',
  'other': 'Other Asset',
};

/// "HDFC Bank - Bank Account - **4321" (the web's detailOf).
String statementDetail(StatementAccountMeta m, String type) => [
  m.bank,
  _webTypeLabels[m.type.isNotEmpty ? m.type : type] ?? '',
  if (m.last4.isNotEmpty) '**${m.last4}',
].where((s) => s.isNotEmpty).join(' - ');

typedef SharesState = ({bool available, List<StatementShare> shares});

/// The account's links that still work, and whether sharing is set up at all
/// (statement_shares reachable). Expired links are tidied away whenever the
/// list loads: their files go, so the signed URLs stop working early too.
final statementSharesProvider = FutureProvider.autoDispose
    .family<SharesState, String>((ref, accountId) async {
      const none = (available: false, shares: <StatementShare>[]);
      final tenantId = ref.watch(currentTenantIdProvider);
      if (tenantId == null || !ref.watch(isOnlineProvider)) return none;
      final gw = ref.watch(statementsGatewayProvider);
      final List<StatementShare> rows;
      try {
        rows = await gw.listShares(tenantId);
      } on StatementSharesMissing {
        return none;
      } on Failure {
        return none;
      }
      final now = DateTime.now();
      final expired = rows.where((r) => !r.expiresAt.isAfter(now)).toList();
      if (expired.isNotEmpty) {
        // Best effort, not awaited: the list shows without them either way.
        gw
            .removeObjects([for (final r in expired) r.objectPath])
            .then(
              (_) => gw.deleteShares([for (final r in expired) r.id]),
              onError: (Object _) {},
            )
            .ignore();
      }
      return (
        available: true,
        shares: [
          for (final r in rows)
            if (r.expiresAt.isAfter(now) && r.accountId == accountId) r,
        ],
      );
    }, name: 'statementShares');

/// Builds statements and makes, lists and ends their links.
class StatementsService {
  StatementsService(this._ref, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final Ref _ref;
  final DateTime Function() _clock;
  static const _uuid = Uuid();

  StatementsGateway get _gw => _ref.read(statementsGatewayProvider);

  String _tenant() {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    if (!_ref.read(isOnlineProvider)) throw const NetworkFailure();
    return tenantId;
  }

  /// The statement for [account] from [from] to [to] (yyyy-mm-dd), as PDF
  /// bytes made from FinRoot's own records.
  Future<Uint8List> makePdf(
    AccountEntity account,
    String from,
    String to,
  ) async {
    final tenantId = _tenant();
    final txns = await _gw.fetchLedger(tenantId, account.id, to);
    final meta = await _gw.accountMeta(tenantId, account.id);
    final st = buildStatement(
      account.id,
      account.openingBalance?.amount.toDouble() ?? 0,
      txns,
      from,
      to,
    );
    final detail = statementDetail(meta, account.type);
    return statementPdf(
      st,
      StatementHeader(
        accountName: account.name,
        accountDetail: detail.isEmpty ? null : detail,
        holder: meta.holder.isEmpty ? null : meta.holder,
        madeOn: isoDay(_clock()),
      ),
    );
  }

  /// Locks [pdf] with [password] (off the main isolate: 210,000 PBKDF2
  /// rounds), uploads it, records the link and returns the link to send.
  Future<String> share({
    required Uint8List pdf,
    required String password,
    required int days,
    required AccountEntity account,
    required String from,
    required String to,
  }) async {
    final tenantId = _tenant();
    final locked = await Isolate.run(() => lockFile(pdf, password));
    final id = _uuid.v4();
    final path = '$tenantId/$id.frs1';
    await _gw.upload(path, locked);
    final seconds = days * 86400;
    final String signed;
    try {
      signed = await _gw.signedUrl(path, seconds);
    } on Object {
      _gw.removeObjects([path]).ignore();
      rethrow;
    }
    try {
      await _gw.insertShare({
        'id': id,
        'tenant_id': tenantId,
        'account_id': account.id,
        'account_name': account.name,
        'period_from': from,
        'period_to': to,
        'object_path': path,
        // A minute short of the signed URL, so the list never shows a dead
        // link as live.
        'expires_at': _clock()
            .toUtc()
            .add(Duration(seconds: seconds) - const Duration(minutes: 1))
            .toIso8601String(),
      });
    } on Object {
      _gw.removeObjects([path]).ignore();
      rethrow;
    }
    _ref.invalidate(statementSharesProvider);
    final site = publicSiteOrigin(
      true,
      '',
      _ref.read(appConfigProvider).webAppUrl,
    );
    return shareLink(site, signed);
  }

  /// Ends a link now: the file goes, so the signed URL stops working.
  Future<void> revoke(StatementShare s) async {
    _tenant();
    await _gw.removeObjects([s.objectPath]);
    await _gw.deleteShares([s.id]);
    _ref.invalidate(statementSharesProvider);
  }
}

final statementsServiceProvider = Provider<StatementsService>(
  (ref) => StatementsService(ref),
  name: 'statementsService',
);
