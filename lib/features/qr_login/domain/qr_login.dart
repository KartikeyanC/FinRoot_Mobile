/// Signing in on the website by scanning its QR code with the phone (R4,
/// 0.1.47, Fold-parity #59). The website shows `finroot-login:<id>:<code>`;
/// the phone, already signed in, looks the request up and approves or denies
/// it through the `qr-login` Edge Function. Protocol and parse rule: the
/// web's `supabase/functions/qr-login/handler.ts` (`parseQrText`).
library;

const qrLoginPrefix = 'finroot-login:';

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);
final _code = RegExp(r'^[A-Z2-9]{6,16}$');

/// One scanned sign-in request.
class QrLoginCode {
  const QrLoginCode(this.id, this.code);
  final String id;
  final String code;

  @override
  bool operator ==(Object other) =>
      other is QrLoginCode && other.id == id && other.code == code;

  @override
  int get hashCode => Object.hash(id, code);

  @override
  String toString() => 'QrLoginCode($id, $code)';
}

/// Reads `finroot-login:<id>:<code>`; null for anything else. The id is
/// lower-cased, as the server stores it.
QrLoginCode? parseQrLoginText(String text) {
  final t = text.trim();
  if (!t.startsWith(qrLoginPrefix)) return null;
  final parts = t.substring(qrLoginPrefix.length).split(':');
  if (parts.length != 2) return null;
  final [id, code] = parts;
  if (!_uuid.hasMatch(id) || !_code.hasMatch(code)) return null;
  return QrLoginCode(id.toLowerCase(), code);
}

/// What `look` answers: the computer asking, and when.
class QrLoginRequest {
  const QrLoginRequest({required this.device, this.createdAt, this.expiresAt});

  /// "Chrome on Windows"; "A web browser" when the server could not tell.
  final String device;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  static QrLoginRequest fromJson(Object? data) {
    final m = data is Map ? data : const <String, Object?>{};
    final device = m['device'];
    return QrLoginRequest(
      device: device is String && device.trim().isNotEmpty
          ? device.trim()
          : 'A web browser',
      createdAt: _time(m['createdAt']),
      expiresAt: _time(m['expiresAt']),
    );
  }

  static DateTime? _time(Object? v) =>
      v is String ? DateTime.tryParse(v)?.toLocal() : null;
}

/// A sign-in step that did not work, said for the person.
class QrLoginProblem implements Exception {
  const QrLoginProblem(this.message);
  final String message;

  @override
  String toString() => message;
}

const qrNotACode = "That isn't a FinRoot sign-in code.";
const qrSignInAgain = 'Sign in again on this phone, then scan.';
const qrExpired = 'That code has expired. Show a new one on the computer.';
const qrNotValid = "That code isn't valid. Show a new one on the computer.";
const qrUsed = 'That code was already used.';
const qrSwitchedOff = "The website can't take phone sign-in yet.";
const qrApproved = 'Approved. The computer will sign in in a moment.';
const qrDenied = 'Denied. Nobody was signed in.';
const qrWarning =
    'Only approve if you are signing in on a computer in front of you right '
    'now.';

/// What a failed `qr-login` call means to the person. [status] 0 is a call
/// that never got an answer. A 404 without the function's own `error` is the
/// function not being there yet.
String qrLoginMessage(int status, Object? data) {
  final error = data is Map ? data['error'] : null;
  return switch (status) {
    401 => qrSignInAgain,
    404 when error == 'expired' => qrExpired,
    404 when error == 'not_found' => qrNotValid,
    409 => qrUsed,
    _ => qrSwitchedOff,
  };
}

/// "Asked 12 seconds ago", "Asked 2 minutes ago", for [createdAt] at [now].
String askedAgo(DateTime? createdAt, DateTime now) {
  if (createdAt == null) return 'Asked just now';
  final s = now.difference(createdAt).inSeconds;
  if (s < 5) return 'Asked just now';
  if (s < 60) return 'Asked $s seconds ago';
  final m = s ~/ 60;
  return 'Asked $m ${m == 1 ? 'minute' : 'minutes'} ago';
}
