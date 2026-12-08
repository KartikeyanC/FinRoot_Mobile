import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/credit/application/credit_providers.dart';
import 'package:finroot_mobile/features/credit/domain/credit_report.dart';
import 'package:finroot_mobile/features/credit/domain/credit_store.dart';
import 'package:finroot_mobile/features/credit/presentation/credit_screen.dart';
import 'package:finroot_mobile/features/debts/debts.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Gw implements DebtsGateway {
  final debts = <Map<String, dynamic>>[];
  final reminders = <Map<String, dynamic>>[];

  @override
  Future<List<Map<String, dynamic>>> fetch(String tenantId) async => debts;
  @override
  Future<void> insertDebt(Map<String, dynamic> row) async => debts.add(row);
  @override
  Future<void> insertReminders(List<Map<String, dynamic>> rows) async =>
      reminders.addAll(rows);
  @override
  Future<void> setInstallments(
    String t,
    String d,
    List<Map<String, dynamic>> i,
  ) async {}
  @override
  Future<void> updateDebt(String t, String d, Map<String, dynamic> p) async {}
  @override
  Future<void> deleteDebt(String t, String d) async {}
  @override
  Future<void> deleteOpenReminders(String t, String d) async {}
  @override
  Future<void> deleteReminders(String t, List<String> ids) async {}
  @override
  Future<void> updateReminder(
    String t,
    String id,
    Map<String, dynamic> p,
  ) async {}
}

/// The CIBIL and Experian vector reports saved as one setting: an HDFC home
/// loan (EMI and tenure), an SBI car loan (EMI, no tenure), a Kotak personal
/// loan (no EMI, 4,250 overdue), an ICICI card and a closed Bajaj loan.
CreditReportSetting _report() {
  final v = jsonDecode(
    File('test/fixtures/credit_vectors.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final reports = (v['reports'] as List).cast<Map<String, dynamic>>();
  final cibil = CreditReportRead.fromJson(
    reports[0]['expect'] as Map<String, dynamic>,
  );
  final experian = CreditReportRead.fromJson(
    reports[1]['expect'] as Map<String, dynamic>,
  );
  return withReport(
    null,
    CreditReportRead(
      bureau: 'cibil',
      score: 762,
      reportDate: '2026-12-02',
      accounts: [...cibil.accounts, ...experian.accounts],
    ),
    'upload',
    '2026-12-08T05:00:00.000Z',
  );
}

Widget _host(
  _Gw gw, {
  CreditReportSetting? report,
  bool partner = false,
  List<Debt> debts = const [],
}) => ProviderScope(
  overrides: [
    currentTenantIdProvider.overrideWithValue('t1'),
    currentRoleProvider.overrideWithValue(WorkspaceRole.owner),
    isOnlineProvider.overrideWithValue(true),
    creditReportProvider.overrideWithValue(report),
    creditBureauAvailableProvider.overrideWith((ref) async => partner),
    debtsProvider.overrideWith((ref) async => debts),
    debtsGatewayProvider.overrideWithValue(gw),
    effectiveMenusProvider.overrideWith(
      (ref) async => {for (final m in FeatureMenu.values) m.id},
    ),
  ],
  child: MaterialApp(
    theme: AppTheme.light,
    home: CreditScreen(now: () => DateTime(2026, 12, 8, 12)),
  ),
);

void main() {
  testWidgets('with no report: upload, and the on-device note', (tester) async {
    await tester.pumpWidget(_host(_Gw()));
    await tester.pumpAndSettle();
    expect(find.text('Upload credit report'), findsOneWidget);
    expect(
      find.text('Read on this phone; the file is not uploaded.'),
      findsOneWidget,
    );
    expect(find.text('Get my score'), findsNothing);
  });

  testWidgets('"Get my score" shows only when the partner answers', (
    tester,
  ) async {
    await tester.pumpWidget(_host(_Gw(), partner: true));
    await tester.pumpAndSettle();
    expect(find.text('Get my score'), findsOneWidget);
  });

  testWidgets('shows the score, overdue and adds loans to Debts', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gw = _Gw();
    await tester.pumpWidget(_host(gw, report: _report()));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('credit-score-value')), findsOneWidget);
    expect(find.text('Excellent'), findsOneWidget);
    expect(find.textContaining('4,250 overdue'), findsOneWidget);
    // HDFC, SBI and Kotak; the card and the closed loan are not debts.
    expect(find.text('Add 3 loans to Debts'), findsOneWidget);

    await tester.tap(find.text('Add 3 loans to Debts'));
    await tester.pumpAndSettle();
    // Kotak has no EMI: not ticked until one is typed.
    expect(find.text('Add 2 loans'), findsOneWidget);
    await tester.tap(find.text('Add 2 loans'));
    await tester.pumpAndSettle();

    expect(gw.debts, hasLength(2));
    final home = gw.debts.firstWhere((d) => d['lender'] == 'HDFC Bank');
    expect(home['category'], 'Debt & Shared Tabs');
    expect(home['duration'], 180);
    expect(home['first_due_date'], '2021-04-15');
    expect(
      home['notes'],
      'Housing Loan · from your credit report · account ••4821',
    );
    final inst = (home['installments'] as List).cast<Map<String, dynamic>>();
    expect(inst.where((i) => i['status'] == 'paid'), hasLength(68));
    expect(inst[67]['backfilled'], isTrue);
    expect(inst[68]['reminderId'], isNotNull);
    final car = gw.debts.firstWhere(
      (d) => d['lender'] == 'State Bank of India',
    );
    expect(car['duration'], 29);
    expect(car['first_due_date'], '2027-01-05');
    expect(gw.reminders, hasLength(112 + 29));
    expect(find.text('2 loans added to Debts.'), findsOneWidget);
  });

  testWidgets('a loan without an EMI asks for one', (tester) async {
    tester.view.physicalSize = const Size(420, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gw = _Gw();
    await tester.pumpWidget(_host(gw, report: _report()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 3 loans to Debts'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Kotak Mahindra Bank'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Monthly EMI'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '9400');
    await tester.pumpAndSettle();
    expect(find.textContaining('About 21 EMIs left'), findsOneWidget);
  });
}
