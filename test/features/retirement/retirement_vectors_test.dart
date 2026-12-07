import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/retirement/domain/epf_passbook.dart';
import 'package:finroot_mobile/features/retirement/domain/nps_statement.dart';
import 'package:flutter_test/flutter_test.dart';

/// The EPF and NPS cases of the shared document vectors
/// (test/fixtures/doc_vectors.json, byte-identical to the web's
/// src/lib/documents/docVectors.json); mirrors docVectors.test.ts.
void main() {
  final v = jsonDecode(
    File('test/fixtures/doc_vectors.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  List<String> lines(Map<String, dynamic> c) =>
      (c['lines'] as List).cast<String>();

  group('shared document vectors', () {
    for (final c in (v['epf'] as List).cast<Map<String, dynamic>>()) {
      test('epf: ${c['name']}', () {
        final got = readEpfPassbook(lines(c)).toJson();
        expect(_jsonNumbers(got), _jsonNumbers(c['expect']));
      });
    }
    for (final c in (v['nps'] as List).cast<Map<String, dynamic>>()) {
      test('nps: ${c['name']}', () {
        final got = readNpsStatement(lines(c)).toJson();
        expect(_jsonNumbers(got), _jsonNumbers(c['expect']));
      });
    }
  });

  test('a passbook as one block of text reads the same as its lines', () {
    final c = (v['epf'] as List).first as Map<String, dynamic>;
    expect(
      _jsonNumbers(readEpfPassbook(lines(c).join('\r\n')).toJson()),
      _jsonNumbers(c['expect']),
    );
  });

  test('tells passbooks and NPS statements apart', () {
    final epf = lines((v['epf'] as List).first as Map<String, dynamic>);
    final nps = lines((v['nps'] as List).first as Map<String, dynamic>);
    expect(isEpfPassbookText(epf.join('\n')), isTrue);
    expect(isNpsStatementText(nps.join('\n')), isTrue);
    expect(isNpsStatementText(epf.join('\n')), isFalse);
  });
}

/// Every number as a double, so 500000 (int, from the file) and 500000.0
/// (double, from the reader) compare equal.
Object? _jsonNumbers(Object? x) => switch (x) {
  final num n => n.toDouble(),
  final Map<dynamic, dynamic> m => {
    for (final e in m.entries) e.key: _jsonNumbers(e.value),
  },
  final List<dynamic> l => [for (final e in l) _jsonNumbers(e)],
  _ => x,
};
