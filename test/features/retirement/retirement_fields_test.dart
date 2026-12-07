import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/retirement/domain/epf_passbook.dart';
import 'package:finroot_mobile/features/retirement/domain/nps_statement.dart';
import 'package:finroot_mobile/features/retirement/domain/retirement_fields.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final v = jsonDecode(
    File('test/fixtures/doc_vectors.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  List<String> lines(String kind, int i) =>
      (((v[kind] as List)[i] as Map<String, dynamic>)['lines'] as List)
          .cast<String>();

  test('the kinds, as the web labels them', () {
    expect(kPfKinds.map((k) => k.value), ['epf', 'nps', 'ppf', 'vpf', 'other']);
    expect(kPfKinds.first.label, 'EPF (employer provident fund)');
  });

  test('an EPF passbook fills the PF form', () {
    final r = readEpfPassbook(lines('epf', 0));
    expect(epfUseful(r), isTrue);
    expect(epfFields(r), {
      'pf_kind': 'epf',
      'employee': '136050',
      'employer': '46950',
      'balance': '183000',
      'pension': '62500',
      'uan': '100123456789',
      'member_id': 'MHBAN00123450000012345',
      'as_of': '2025-03-31',
      'name': 'EPF - ACME SOFTWARE PRIVATE LIMITED',
    });
    final noEst = epfFields(readEpfPassbook(lines('epf', 1)));
    expect(noEst['name'], 'EPF - UAN 6789');
    expect(noEst['as_of'], '2025-06-30');
  });

  test('an NPS statement fills the PF form', () {
    final r = readNpsStatement(lines('nps', 0));
    expect(npsUseful(r), isTrue);
    expect(npsFields(r), {
      'pf_kind': 'nps',
      'employer': '0',
      'employee': '400000',
      'balance': '523456.78',
      'xirr': '10.52',
      'pran': '110012345678',
      'name': 'NPS - PRAN 5678',
      'as_of': '2025-03-31',
    });
    final k = npsFields(readNpsStatement(lines('nps', 1)));
    expect(k['tier1'], '210000.5');
    expect(k['tier2'], '15000');
    expect(k['xirr'], '9.8');
  });

  test('nothing useful in other text', () {
    expect(
      epfUseful(readEpfPassbook(['Grocery bill', 'Total 1,234.00'])),
      isFalse,
    );
    expect(npsUseful(readNpsStatement(['Grocery bill'])), isFalse);
  });
}
