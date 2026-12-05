import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/search/domain/plain_query.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared cases: byte-identical with the web's
/// src/lib/search/plainQueryVectors.json.
void main() {
  final json =
      jsonDecode(
            File('test/fixtures/plain_query_vectors.json').readAsStringSync(),
          )
          as Map<String, dynamic>;
  final today = json['today'] as String;
  double? n(Object? v) => (v as num?)?.toDouble();
  SearchRow row(Map<String, dynamic> r) => (
    type: r['type'] as String,
    amount: (r['amount'] as num).toDouble(),
    day: r['day'] as String,
    text: r['text'] as String,
    bookmarked: r['bookmarked'] as bool,
  );

  group('shared plain-language vectors', () {
    for (final c in (json['parse'] as List).cast<Map<String, dynamic>>()) {
      test('reads "${c['q']}"', () {
        final q = parsePlainQuery(c['q'] as String, today);
        expect(q.words, c['words']);
        expect(q.min, n(c['min']));
        expect(q.max, n(c['max']));
        expect(q.from, c['from']);
        expect(q.to, c['to']);
        expect(q.type, c['type']);
        expect(q.bookmarked, c['bookmarked']);
        expect(q.labels, c['labels']);
      });
    }
    final rows = (json['rows'] as List).cast<Map<String, dynamic>>();
    for (final c in (json['match'] as List).cast<Map<String, dynamic>>()) {
      test('"${c['q']}" finds ${(c['ids'] as List).join(', ')}', () {
        final q = parsePlainQuery(c['q'] as String, today);
        expect(
          [
            for (final r in rows)
              if (matchesPlainQuery(row(r), q)) r['id'],
          ],
          c['ids'],
        );
      });
    }
    for (final c in (json['rupees'] as List).cast<Map<String, dynamic>>()) {
      test('rupees ${c['n']}', () => expect(rupees(c['n'] as num), c['text']));
    }
  });

  test('an empty box asks for nothing', () {
    expect(parsePlainQuery('  ', '2026-12-05').isEmpty, isTrue);
    expect(parsePlainQuery('the', '2026-12-05').isEmpty, isTrue);
    expect(parsePlainQuery('bookmarked', '2026-12-05').isEmpty, isFalse);
  });

  test('totals money out and in, transfers only counted', () {
    final t = queryTotals([
      (type: 'expense', amount: 100.1),
      (type: 'expense', amount: 200.2),
      (type: 'income', amount: 50),
      (type: 'transfer', amount: 999),
    ]);
    expect((t.count, t.moneyOut, t.moneyIn), (4, 300.3, 50));
  });
}
