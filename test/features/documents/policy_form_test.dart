import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/documents/domain/policy_form.dart';
import 'package:finroot_mobile/features/documents/domain/policy_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final v = jsonDecode(
    File('test/fixtures/doc_vectors.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final insurers = [
    for (final i in (v['insurers'] as List).cast<Map<String, dynamic>>())
      InsurerAliases.fromJson(i),
  ];
  PolicyRead read(int i) {
    final c = (v['policy'] as List)[i] as Map<String, dynamic>;
    return readPolicyText((c['lines'] as List).cast<String>(), insurers);
  }

  test('a health policy fills every field it found', () {
    final p = policyReadToForm(read(0), '2025-05-01');
    expect(p.category, 'health');
    expect(p.policyName, 'Family Health Optima Insurance Plan');
    expect(p.provider, 'Star Health');
    expect(p.policyNumber, 'P/141111/01/2025/012345');
    expect(p.sumInsured, 500000);
    expect(p.premium, 18432);
    expect(p.paymentFrequency, 'Annual');
    expect(p.payStructure, 'Regular-Pay');
    // No next premium date: cover that renews is due at its end.
    expect(p.dueDate, '2026-04-11');
  });

  test("a life policy's maturity is not a due date", () {
    final p = policyReadToForm(read(1), '2026-01-01');
    expect(p.paymentFrequency, 'Quarterly');
    expect(p.dueDate, '2026-03-28');
    final late = policyReadToForm(read(3), '2026-01-01');
    expect(late.dueDate, isNull);
  });

  test('a motor policy without a product name gets one', () {
    final p = policyReadToForm(read(2), '2025-07-01');
    expect(p.category, 'vehicle');
    expect(p.policyName, 'ICICI Lombard motor cover');
    expect(p.paymentFrequency, isNull);
    expect(p.payStructure, isNull);
  });

  test('extracted terms round-trip as the web stores them', () {
    final x = extractedFrom(read(0), 'device', '2025-05-01T10:00:00.000Z');
    final json = jsonDecode(jsonEncode(x.toJson())) as Map<String, dynamic>;
    expect(json['source'], 'device');
    expect(json['insurer_id'], 'star-health');
    expect(json['start_date'], '2025-04-12');
    expect((json['terms'] as List).first, {
      'key': 'roomRent',
      'label': 'Room rent',
      'value': 'Single private room',
    });
    final back = PolicyExtracted.fromJson(json);
    expect(back.holder, 'Ravi Kumar');
    expect(back.terms, hasLength(6));
  });

  test('reads the read-policy function answer', () {
    final r = PolicyRead.fromJson({
      'insurer': 'max bupa',
      'category': 'health',
      'frequency': 'half-yearly',
      'premium': 12000,
      'sumInsured': '5,00,000',
      'terms': [
        {'key': 'copay', 'label': 'Co-pay', 'value': '10%'},
      ],
    });
    expect(r.category, PolicyCategory.health);
    expect(r.frequency, PolicyFrequency.halfYearly);
    expect(r.sumInsured, 500000);
    expect(r.terms.single.value, '10%');
    expect(policyReadToForm(r, '2025-01-01').paymentFrequency, 'Half-Yearly');
  });
}
