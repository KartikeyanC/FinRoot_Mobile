import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/documents/domain/insurers.dart';
import 'package:finroot_mobile/features/documents/domain/policy_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mirrors the web's insurers.test.ts, on the bundled asset.
void main() {
  final catalog = InsurerCatalog.fromJson(
    jsonDecode(File('assets/data/insurers.json').readAsStringSync())
        as Map<String, dynamic>,
  );

  test('the web and phone copies are the same file', () {
    final web = File('../_extracted/src/lib/documents/insurers.json');
    if (!web.existsSync()) return; // a checkout without the web app beside it
    expect(
      File('assets/data/insurers.json').readAsBytesSync(),
      web.readAsBytesSync(),
    );
  });

  test('has unique ids, sorted, and claim steps for every kind', () {
    final ids = catalog.insurers.map((i) => i.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
    expect([...ids]..sort(), ids);
    for (final k in [
      catalog.healthCashless,
      catalog.healthReimbursement,
      catalog.lifeDeath,
      catalog.motor,
    ]) {
      expect(k.length, greaterThan(2));
    }
    expect(catalog.asOf, matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
  });

  test('finds insurers by the names on documents, old names included', () {
    expect(
      catalog.insurerFor('Star Health and Allied Insurance Co. Ltd.')?.id,
      'star-health',
    );
    expect(catalog.insurerFor('max bupa')?.name, contains('Niva Bupa'));
    expect(catalog.insurerFor('Some Unknown Mutual'), isNull);
    expect(catalog.insurerFor('  '), isNull);
    expect(
      readPolicyText([
        'LIFE INSURANCE CORPORATION OF INDIA',
        'Policy Number: 123456789',
        'Sum Assured: Rs. 10,00,000',
      ], catalog.aliases).insurerId,
      'lic',
    );
  });

  test('gives health policies two ways to claim', () {
    expect(catalog.stepsFor('health').map((s) => s.title), hasLength(2));
    expect(catalog.stepsFor('life').single.title, 'Claiming on a death');
    expect(catalog.stepsFor('gadget'), isEmpty);
  });

  test('carries the claim ratio IRDAI published', () {
    final acko = catalog.byId('acko')!;
    expect(acko.claimSettlementRatio?.value, 88.62);
    expect(acko.claimSettlementRatio?.basis, 'number of claims');
  });
}
