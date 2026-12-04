import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/merchants/domain/seed_merchants.dart';
import 'package:flutter_test/flutter_test.dart';

/// The const in lib/ is generated from the web-identical JSON; regenerate with
/// `dart run tool/gen_seed_merchants.dart` when this fails.
void main() {
  test('kSeedMerchants equals test/fixtures/seed_merchants.json', () {
    final json = (jsonDecode(
      File('test/fixtures/seed_merchants.json').readAsStringSync(),
    ) as List).cast<Map<String, dynamic>>();
    expect(kSeedMerchants, hasLength(json.length));
    for (var i = 0; i < json.length; i++) {
      final j = json[i];
      final m = kSeedMerchants[i];
      final at = 'merchant $i (${j['name']})';
      expect(m.name, j['name'], reason: at);
      expect(m.match, j['match'], reason: at);
      expect(m.vpa, j['vpa'], reason: at);
      expect(m.type.name, j['type'], reason: at);
      expect(m.category, j['category'], reason: at);
      expect(m.subcategory, j['subcategory'], reason: at);
      expect(m.logo, j['logo'], reason: at);
      expect(j.keys.toSet(), {
        'name',
        'match',
        'vpa',
        'type',
        'category',
        'subcategory',
        'logo',
      }, reason: at);
    }
  });
}
