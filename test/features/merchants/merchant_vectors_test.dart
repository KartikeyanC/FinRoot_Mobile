import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/merchants/domain/merchant_engine.dart';
import 'package:flutter_test/flutter_test.dart';

/// Every case in the shared vectors file (byte-identical to the web's
/// src/lib/merchant/merchantVectors.json) through cleanPayee + suggest.
void main() {
  final vectors = (jsonDecode(
    File('test/fixtures/merchant_vectors.json').readAsStringSync(),
  ) as List).cast<Map<String, dynamic>>();

  test('the vectors file has the cases', () {
    expect(vectors.length, greaterThanOrEqualTo(40));
  });

  for (var i = 0; i < vectors.length; i++) {
    final v = vectors[i];
    final description = v['description'] as String;
    test('vector $i: "$description" (${v['type']})', () {
      final type = TxnType.fromWire(v['type'] as String);
      final rules = parseMerchantRules({
        'rules': v['rules'] ?? const <Object>[],
      });
      final cleaned = cleanPayee(description);
      final s = suggest(description: description, type: type, rules: rules);
      final expect_ = v['expect'] as Map<String, dynamic>;
      final got = {
        'payee': s?.payee ?? cleaned.payee,
        'cleaned': cleaned.payee,
        'vpa': cleaned.vpa,
        'category': s?.category,
        'subcategory': s?.subcategory,
        'source': s?.source.name,
        'special': s?.special?.name,
        'ruleId': s?.ruleId,
      };
      for (final key in expect_.keys) {
        expect(got.containsKey(key), isTrue, reason: 'unknown key $key');
        expect(got[key], expect_[key], reason: key);
      }
    });
  }
}
