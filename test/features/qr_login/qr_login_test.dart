import 'package:finroot_mobile/features/qr_login/data/qr_login_gateway.dart';
import 'package:finroot_mobile/features/qr_login/domain/qr_login.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The phone's side of QR sign-in (R4, 0.1.47): reading the website's code,
/// saying what went wrong in words, and staying hidden until the server side
/// is switched on. The server's rules: web supabase/functions/qr-login.

const _id = '3f2b1c9e-8a7d-4e6f-9b0a-1c2d3e4f5a6b';

class _Invoker implements QrLoginInvoker {
  _Invoker(this.reply);
  final QrLoginReply Function(Map<String, Object?> body) reply;
  final calls = <Map<String, Object?>>[];

  @override
  Future<QrLoginReply> invoke(Map<String, Object?> body) async {
    calls.add(body);
    return reply(body);
  }
}

Future<bool> _available(QrLoginInvoker invoker) async {
  final container = ProviderContainer(
    overrides: [qrLoginInvokerProvider.overrideWithValue(invoker)],
  );
  addTearDown(container.dispose);
  return container.read(qrLoginAvailableProvider.future);
}

void main() {
  group('parseQrLoginText', () {
    test("reads the website's code, as the server's parseQrText does", () {
      expect(
        parseQrLoginText('finroot-login:$_id:K7P2X9QM'),
        const QrLoginCode(_id, 'K7P2X9QM'),
      );
      expect(
        parseQrLoginText('  finroot-login:${_id.toUpperCase()}:K7P2X9QM \n'),
        const QrLoginCode(_id, 'K7P2X9QM'),
      );
    });

    test('ignores anything else', () {
      for (final text in [
        'https://example.com',
        'upi://pay?pa=someone@bank',
        'finroot-login:$_id',
        'finroot-login:$_id:k7p2x9qm',
        'finroot-login:$_id:K7P2X9QM:extra',
        'finroot-login:123:K7P2X9QM',
      ]) {
        expect(parseQrLoginText(text), isNull, reason: text);
      }
    });
  });

  test('a failed call is said in words', () {
    expect(qrLoginMessage(401, null), qrSignInAgain);
    expect(qrLoginMessage(404, {'error': 'expired'}), qrExpired);
    expect(qrLoginMessage(404, {'error': 'not_found'}), qrNotValid);
    expect(qrLoginMessage(409, {'error': 'used'}), qrUsed);
    // A 404 without the function's own error: the function isn't there.
    expect(qrLoginMessage(404, null), qrSwitchedOff);
    expect(qrLoginMessage(0, null), qrSwitchedOff);
  });

  test('look shows which computer is asking; decide sends the choice', () async {
    final invoker = _Invoker(
      (body) => body['action'] == 'look'
          ? (status: 200, data: {'device': 'Chrome on Windows'})
          : (status: 200, data: {'ok': true}),
    );
    final service = QrLoginService(invoker);
    const code = QrLoginCode(_id, 'K7P2X9QM');

    final request = await service.look(code);
    expect(request.device, 'Chrome on Windows');
    await service.decide(code, approve: true);
    await service.decide(code, approve: false);
    expect(invoker.calls.map((c) => c['action']), ['look', 'approve', 'deny']);
    expect(invoker.calls.every((c) => c['id'] == _id), isTrue);
  });

  test('a refused decision is a QrLoginProblem with words', () async {
    final service = QrLoginService(
      _Invoker((_) => (status: 409, data: {'error': 'used'})),
    );
    await expectLater(
      service.decide(const QrLoginCode(_id, 'K7P2X9QM'), approve: true),
      throwsA(
        isA<QrLoginProblem>().having((p) => p.message, 'message', qrUsed),
      ),
    );
  });

  group('switched on?', () {
    test('only when the ping answers ok', () async {
      final invoker = _Invoker((_) => (status: 200, data: {'ok': true}));
      expect(await _available(invoker), isTrue);
      expect(invoker.calls.single, {'action': 'ping'});
    });

    test('no table yet, no function, or no answer: hidden', () async {
      expect(
        await _available(_Invoker((_) => (status: 200, data: {'ok': false}))),
        isFalse,
      );
      expect(
        await _available(_Invoker((_) => (status: 404, data: null))),
        isFalse,
      );
      expect(await _available(_Invoker((_) => (status: 0, data: null))), isFalse);
    });

    test('a call that throws is a no, not an error', () async {
      expect(await _available(_Invoker((_) => throw StateError('x'))), isFalse);
    });
  });
}
