import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/error/error_mapper.dart';
import '../../core/error/failure.dart';
import '../../core/providers/providers.dart';
import '../documents/domain/insurers.dart';
import '../documents/domain/policy_form.dart';
import '../documents/domain/policy_text.dart';
import '../workspace/application/workspace_providers.dart';

/// R7. The plain terms read from each policy's document live in
/// `insurance.extracted` (migration 20261207140000), read and written here
/// on their own so the main policy list and save never depend on the column.
/// Until that migration is applied the column is missing: reads give an empty
/// map and [PolicyTermsState.columnMissing], and saving returns false instead
/// of failing the policy save. The web does the same (usePolicyTerms.ts).

const kInsurersAsset = 'assets/data/insurers.json';

/// The bundled insurer list; [InsurerCatalog.empty] if the asset can't load.
final insurersProvider = FutureProvider<InsurerCatalog>((ref) async {
  try {
    final raw = await rootBundle.loadString(kInsurersAsset);
    return InsurerCatalog.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } on Object {
    return InsurerCatalog.empty;
  }
}, name: 'insurers');

/// A missing `extracted` column, by PostgREST's error code or message.
bool isMissingExtractedColumn({String? code, String? message}) =>
    code == '42703' ||
    code == 'PGRST204' ||
    RegExp('extracted', caseSensitive: false).hasMatch(message ?? '');

const kTermsPendingNote =
    'Plain terms will be kept once this week\'s database update is applied.';

typedef PolicyTermsState = ({
  Map<String, PolicyExtracted> map,
  bool columnMissing,
});

abstract interface class PolicyTermsGateway {
  /// Every policy's terms in [tenantId]; throws [PolicyTermsColumnMissing]
  /// before the migration.
  Future<Map<String, PolicyExtracted>> fetch(String tenantId);

  /// Saves [extracted]; throws [PolicyTermsColumnMissing] before the
  /// migration.
  Future<void> save(String tenantId, String policyId, PolicyExtracted? x);

  /// Is the read-policy function deployed and set up?
  Future<bool> aiAvailable();

  /// Reads a policy file (PDF or photo) with the read-policy function.
  Future<PolicyRead> readWithAi(
    String tenantId,
    List<int> bytes,
    String mimeType,
  );
}

class PolicyTermsColumnMissing implements Exception {
  const PolicyTermsColumnMissing();
}

class SupabasePolicyTermsGateway implements PolicyTermsGateway {
  SupabasePolicyTermsGateway(this._client);
  final SupabaseClient _client;

  Never _rethrow(Object error, StackTrace stack) {
    if (error is PostgrestException &&
        isMissingExtractedColumn(code: error.code, message: error.message)) {
      throw const PolicyTermsColumnMissing();
    }
    throw mapError(error, stack);
  }

  @override
  Future<Map<String, PolicyExtracted>> fetch(String tenantId) async {
    try {
      final rows = await _client
          .from('insurance')
          .select('id, extracted')
          .eq('tenant_id', tenantId);
      return {
        for (final r in rows)
          if (r['extracted'] is Map)
            r['id'] as String: PolicyExtracted.fromJson(
              Map<String, dynamic>.from(r['extracted'] as Map),
            ),
      };
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<void> save(
    String tenantId,
    String policyId,
    PolicyExtracted? x,
  ) async {
    try {
      await _client
          .from('insurance')
          .update({'extracted': x?.toJson()})
          .eq('id', policyId)
          .eq('tenant_id', tenantId);
    } catch (error, stack) {
      _rethrow(error, stack);
    }
  }

  @override
  Future<bool> aiAvailable() async {
    try {
      final res = await _client.functions.invoke(
        'read-policy',
        method: HttpMethod.get,
        queryParameters: const {'ping': '1'},
      );
      final data = res.data;
      return res.status == 200 && data is Map && data['ok'] == true;
    } on Object {
      // Offline, not deployed, or no key: "Read with AI" stays hidden.
      return false;
    }
  }

  @override
  Future<PolicyRead> readWithAi(
    String tenantId,
    List<int> bytes,
    String mimeType,
  ) async {
    try {
      final res = await _client.functions.invoke(
        'read-policy',
        body: {
          'tenant_id': tenantId,
          'data': base64Encode(bytes),
          'mimeType': mimeType,
        },
      );
      final data = res.data;
      if (data is! Map) {
        throw const ValidationFailure('Couldn\'t read that document.');
      }
      return PolicyRead.fromJson(Map<String, dynamic>.from(data));
    } on FunctionException catch (e) {
      if (e is FunctionsFetchException) throw NetworkFailure(cause: e);
      final d = e.details;
      throw ValidationFailure(
        d is Map && d['error'] is String
            ? d['error'] as String
            : 'Couldn\'t read that document.',
        cause: e,
      );
    } catch (error, stack) {
      if (error is Failure) rethrow;
      throw mapError(error, stack);
    }
  }
}

final policyTermsGatewayProvider = Provider<PolicyTermsGateway>(
  (ref) => SupabasePolicyTermsGateway(ref.watch(supabaseClientProvider)),
  name: 'policyTermsGateway',
);

/// The terms per policy id, and whether the column is still missing. Empty
/// (not an error) offline or before the migration.
final policyTermsProvider = FutureProvider<PolicyTermsState>((ref) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null || !ref.watch(isOnlineProvider)) {
    return (map: <String, PolicyExtracted>{}, columnMissing: false);
  }
  try {
    final map = await ref.watch(policyTermsGatewayProvider).fetch(tenantId);
    return (map: map, columnMissing: false);
  } on PolicyTermsColumnMissing {
    return (map: <String, PolicyExtracted>{}, columnMissing: true);
  } on Failure {
    return (map: <String, PolicyExtracted>{}, columnMissing: false);
  }
}, name: 'policyTerms');

/// Whether "Read with AI" shows: the read-policy function answered its ping.
final policyAiAvailableProvider = FutureProvider<bool>((ref) async {
  if (!ref.watch(isOnlineProvider)) return false;
  return ref.watch(policyTermsGatewayProvider).aiAvailable();
}, name: 'policyAiAvailable');

/// Saves terms and reads with AI, for the policy form.
class PolicyTermsWriter {
  PolicyTermsWriter(this._ref);
  final Ref _ref;

  /// Saves a policy's terms. False (no throw) when the column isn't there
  /// yet or the save fails; the policy itself is already saved by then.
  Future<bool> save(String policyId, PolicyExtracted? extracted) async {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) return false;
    try {
      await _ref
          .read(policyTermsGatewayProvider)
          .save(tenantId, policyId, extracted);
      _ref.invalidate(policyTermsProvider);
      return true;
    } on Object {
      return false;
    }
  }

  /// Reads a policy with AI and matches its insurer to the bundled list.
  Future<PolicyRead> readWithAi({
    required List<int> bytes,
    required String mimeType,
  }) async {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    if (!_ref.read(isOnlineProvider)) throw const NetworkFailure();
    final r = await _ref
        .read(policyTermsGatewayProvider)
        .readWithAi(tenantId, bytes, mimeType);
    final catalog = await _ref.read(insurersProvider.future);
    final known = catalog.insurerFor(r.insurer);
    return r.withInsurer(known?.id, known?.name ?? r.insurer);
  }
}

final policyTermsWriterProvider = Provider<PolicyTermsWriter>(
  (ref) => PolicyTermsWriter(ref),
  name: 'policyTermsWriter',
);
