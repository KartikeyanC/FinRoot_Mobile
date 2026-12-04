import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/review/domain/review_duplicates.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared cases: byte-identical with the web's
/// src/lib/review/reviewDuplicateVectors.json.
void main() {
  final json = jsonDecode(
    File('test/fixtures/review_duplicate_vectors.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  DupRow row(Map<String, dynamic> j) => DupRow(
    id: j['id'] as String,
    type: j['type'] as String,
    amount: (j['amount'] as num).toDouble(),
    day: j['day'] as String,
    account: j['account'] as String?,
    description: j['description'] as String?,
  );

  group('shared vectors', () {
    for (final c in (json['cases'] as List).cast<Map<String, dynamic>>()) {
      test(c['why'] as String, () {
        final a = row(c['a'] as Map<String, dynamic>);
        final b = row(c['b'] as Map<String, dynamic>);
        expect(looksLikeDuplicate(a, b), c['duplicate']);
        // The rule reads the same both ways round.
        expect(looksLikeDuplicate(b, a), c['duplicate']);
      });
    }
  });

  TransactionEntity txn(
    String id,
    String note,
    DateTime at, {
    bool needsReview = false,
  }) => TransactionEntity(
    id: id,
    type: TxnType.expense,
    amount: Money.parse('385'),
    category: 'Transport',
    occurredAt: at,
    description: note,
    needsReview: needsReview,
  );

  test('findDuplicate prefers a confirmed row, then the nearest', () {
    final p = txn('p', 'UBER', DateTime(2026, 12, 3, 10), needsReview: true);
    final otherPending = txn(
      'q',
      'Uber trip',
      DateTime(2026, 12, 3, 10, 1),
      needsReview: true,
    );
    final far = txn('far', 'Uber', DateTime(2026, 12, 3, 20));
    final near = txn('near', 'Uber', DateTime(2026, 12, 3, 11));
    expect(findDuplicate(p, [otherPending, far, near, p])?.id, 'near');
    expect(findDuplicate(p, [otherPending])?.id, 'q');
    expect(
      findDuplicate(p, [txn('x', 'Ola', DateTime(2026, 12, 3, 10))]),
      isNull,
    );
  });
}
