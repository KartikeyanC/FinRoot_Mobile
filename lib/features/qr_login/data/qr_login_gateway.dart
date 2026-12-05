import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/providers/providers.dart';
import '../domain/qr_login.dart';

/// One answer from the `qr-login` Edge Function: its HTTP [status] (0 when
/// the call never got an answer) and its JSON body.
typedef QrLoginReply = ({int status, Object? data});

/// Calls `qr-login` with the signed-in person's session. Tests replace it.
abstract interface class QrLoginInvoker {
  Future<QrLoginReply> invoke(Map<String, Object?> body);
}

class SupabaseQrLoginInvoker implements QrLoginInvoker {
  SupabaseQrLoginInvoker(this._client);
  final SupabaseClient _client;

  @override
  Future<QrLoginReply> invoke(Map<String, Object?> body) async {
    try {
      final res = await _client.functions.invoke('qr-login', body: body);
      return (status: res.status, data: res.data);
    } on FunctionsFetchException {
      return (status: 0, data: null);
    } on FunctionException catch (e) {
      return (status: e.status, data: e.details);
    } catch (_) {
      return (status: 0, data: null);
    }
  }
}

final qrLoginInvokerProvider = Provider<QrLoginInvoker>(
  (ref) => SupabaseQrLoginInvoker(ref.watch(supabaseClientProvider)),
  name: 'qrLoginInvoker',
);

/// The phone's three steps: look a scanned request up, then approve or deny
/// it. Every failure is a [QrLoginProblem] with words for the person.
class QrLoginService {
  QrLoginService(this._invoker);
  final QrLoginInvoker _invoker;

  Future<QrLoginRequest> look(QrLoginCode c) async {
    final r = await _invoker.invoke({
      'action': 'look',
      'id': c.id,
      'code': c.code,
    });
    if (r.status != 200 || r.data is! Map) {
      throw QrLoginProblem(qrLoginMessage(r.status, r.data));
    }
    return QrLoginRequest.fromJson(r.data);
  }

  /// Approves ([approve]) or denies the request.
  Future<void> decide(QrLoginCode c, {required bool approve}) async {
    final r = await _invoker.invoke({
      'action': approve ? 'approve' : 'deny',
      'id': c.id,
      'code': c.code,
    });
    final data = r.data;
    if (r.status != 200 || data is! Map || data['ok'] != true) {
      throw QrLoginProblem(qrLoginMessage(r.status, data));
    }
  }
}

final qrLoginServiceProvider = Provider<QrLoginService>(
  (ref) => QrLoginService(ref.watch(qrLoginInvokerProvider)),
  name: 'qrLoginService',
);

/// Whether the server side of QR sign-in is switched on: `qr-login` answers
/// its ping with `{ok: true}` only once its table exists. Asked once per run;
/// any failure is "no", never an error (so nothing retries in the background).
/// Until it says yes, More hides "Sign in on a computer", as the website
/// hides "Sign in with your phone".
final qrLoginAvailableProvider = FutureProvider<bool>((ref) async {
  try {
    final r = await ref
        .watch(qrLoginInvokerProvider)
        .invoke(const {'action': 'ping'});
    final data = r.data;
    return r.status == 200 && data is Map && data['ok'] == true;
  } on Object {
    return false;
  }
}, name: 'qrLoginAvailable');
