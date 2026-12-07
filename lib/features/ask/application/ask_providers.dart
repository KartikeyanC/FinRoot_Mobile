import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/device/device_prefs.dart';
import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/ask_gateway.dart';
import '../domain/ask_chat.dart';

/// Ask FinRoot is switched on: deployed with its key and migrated (ping).
final askAvailableProvider = FutureProvider<bool>((ref) async {
  if (!ref.watch(isSignedInProvider) || !ref.watch(isOnlineProvider)) {
    return false;
  }
  return ref.watch(askGatewayProvider).available();
}, name: 'askAvailable');

final askQuotaProvider = FutureProvider<AskQuota?>((ref) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return null;
  if (!(await ref.watch(askAvailableProvider.future))) return null;
  return ref.watch(askGatewayProvider).quota(tenantId);
}, name: 'askQuota');

class AskState {
  const AskState({
    this.entries = const [],
    this.busy = false,
    this.error,
    this.errorCode,
    this.quota,
  });

  final List<AskEntry> entries;
  final bool busy;
  final String? error;
  final String? errorCode;

  /// The latest quota from an answer (newer than [askQuotaProvider]).
  final AskQuota? quota;
}

/// The conversation for the current workspace, kept on this device only.
class AskController extends Notifier<AskState> {
  String? _tenantId;

  String _key(String tenantId) => '$kAskHistoryPrefix$tenantId';

  @override
  AskState build() {
    _tenantId = ref.watch(currentTenantIdProvider);
    final tenantId = _tenantId;
    if (tenantId == null) return const AskState();
    final prefs = ref.read(sharedPreferencesProvider);
    return AskState(entries: decodeHistory(prefs.getString(_key(tenantId))));
  }

  void _keep(List<AskEntry> entries) {
    final tenantId = _tenantId;
    if (tenantId == null) return;
    final prefs = ref.read(sharedPreferencesProvider);
    if (entries.isEmpty) {
      prefs.remove(_key(tenantId));
    } else {
      prefs.setString(_key(tenantId), encodeHistory(entries));
    }
  }

  Future<void> ask(String question) async {
    final q = question.trim();
    final tenantId = _tenantId;
    if (q.isEmpty || tenantId == null || state.busy) return;
    final next = [
      ...state.entries,
      AskEntry(fromMe: true, blocks: [AskBlock.text(q)], at: DateTime.now()),
    ];
    state = AskState(entries: next, busy: true, quota: state.quota);
    _keep(next);
    try {
      final reply = await ref
          .read(askGatewayProvider)
          .ask(tenantId, toMessages(next));
      final withReply = [
        ...next,
        AskEntry(fromMe: false, blocks: reply.blocks, at: DateTime.now()),
      ];
      _keep(withReply);
      state = AskState(entries: withReply, quota: reply.quota ?? state.quota);
    } on AskRefused catch (e) {
      state = AskState(
        entries: next,
        error: e.message,
        errorCode: e.code,
        quota: e.quota ?? state.quota,
      );
    } on NetworkFailure {
      state = AskState(
        entries: next,
        error: "You're offline. Try again when you're connected.",
        quota: state.quota,
      );
    } on Object {
      state = AskState(
        entries: next,
        error: "The assistant couldn't answer just now. Try again in a moment.",
        quota: state.quota,
      );
    }
  }

  void clear() {
    _keep(const []);
    state = const AskState();
  }
}

final askControllerProvider = NotifierProvider<AskController, AskState>(
  AskController.new,
  name: 'askController',
);
