import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../domain/ask_chat.dart';

/// A refusal from ai-chat in its own words; [code] is `plan`, `cap` or `off`.
class AskRefused implements Exception {
  const AskRefused(this.message, {this.code, this.quota});
  final String message;
  final String? code;
  final AskQuota? quota;
  @override
  String toString() => message;
}

/// Ask FinRoot (R8): the `ai-chat` edge function.
abstract interface class AskGateway {
  Future<bool> available();
  Future<AskQuota?> quota(String tenantId);
  Future<({List<AskBlock> blocks, AskQuota? quota})> ask(
    String tenantId,
    List<Map<String, String>> messages,
  );
}

final askGatewayProvider = Provider<AskGateway>(
  (ref) => SupabaseAskGateway(ref.watch(supabaseClientProvider)),
  name: 'askGateway',
);

class SupabaseAskGateway implements AskGateway {
  SupabaseAskGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<bool> available() async {
    try {
      final res = await _client.functions
          .invoke(
            'ai-chat',
            method: HttpMethod.get,
            queryParameters: const {'ping': '1'},
          )
          .timeout(const Duration(seconds: 10));
      return res.status == 200 && isAskLive(res.data);
    } on Object {
      // Offline, not deployed, no key, or not migrated: Ask stays hidden.
      return false;
    }
  }

  @override
  Future<AskQuota?> quota(String tenantId) async {
    try {
      final res = await _client.functions.invoke(
        'ai-chat',
        method: HttpMethod.get,
        queryParameters: {'quota': '1', 'tenant_id': tenantId},
      );
      return quotaFrom(res.data);
    } on Object {
      return null;
    }
  }

  @override
  Future<({List<AskBlock> blocks, AskQuota? quota})> ask(
    String tenantId,
    List<Map<String, String>> messages,
  ) async {
    try {
      final res = await _client.functions.invoke(
        'ai-chat',
        body: {'tenant_id': tenantId, 'messages': messages},
      );
      final reply = parseReply(res.data);
      if (reply == null) {
        throw const AskRefused('The answer came back empty. Try asking another way.');
      }
      return reply;
    } on FunctionException catch (e) {
      if (e is FunctionsFetchException) throw NetworkFailure(cause: e);
      final d = e.details;
      final text = d is Map && d['error'] is String && e.status != 401 && e.status != 403
          ? d['error'] as String
          : "The assistant couldn't answer just now. Try again in a moment.";
      throw AskRefused(
        text,
        code: d is Map && d['code'] is String ? d['code'] as String : null,
        quota: quotaFrom(d),
      );
    }
  }
}
