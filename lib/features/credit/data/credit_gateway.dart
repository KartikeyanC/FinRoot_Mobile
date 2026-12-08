import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../domain/credit_report.dart';

/// A refusal from credit-bureau, in plain words. [code] is "plan" (402) or
/// "limit" (429) when the server said so.
class CreditRefused implements Exception {
  const CreditRefused(this.message, {this.code});
  final String message;
  final String? code;
  @override
  String toString() => message;
}

const _kUnreachable =
    "The credit score service couldn't be reached. Try again in a moment.";

/// How many checks of each kind this month, against the plan's cap
/// (-1: no limit, 0: not on this plan).
class CreditQuota {
  const CreditQuota({
    required this.scoreUsed,
    required this.scoreCap,
    required this.reportUsed,
    required this.reportCap,
  });

  static CreditQuota? fromJson(Object? data) {
    if (data is! Map) return null;
    final s = data['score'];
    final r = data['report'];
    if (s is! Map || r is! Map) return null;
    int n(Object? v) => v is num ? v.toInt() : 0;
    return CreditQuota(
      scoreUsed: n(s['used']),
      scoreCap: n(s['cap']),
      reportUsed: n(r['used']),
      reportCap: n(r['cap']),
    );
  }

  final int scoreUsed;
  final int scoreCap;
  final int reportUsed;
  final int reportCap;
}

/// The `report` of a "pull" reply as a read: each account's kind comes from
/// its type, as the server sends none.
CreditReportRead? parsePulledReport(Object? data) {
  if (data is! Map || data['report'] is! Map) return null;
  final r = data['report'] as Map;
  final score = r['score'];
  return CreditReportRead(
    bureau: r['bureau'] is String ? r['bureau'] as String : null,
    score: score is num ? score.toInt() : null,
    reportDate: r['reportDate'] is String ? r['reportDate'] as String : null,
    accounts: [
      if (r['accounts'] case final List<dynamic> list)
        for (final a in list)
          if (a is Map && a['lender'] is String)
            CreditAccount.fromJson({
              ...Map<String, dynamic>.from(a),
              'kind': kindOf(a['typeLabel'] as String?),
            }),
    ],
  );
}

/// The `credit-bureau` edge function (R10). Switched off until it answers its
/// ping with ok and ready. PAN and mobile pass through; they are never kept on
/// the phone.
abstract interface class CreditGateway {
  Future<bool> available();
  Future<CreditQuota?> quota(String tenantId);
  Future<CreditReportRead> pull({
    required String tenantId,
    required String kind,
    required String pan,
    required String mobile,
    required String name,
  });
}

final creditGatewayProvider = Provider<CreditGateway>(
  (ref) => SupabaseCreditGateway(ref.watch(supabaseClientProvider)),
  name: 'creditGateway',
);

/// True for `{ok: true, ready: true}`.
bool isPartnerLive(Object? data) =>
    data is Map && data['ok'] == true && data['ready'] == true;

class SupabaseCreditGateway implements CreditGateway {
  SupabaseCreditGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<bool> available() async {
    try {
      final res = await _client.functions
          .invoke(
            'credit-bureau',
            method: HttpMethod.get,
            queryParameters: const {'ping': '1'},
          )
          .timeout(const Duration(seconds: 10));
      return res.status == 200 && isPartnerLive(res.data);
    } on Object {
      // Offline, not deployed or no partner keys: stays hidden.
      return false;
    }
  }

  Future<Object?> _post(Map<String, Object?> body) async {
    try {
      final res = await _client.functions.invoke('credit-bureau', body: body);
      return res.data;
    } on FunctionException catch (e) {
      if (e is FunctionsFetchException) throw NetworkFailure(cause: e);
      final d = e.details;
      final code = d is Map && d['error'] is String
          ? d['error'] as String
          : null;
      if (e.status == 401) throw const CreditRefused('Sign in again.');
      if (e.status == 402 || code == 'plan') {
        throw const CreditRefused(
          'Your plan does not include this. See Billing for plans that do.',
          code: 'plan',
        );
      }
      if (e.status == 429 || code == 'limit') {
        final used = d is Map && d['used'] is num ? d['used'] : null;
        final cap = d is Map && d['cap'] is num ? d['cap'] : null;
        throw CreditRefused(
          used != null && cap != null
              ? 'You have used $used of $cap this month. Try again next month.'
              : 'You have used all of this month\'s checks.',
          code: 'limit',
        );
      }
      throw CreditRefused(code ?? _kUnreachable);
    }
  }

  @override
  Future<CreditQuota?> quota(String tenantId) async {
    try {
      return CreditQuota.fromJson(
        await _post({'action': 'quota', 'tenant_id': tenantId}),
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<CreditReportRead> pull({
    required String tenantId,
    required String kind,
    required String pan,
    required String mobile,
    required String name,
  }) async {
    final read = parsePulledReport(
      await _post({
        'action': 'pull',
        'tenant_id': tenantId,
        'kind': kind,
        'pan': pan,
        'mobile': mobile,
        'name': name,
        'consent': true,
      }),
    );
    if (read == null) throw const CreditRefused(_kUnreachable);
    return read;
  }
}
