import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/categories/data/category_settings.dart';
import 'package:finroot_mobile/features/merchants/application/merchant_providers.dart';
import 'package:finroot_mobile/features/merchants/domain/merchant_engine.dart';
import 'package:finroot_mobile/features/quick_add/application/quick_add_controller.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_categories.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_subcategories.dart';
import 'package:finroot_mobile/features/quick_add/domain/quick_add_draft.dart';
import 'package:finroot_mobile/features/upi_pay/application/upi_providers.dart';
import 'package:finroot_mobile/features/upi_pay/data/upi_gateway.dart';
import 'package:finroot_mobile/features/upi_pay/domain/upi_qr.dart';
import 'package:finroot_mobile/features/upi_pay/presentation/scan_pay_screen.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _FakeUpi implements UpiGateway {
  _FakeUpi(this.scans, {this.answer = const NoUpiApp()});

  final List<QrScan> scans;
  final PayResult answer;
  final paid = <Uri>[];

  @override
  Future<QrScan> scanQr() async =>
      scans.isEmpty ? const QrCancelled() : scans.removeAt(0);

  @override
  Future<PayResult> pay(Uri upiLink) async {
    paid.add(upiLink);
    return answer;
  }
}

class _NoCustom extends CustomExpenseCategories {
  @override
  Future<List<String>> build() async => const [];
}

class _NoCustomSubs extends CustomSubcategories {
  @override
  Future<Map<String, List<String>>> build() async => const {};
}

/// The `merchant_rules` row in memory.
class _FakeSettings implements CategorySettingsGateway {
  final values = <String, Object?>{};

  @override
  Future<Object?> load(String tenantId, String key) async => values[key];

  @override
  Future<void> save(
    String tenantId,
    String? userId,
    String key,
    Object value,
  ) async => values[key] = value;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeQuickAdd implements QuickAddController {
  final saved = <({String category, Money amount, String? note})>[];

  @override
  Future<String> submit({
    required QuickAddKind kind,
    required Money amount,
    required DateTime occurredAt,
    String? category,
    String? note,
    String? paymentMode,
    String? accountId,
    String? fromAccountId,
    String? toAccountId,
    String? editingId,
  }) async {
    saved.add((category: category!, amount: amount, note: note));
    return 'txn-1';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _shop = QrScanned(
  'upi://pay?pa=srisai.stores@okaxis&pn=Sri%20Sai%20Stores&mc=5411',
);

Widget _host(
  _FakeUpi upi, {
  WorkspaceRole role = WorkspaceRole.owner,
  List<MerchantRule> rules = const [],
  List<HistoryTxn> history = const [],
  _FakeSettings? settings,
  _FakeQuickAdd? quickAdd,
}) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => context.push(ScanPayScreen.route),
              child: const Text('open'),
            ),
          ),
        ),
      ),
      GoRoute(
        path: ScanPayScreen.route,
        builder: (_, _) => const ScanPayScreen(),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      upiGatewayProvider.overrideWithValue(upi),
      currentRoleProvider.overrideWithValue(role),
      currentTenantIdProvider.overrideWithValue('t1'),
      customExpenseCategoriesProvider.overrideWith(_NoCustom.new),
      customSubcategoriesProvider.overrideWith(_NoCustomSubs.new),
      merchantRulesProvider.overrideWithValue(rules),
      merchantHistoryProvider.overrideWithValue(history),
      legacyShopRulesProvider.overrideWithValue(const []),
      categorySettingsGatewayProvider.overrideWithValue(
        settings ?? _FakeSettings(),
      ),
      isOnlineProvider.overrideWithValue(true),
      currentUserIdProvider.overrideWithValue('u1'),
      quickAddControllerProvider.overrideWithValue(quickAdd ?? _FakeQuickAdd()),
    ],
    child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
  );
}

Future<void> _open(
  WidgetTester tester,
  _FakeUpi upi, {
  WorkspaceRole? role,
  List<MerchantRule> rules = const [],
  List<HistoryTxn> history = const [],
  _FakeSettings? settings,
  _FakeQuickAdd? quickAdd,
}) async {
  await tester.pumpWidget(
    _host(
      upi,
      role: role ?? WorkspaceRole.owner,
      rules: rules,
      history: history,
      settings: settings,
      quickAdd: quickAdd,
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a shop QR: enter the amount, pay, a failure adds nothing', (
    tester,
  ) async {
    final upi = _FakeUpi(
      [_shop],
      answer: PayAnswered(parseUpiResponse('Status=FAILURE&responseCode=U16')),
    );
    await _open(tester, upi);

    expect(find.text('Sri Sai Stores'), findsOneWidget);
    expect(find.text('srisai.stores@okaxis'), findsOneWidget);
    expect(find.text('Enter an amount'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('scan-pay-amount')),
      '250',
    );
    await tester.pump();
    await tester.tap(find.textContaining('Pay ₹250'));
    await tester.pumpAndSettle();

    expect(upi.paid.single.queryParameters['am'], '250.00');
    expect(upi.paid.single.queryParameters['pa'], 'srisai.stores@okaxis');
    expect(find.textContaining('didn\'t go through'), findsOneWidget);
    expect(find.textContaining('your UPI app said: U16'), findsOneWidget);
    // Still on the form, to try again.
    expect(find.text('Sri Sai Stores'), findsOneWidget);
  });

  testWidgets('a QR that fixes the amount can\'t be changed', (tester) async {
    final upi = _FakeUpi([
      const QrScanned('upi://pay?pa=canteen@ybl&pn=Canteen&am=45.50'),
    ]);
    await _open(tester, upi);

    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('scan-pay-amount')),
    );
    expect(field.readOnly, isTrue);
    expect(field.controller!.text, '45.5');
    expect(find.text('Set by the QR'), findsOneWidget);
    expect(find.textContaining('Pay ₹45.50'), findsOneWidget);
  });

  testWidgets('not a UPI QR: says so and offers another scan', (tester) async {
    final upi = _FakeUpi([const QrScanned('https://example.com'), _shop]);
    await _open(tester, upi);

    expect(find.text('That isn\'t a UPI payment QR'), findsOneWidget);
    await tester.tap(find.text('Scan again'));
    await tester.pumpAndSettle();
    expect(find.text('Sri Sai Stores'), findsOneWidget);
  });

  testWidgets('closing the scanner closes the screen', (tester) async {
    await _open(tester, _FakeUpi([const QrCancelled()]));
    expect(find.byType(ScanPayScreen), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('scanner still downloading: try again later', (tester) async {
    await _open(tester, _FakeUpi([const QrUnavailable(downloading: true)]));
    expect(find.text('The scanner is still downloading'), findsOneWidget);
    expect(find.text('Try again'), findsOneWidget);
  });

  testWidgets('no answer from the UPI app: asks before adding anything', (
    tester,
  ) async {
    final upi = _FakeUpi([_shop], answer: PayAnswered(parseUpiResponse(null)));
    await _open(tester, upi);
    await tester.enterText(find.byKey(const ValueKey('scan-pay-amount')), '99');
    await tester.pump();
    await tester.tap(find.textContaining('Pay ₹99'));
    await tester.pumpAndSettle();

    expect(find.text('Did the payment go through?'), findsOneWidget);
    await tester.tap(find.text('It didn\'t'));
    await tester.pumpAndSettle();
    expect(find.text('Did the payment go through?'), findsNothing);
    expect(find.text('Sri Sai Stores'), findsOneWidget);
  });

  testWidgets('no UPI app on the phone', (tester) async {
    final upi = _FakeUpi([_shop]);
    await _open(tester, upi);
    await tester.enterText(find.byKey(const ValueKey('scan-pay-amount')), '10');
    await tester.pump();
    await tester.tap(find.textContaining('Pay ₹10'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No UPI app on this phone'), findsOneWidget);
  });

  testWidgets('a viewer can pay, but nothing is recorded', (tester) async {
    final upi = _FakeUpi([
      _shop,
    ], answer: PayAnswered(parseUpiResponse('Status=SUCCESS&txnId=T1')));
    await _open(tester, upi, role: WorkspaceRole.viewer);
    await tester.enterText(find.byKey(const ValueKey('scan-pay-amount')), '20');
    await tester.pump();
    await tester.tap(find.textContaining('Pay ₹20'));
    await tester.pumpAndSettle();

    expect(find.textContaining('can\'t add expenses'), findsOneWidget);
    expect(find.byType(ScanPayScreen), findsNothing);
  });

  testWidgets('pick a category: paid and saved at once, then "Always?"', (
    tester,
  ) async {
    final settings = _FakeSettings();
    final quickAdd = _FakeQuickAdd();
    final upi = _FakeUpi(
      [_shop],
      answer: PayAnswered(
        parseUpiResponse('Status=SUCCESS&ApprovalRefNo=4321'),
      ),
    );
    // Filed under Shopping before: with no suggestion, that is when it asks.
    await _open(
      tester,
      upi,
      settings: settings,
      quickAdd: quickAdd,
      history: const [
        HistoryTxn(
          description: 'Sri Sai Stores',
          type: TxnType.expense,
          amount: 120,
          date: '2026-11-20',
          category: 'Shopping & Personal',
        ),
      ],
    );

    await tester.enterText(
      find.byKey(const ValueKey('scan-pay-amount')),
      '250',
    );
    await tester.pump();
    final chip = find.byKey(const ValueKey('scan-pay-category-Shopping'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump();
    await tester.ensureVisible(find.textContaining('Pay ₹250'));
    await tester.tap(find.textContaining('Pay ₹250'));
    await tester.pumpAndSettle();

    final s = quickAdd.saved.single;
    expect(s.category, 'Shopping');
    expect(s.amount.amount.toString(), '250');
    expect(s.note, 'Paid Sri Sai Stores · Ref 4321');
    expect(find.byType(ScanPayScreen), findsNothing);
    // No rule yet: it asks, and Always saves one for this UPI ID.
    expect(
      find.textContaining('Paid and saved', findRichText: true),
      findsOneWidget,
    );
    expect(
      find.textContaining('Always put', findRichText: true),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('learn-rule-always')));
    await tester.pumpAndSettle();
    final rule = parseMerchantRules(settings.values[merchantRulesSettingKey])
        .single;
    expect(rule.kind, MerchantRuleKind.vpa);
    expect(rule.patterns, ['srisai.stores@okaxis']);
    expect(rule.category, 'Shopping & Personal');
    expect(rule.type, TxnType.expense);
  });

  testWidgets('a shop with a rule comes back with its category picked', (
    tester,
  ) async {
    await _open(
      tester,
      _FakeUpi([_shop]),
      rules: const [
        MerchantRule(
          id: 'r1',
          kind: MerchantRuleKind.vpa,
          patterns: ['srisai.stores@okaxis'],
          category: 'Food & Dining',
          updatedAt: '2026-12-01T00:00:00.000Z',
        ),
      ],
    );

    final chip = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('scan-pay-category-Food & Dining')),
    );
    expect(chip.selected, isTrue);
    expect(find.textContaining('saved under Food & Dining'), findsOneWidget);
  });

  testWidgets('a built-in shop is suggested, with its subcategory', (
    tester,
  ) async {
    final quickAdd = _FakeQuickAdd();
    final upi = _FakeUpi([
      const QrScanned('upi://pay?pa=swiggy@icici&pn=Swiggy'),
    ], answer: PayAnswered(parseUpiResponse('Status=SUCCESS')));
    await _open(tester, upi, quickAdd: quickAdd);

    final chip = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('scan-pay-category-Food & Dining')),
    );
    expect(chip.selected, isTrue);
    await tester.enterText(find.byKey(const ValueKey('scan-pay-amount')), '99');
    await tester.pump();
    await tester.ensureVisible(find.textContaining('Pay ₹99'));
    await tester.tap(find.textContaining('Pay ₹99'));
    await tester.pumpAndSettle();

    expect(quickAdd.saved.single.note, 'Outside Food · Paid Swiggy');
    // Kept as suggested: nothing to learn.
    expect(find.textContaining('Always put', findRichText: true), findsNothing);
  });
}
