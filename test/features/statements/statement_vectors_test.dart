import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:finroot_mobile/features/statements/domain/pdf_writer.dart';
import 'package:finroot_mobile/features/statements/domain/share_crypto.dart';
import 'package:finroot_mobile/features/statements/domain/statement_ledger.dart';
import 'package:finroot_mobile/features/statements/domain/statement_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared statement vectors. test/fixtures/statement_vectors.json is
/// byte-identical to the web's src/lib/statements/statementVectors.json; this
/// mirrors statementVectors.test.ts. The PDF must be the same bytes.
void main() {
  final v = jsonDecode(
    File('test/fixtures/statement_vectors.json').readAsStringSync(),
  ) as Map<String, dynamic>;

  Uint8List hex(String s) => Uint8List.fromList([
    for (var i = 0; i < s.length; i += 2)
      int.parse(s.substring(i, i + 2), radix: 16),
  ]);
  String toHex(List<int> b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  test('the web and phone copies are the same file', () {
    final web = File('../_extracted/src/lib/statements/statementVectors.json');
    if (!web.existsSync()) return; // a checkout without the web app beside it
    expect(
      File('test/fixtures/statement_vectors.json').readAsBytesSync(),
      web.readAsBytesSync(),
    );
  });

  group('shared statement vectors', () {
    final l = v['ledger'] as Map<String, dynamic>;
    final st = buildStatement(
      l['accountId'] as String,
      (l['openingBalance'] as num).toDouble(),
      [
        for (final t in (l['txns'] as List).cast<Map<String, dynamic>>())
          LedgerTxn.fromJson(t),
      ],
      l['from'] as String,
      l['to'] as String,
    );

    test('builds the ledger', () {
      expect(_jsonNumbers(st.toJson()), _jsonNumbers(l['expect']));
    });

    test('formats money the Indian way', () {
      for (final pair in (v['money'] as List).cast<List<dynamic>>()) {
        expect(moneyText((pair[0] as num).toDouble()), pair[1]);
      }
    });

    test('writes the same PDF bytes', () {
      final p = v['pdf'] as Map<String, dynamic>;
      final header = StatementHeader.fromJson(
        p['header'] as Map<String, dynamic>,
      );
      final pdf = statementPdf(st, header);
      expect(pdf.length, p['bytes']);
      expect(sha256.convert(pdf).toString(), p['sha256']);
      final many = st.copyWith(
        rows: [
          for (var i = 0; i < (p['manyRows'] as int); i++)
            st.rows[i % st.rows.length].copyWith(description: 'Row ${i + 1}'),
        ],
      );
      expect(
        sha256.convert(statementPdf(many, header)).toString(),
        p['manySha256'],
      );
    });

    test('locks to the same bytes and opens them', () {
      final c = v['crypto'] as Map<String, dynamic>;
      final iterations = c['iterations'] as int;
      final password = c['password'] as String;
      final locked = lockFile(
        Uint8List.fromList(utf8.encode(c['plain'] as String)),
        password,
        salt: hex(c['saltHex'] as String),
        nonce: hex(c['nonceHex'] as String),
        iterations: iterations,
      );
      expect(toHex(locked), c['lockedHex']);
      final opened = openFile(
        hex(c['lockedHex'] as String),
        password,
        iterations: iterations,
      );
      expect(utf8.decode(opened), c['plain']);
      expect(
        () => openFile(
          hex(c['lockedHex'] as String),
          'wrong',
          iterations: iterations,
        ),
        throwsA(isA<WrongPasswordError>()),
      );
    });
  });

  group('statement helpers', () {
    test('keeps PDF text printable', () {
      expect(pdfSafe('₹500 · Café “x” — y'), 'Rs 500 - Cafe "x" - y');
      expect(pdfSafe('日本'), '??');
      expect(
        fitText(
          'A very long description that will not fit',
          60,
          9,
        ).endsWith('...'),
        isTrue,
      );
    });

    test('drops accents as NFKD would, one "?" per code point', () {
      expect(pdfSafe('Ångström Željko Œuvre'), 'Angstrom Zeljko ?uvre');
      expect(pdfSafe('é'), 'e');
      expect(pdfSafe('Ĳ'), 'IJ');
      expect(pdfSafe('a😀b'), 'a?b');
    });

    test('makes readable passwords and round-trips links', () {
      expect(
        makeSharePassword(),
        matches(RegExp(r'^[a-z2-9]{4}(-[a-z2-9]{4}){3}$')),
      );
      const url =
          'https://x.supabase.co/storage/v1/object/sign/statement-shares/t/a.bin?token=ab.cd_ef';
      expect(fromBase64Url(toBase64Url(url)), url);
      expect(isLockedFile(Uint8List(10)), isFalse);
    });
  });
}

/// Every number as a double, so 51000 (int, from the file) and 51000.0
/// (double, from the ledger) compare equal.
Object? _jsonNumbers(Object? x) => switch (x) {
  final num n => n.toDouble(),
  final Map<dynamic, dynamic> m => {
    for (final e in m.entries) e.key: _jsonNumbers(e.value),
  },
  final List<dynamic> l => [for (final e in l) _jsonNumbers(e)],
  _ => x,
};
