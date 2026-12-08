import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/accounts/domain/account.dart';
import 'package:finroot_mobile/features/cards/application/card_settings.dart';
import 'package:finroot_mobile/features/cards/data/card_alerts_gateway.dart';
import 'package:finroot_mobile/features/cards/domain/card_cycle.dart';
import 'package:finroot_mobile/features/cards/presentation/cards_screen.dart';
import 'package:finroot_mobile/features/credit/application/credit_providers.dart';
import 'package:finroot_mobile/features/credit/domain/credit_store.dart';
import 'package:finroot_mobile/features/debts/debts.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:finroot_mobile/features/upi_pay/application/upi_providers.dart';
import 'package:finroot_mobile/features/upi_pay/data/upi_gateway.dart';
import 'package:finroot_mobile/features/upi_pay/domain/upi_qr.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'card_alerts_fakes.dart';

class _FakeUpi implements UpiGateway {
  final paid = <Uri>[];
  @override
  Future<PayResult> pay(Uri upiLink) async {
    paid.add(upiLink);
    return const PayAnswered(UpiOutcome(UpiStatus.success));
  }

  @override
  Future<QrScan> scanQr() async => const QrCancelled();
}

/// A Nov spend of 18,234.50 on a card whose statement day is the 28th.
Widget _host(
  _FakeUpi upi, {
  WorkspaceRole role = WorkspaceRole.owner,
  CreditReportSetting? report,
}) => ProviderScope(
  overrides: [
    currentTenantIdProvider.overrideWithValue('t1'),
    currentRoleProvider.overrideWithValue(role),
    cardAlertsGatewayProvider.overrideWithValue(FakeCardAlertsGateway()),
    workspaceAccountsProvider.overrideWithValue(
      const AsyncValue.data([
        AccountEntity(id: 'cc', name: 'HDFC Regalia', type: 'credit'),
      ]),
    ),
    accountBalancesProvider.overrideWithValue(<String, Money>{
      'cc': Money.parse('-18234.50'),
    }),
    closedAccountsProvider.overrideWithValue(const <String, String>{}),
    cardDetailsProvider.overrideWithValue(const {
      'cc': CardDetails(limit: 100000, statementDay: 28),
    }),
    cardDuesProvider.overrideWithValue(const <String, CardDue>{}),
    cycleMovesProvider.overrideWithValue(const <String, String>{}),
    cardTransactionsProvider.overrideWith(
      (ref) => Stream.value([
        TransactionEntity(
          id: 't1',
          type: TxnType.expense,
          amount: Money.parse('18234.50'),
          category: 'Shopping',
          occurredAt: DateTime(2026, 11, 20, 12),
          accountId: 'cc',
        ),
      ]),
    ),
    debtsProvider.overrideWith((ref) async => const <Debt>[]),
    creditReportProvider.overrideWithValue(report),
    cardBillPayProvider.overrideWithValue(const {'cc': 'cards@hdfcbank'}),
    upiGatewayProvider.overrideWithValue(upi),
  ],
  child: MaterialApp(
    theme: AppTheme.light,
    home: CardsScreen(now: () => DateTime(2026, 12, 5, 12)),
  ),
);

void main() {
  testWidgets('the tile shows the last bill and pays it by UPI', (
    tester,
  ) async {
    final upi = _FakeUpi();
    await tester.pumpWidget(_host(upi));
    await tester.pumpAndSettle();

    final bill = tester.widget<Text>(
      find.byKey(const ValueKey('card-bill-cc')),
    );
    expect(bill.data, contains('Nov 2026 bill'));
    expect(bill.data, contains('not paid yet'));
    expect(find.text('Record a payment'), findsOneWidget);
    expect(find.text('Pay bill'), findsNothing);

    await tester.tap(find.text('Pay by UPI'));
    await tester.pumpAndSettle();
    expect(upi.paid, hasLength(1));
    final link = upi.paid.single.toString();
    expect(link, startsWith('upi://pay?pa=cards@hdfcbank&pn=HDFC%20Regalia'));
    expect(link, contains('am=18234.50'));
    expect(link, contains('tn=HDFC%20Regalia%20bill%20%C2%B7%20Nov%202026'));
    expect(find.text('Did the payment go through?'), findsOneWidget);
    await tester.tap(find.text('No'));
    await tester.pumpAndSettle();
    expect(find.text('Did the payment go through?'), findsNothing);
  });

  testWidgets('view-only members see no payment buttons', (tester) async {
    await tester.pumpWidget(_host(_FakeUpi(), role: WorkspaceRole.viewer));
    await tester.pumpAndSettle();
    expect(find.text('Pay by UPI'), findsNothing);
    expect(find.text('Record a payment'), findsNothing);
  });

  testWidgets('the credit score row shows the saved score', (tester) async {
    await tester.pumpWidget(
      _host(
        _FakeUpi(),
        report: parseCreditReport({
          'bureau': 'cibil',
          'score': 762,
          'reportDate': '2026-12-02',
          'accounts': const <Object>[],
          'history': const <Object>[],
        }),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.byKey(const ValueKey('cards-credit-score')),
    );
    expect(find.text('Credit score 762'), findsOneWidget);
    expect(find.textContaining('762 · Excellent · CIBIL'), findsOneWidget);
  });
}
