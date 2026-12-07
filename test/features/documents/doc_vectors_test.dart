import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/documents/domain/doc_text.dart';
import 'package:finroot_mobile/features/documents/domain/policy_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared document vectors. test/fixtures/doc_vectors.json is
/// byte-identical to the web's src/lib/documents/docVectors.json; this mirrors
/// docVectors.test.ts (the EPF and NPS cases run in
/// test/features/retirement/retirement_vectors_test.dart).
void main() {
  final v = jsonDecode(
    File('test/fixtures/doc_vectors.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final insurers = [
    for (final i in (v['insurers'] as List).cast<Map<String, dynamic>>())
      InsurerAliases.fromJson(i),
  ];
  List<String> lines(Map<String, dynamic> c) =>
      (c['lines'] as List).cast<String>();

  test('the web and phone copies are the same file', () {
    final web = File('../_extracted/src/lib/documents/docVectors.json');
    if (!web.existsSync()) return; // a checkout without the web app beside it
    expect(
      File('test/fixtures/doc_vectors.json').readAsBytesSync(),
      web.readAsBytesSync(),
    );
  });

  group('shared document vectors', () {
    for (final c in (v['policy'] as List).cast<Map<String, dynamic>>()) {
      test('policy: ${c['name']}', () {
        final got = readPolicyText(lines(c), insurers).toJson();
        expect(_jsonNumbers(got), _jsonNumbers(c['expect']));
      });
    }
  });

  group('docText', () {
    test('reads Indian amounts and skips dates, years and percentages', () {
      expect(
        amountsIn('Rs. 1,23,456.50/- on 01/04/2025 in 2025 at 12%')
            .map((a) => a.value),
        [123456.5],
      );
      expect(amountsIn('Cover 5 Lakh, top-up 1.5 crore').map((a) => a.value), [
        500000,
        15000000,
      ]);
    });

    test('reads day-first dates in several spellings', () {
      expect(
        datesIn(
          '12/04/2025, 28-Mar-2019, 5th January 2024, March 3, 2022, 2025-06-01',
        ).map((d) => d.iso),
        ['2025-04-12', '2019-03-28', '2024-01-05', '2022-03-03', '2025-06-01'],
      );
      expect(datesIn('31/02/2025'), isEmpty);
    });

    test('says when a read is worth showing', () {
      final first = (v['policy'] as List).first as Map<String, dynamic>;
      expect(policyReadUseful(readPolicyText(lines(first), insurers)), isTrue);
      expect(
        policyReadUseful(readPolicyText(['Grocery bill', 'Total 1,234.00'])),
        isFalse,
      );
    });

    test('prints numbers as JavaScript does', () {
      expect(jsNumberText(40), '40');
      expect(jsNumberText(40.0), '40');
      expect(jsNumberText(1.5), '1.5');
      expect(jsNumberText(-0.0), '0');
      expect(jsRound(-2.5), -2);
      expect(jsRound(2.5), 3);
    });
  });
}

/// A decoded JSON value with every number as a double, so 500000 (int, from
/// the file) and 500000.0 (double, from the reader) compare equal.
Object? _jsonNumbers(Object? x) => switch (x) {
  final num n => n.toDouble(),
  final Map<dynamic, dynamic> m => {
    for (final e in m.entries) e.key: _jsonNumbers(e.value),
  },
  final List<dynamic> l => [for (final e in l) _jsonNumbers(e)],
  _ => x,
};
