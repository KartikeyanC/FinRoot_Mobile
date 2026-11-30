import 'package:finroot_mobile/core/error/error_mapper.dart';
import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/features/sync/domain/sync_failure_reason.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String reasonFor(String code, String message, [String? details]) =>
    syncFailureReason(
      mapError(
        PostgrestException(message: message, code: code, details: details),
      ),
    );

void main() {
  test('a refused write from a non-admin says to ask for the admin role', () {
    final r = reasonFor(
      '42501',
      'new row violates row-level security policy for table "transactions"',
    );
    expect(r, contains('make you an admin'));
    expect(r, endsWith('(42501)'));
  });

  test('a deleted account, destination account or tracker is named', () {
    expect(
      reasonFor(
        '23503',
        'insert or update on table "transactions" violates foreign key '
            'constraint "transactions_account_id_fkey"',
        'Key (account_id)=(a1) is not present in table "accounts".',
      ),
      startsWith('Its account was deleted.'),
    );
    expect(
      reasonFor(
        '23503',
        'insert or update on table "transactions" violates foreign key '
            'constraint "transactions_transfer_to_account_id_fkey"',
        'Key (transfer_to_account_id)=(a2) is not present in table "accounts".',
      ),
      startsWith('The account it transfers to was deleted.'),
    );
    expect(
      reasonFor(
        '23503',
        'violates foreign key constraint "transactions_tracker_id_fkey"',
      ),
      startsWith('Its tracker was deleted.'),
    );
  });

  test('a transfer without a destination is explained', () {
    expect(
      reasonFor(
        '23514',
        'new row for relation "transactions" violates check constraint '
            '"transactions_transfer_dest_check"',
      ),
      allOf(contains('"to" account'), endsWith('(23514)')),
    );
  });

  test("a database function's own sentence is shown as written", () {
    expect(
      reasonFor('P0001', 'Pick an account that is still open'),
      'Pick an account that is still open (P0001)',
    );
  });

  test('an unknown code keeps what the server said, for reporting', () {
    final r = reasonFor('XX000', 'something odd');
    expect(r, contains('The server said: something odd'));
    expect(r, endsWith('(XX000)'));
  });

  test('a failure without a server cause keeps its own message', () {
    expect(
      syncFailureReason(const NetworkFailure()),
      const NetworkFailure().message,
    );
  });
}
