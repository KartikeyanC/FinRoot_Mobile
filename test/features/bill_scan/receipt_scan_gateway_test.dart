import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/features/bill_scan/data/receipt_scan_gateway.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  FunctionException fail(int status, [Object? details]) =>
      FunctionException(status: status, details: details);

  test("the server's sentence shows when the scan service fails", () {
    // e.g. the Gemini model was retired: the function answers 503 in words.
    final f = receiptScanFailure(
      fail(503, {
        'error': "Bill scan's reading service isn't available right now. Try again later.",
      }),
    );
    expect(f, isA<ValidationFailure>());
    expect(f.message, contains("isn't available right now"));

    expect(
      receiptScanFailure(
        fail(502, {'error': 'The scanning service had a problem.'}),
      ).message,
      'The scanning service had a problem.',
    );
  });

  test('a server error with no sentence stays the generic one', () {
    expect(receiptScanFailure(fail(500)), isA<UnexpectedFailure>());
    expect(
      receiptScanFailure(fail(503, {'error': '  '})),
      isA<UnexpectedFailure>(),
    );
  });

  test('busy, unreadable and access answers keep their own wording', () {
    expect(
      receiptScanFailure(
        fail(429, {'error': 'The scanning service is busy right now.'}),
      ).message,
      contains('busy'),
    );
    expect(receiptScanFailure(fail(422)).message, contains('clearer photo'));
    expect(receiptScanFailure(fail(403)), isA<PermissionFailure>());
    expect(receiptScanFailure(fail(401)), isA<AuthFailure>());
  });
}
