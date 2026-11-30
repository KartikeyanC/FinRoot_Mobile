import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/error/failure.dart';

/// Why the server refused a queued transaction change, in words a person can
/// act on. Stored on the outbox entry and shown in the sync banner and on the
/// transaction itself. The code in brackets is for reporting the problem.
///
/// `mapError` turns every constraint failure into one generic sentence; the
/// database's own message (which column, which rule) is read here instead.
String syncFailureReason(Failure failure) {
  final cause = failure.cause;
  if (cause is! PostgrestException) return failure.message;
  final code = cause.code ?? '';
  final said = '${cause.message} ${cause.details ?? ''}'.toLowerCase();

  final String why = switch (code) {
    '42501' =>
      "Your role in this workspace can't add or change transactions. "
          'Ask the workspace owner to make you an admin, then tap Retry.',
    // transfer_to_account_id contains "account_id": check it first.
    '23503' when said.contains('transfer_to_account_id') =>
      'The account it transfers to was deleted. '
          'Edit it and pick another account.',
    '23503' when said.contains('account_id') =>
      'Its account was deleted. Edit it and pick another account.',
    '23503' when said.contains('tracker_id') =>
      'Its tracker was deleted. Edit it and change or remove the tracker.',
    '23503' =>
      'Something it points to was deleted. '
          'Edit it and check the account and tracker.',
    '23514' when said.contains('transfer_dest') =>
      'A transfer needs a "to" account, and only a transfer can have one. '
          'Edit it and check the accounts.',
    '23514' =>
      'A detail broke a rule on the server. '
          'Edit it and check the amount, type and accounts.',
    '23502' => 'A required detail is missing. Edit it and fill it in.',
    '22003' => 'The amount is too large.',
    '22P02' || '22007' || '22008' =>
      'A detail is in the wrong format. Edit it and check the amount and date.',
    // Raised by our own database functions with a sentence written for people.
    'P0001' ||
    '22023' when cause.message.trim().isNotEmpty => cause.message.trim(),
    _ => '${failure.message} The server said: ${cause.message.trim()}',
  };
  return code.isEmpty ? why : '$why ($code)';
}
