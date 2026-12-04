import 'dart:convert';

import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/merchants/domain/merchant_rule.dart';
import 'package:finroot_mobile/features/upi_pay/data/shop_memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('reads one workspace\'s old entries, UPI ids lower-cased', () async {
    SharedPreferences.setMockInitialValues({
      LegacyShopMemory.prefsKey: jsonEncode({
        't1|Shop@OKAXIS': 'Shopping',
        't1|kirana@ybl': 'Food & Dining',
        't2|shop@okaxis': 'Business',
      }),
    });
    final prefs = await SharedPreferences.getInstance();

    expect(LegacyShopMemory.entriesFor(prefs, 't1'), {
      'shop@okaxis': 'Shopping',
      'kirana@ybl': 'Food & Dining',
    });
    expect(LegacyShopMemory.entriesFor(prefs, 't3'), isEmpty);
    expect(LegacyShopMemory.entriesFor(null, 't1'), isEmpty);

    expect(LegacyShopMemory.isMigrated(prefs, 't1'), isFalse);
    await LegacyShopMemory.markMigrated(prefs, 't1');
    expect(LegacyShopMemory.isMigrated(prefs, 't1'), isTrue);
    expect(LegacyShopMemory.isMigrated(prefs, 't2'), isFalse);
  });

  test('broken JSON reads as nothing', () async {
    SharedPreferences.setMockInitialValues({
      LegacyShopMemory.prefsKey: '{not json',
    });
    final prefs = await SharedPreferences.getInstance();
    expect(LegacyShopMemory.entriesFor(prefs, 't1'), isEmpty);
  });

  test('entries become vpa rules in the web\'s category names', () {
    const existing = MerchantRule(
      id: 'keep',
      kind: MerchantRuleKind.vpa,
      patterns: ['kirana@ybl'],
      category: 'Housing & Utilities',
      updatedAt: '2026-12-01T00:00:00.000Z',
    );
    var n = 0;
    final rules = withShopMemory(
      [existing],
      {'shop@okaxis': 'Shopping', 'kirana@ybl': 'Food & Dining'},
      now: DateTime.utc(2026, 12, 4),
      newId: () => 'new${n++}',
    );

    expect(rules, hasLength(2));
    expect(rules.first, same(existing), reason: 'a rule already covers it');
    final added = rules.last;
    expect(added.id, 'new0');
    expect(added.kind, MerchantRuleKind.vpa);
    expect(added.patterns, ['shop@okaxis']);
    expect(added.category, 'Shopping & Personal');
    expect(added.type, TxnType.expense);
    expect(added.name, isNull);
    expect(added.updatedAt, '2026-12-04T00:00:00.000Z');
  });
}
