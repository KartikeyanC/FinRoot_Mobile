import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/accounts/domain/account.dart';
import 'package:finroot_mobile/features/categories/data/category_settings.dart';
import 'package:finroot_mobile/features/merchants/application/merchant_providers.dart';
import 'package:finroot_mobile/features/merchants/domain/merchant_engine.dart';
import 'package:finroot_mobile/features/merchants/presentation/ledger_merchant_cards.dart';
import 'package:finroot_mobile/features/merchants/presentation/merchant_rules_screen.dart';
import 'package:finroot_mobile/features/quick_add/application/quick_add_controller.dart';
import 'package:finroot_mobile/features/quick_add/domain/quick_add_draft.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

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

class _FakeQuickAdd extends QuickAddController {
  _FakeQuickAdd(super.ref);
  final submitted =
      <({QuickAddKind kind, String? from, String? to, String? id})>[];
  final deleted = <String>[];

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
    submitted.add((
      kind: kind,
      from: fromAccountId,
      to: toAccountId,
      id: editingId,
    ));
    return editingId ?? 'new';
  }

  @override
  Future<void> deleteTransaction(String id) async => deleted.add(id);
}

const _rule = MerchantRule(
  id: 'r1',
  kind: MerchantRuleKind.contains,
  patterns: ['sai stores', 'ganesh stores'],
  name: 'Kirana',
  category: 'Food & Dining',
  subcategory: 'Room Cooking / Groceries',
  updatedAt: '2026-12-01T00:00:00.000Z',
);

TransactionEntity _t(String id, TxnType type, String account, int day) =>
    TransactionEntity(
      id: id,
      type: type,
      amount: Money(Decimal.fromInt(5000)),
      category: 'Other',
      occurredAt: DateTime(2026, 11, day),
      accountId: account,
    );

void main() {
  Widget host(
    Widget child, {
    WorkspaceRole role = WorkspaceRole.owner,
    List<Override> overrides = const [],
  }) => ProviderScope(
    overrides: [
      currentRoleProvider.overrideWithValue(role),
      currentTenantIdProvider.overrideWithValue('t1'),
      currentUserIdProvider.overrideWithValue('u1'),
      isOnlineProvider.overrideWithValue(true),
      ...overrides,
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(body: child),
    ),
  );

  testWidgets('Merchant rules: a viewer reads, cannot change', (tester) async {
    await tester.pumpWidget(
      host(
        const MerchantRulesScreen(),
        role: WorkspaceRole.viewer,
        overrides: [
          merchantRulesProvider.overrideWithValue(const [_rule]),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kirana'), findsOneWidget);
    expect(
      find.textContaining('sai stores, ganesh stores → Food & Dining'),
      findsOneWidget,
    );
    expect(find.textContaining('Only an owner or admin'), findsOneWidget);
    expect(find.byKey(const Key('merchant-rules-add')), findsNothing);
    expect(find.byIcon(Icons.delete_outline_rounded), findsNothing);
  });

  testWidgets('Merchant rules: an owner adds a rule for several shops', (
    tester,
  ) async {
    final settings = _FakeSettings();
    await tester.pumpWidget(
      host(
        const MerchantRulesScreen(),
        overrides: [
          merchantRulesProvider.overrideWithValue(const []),
          categorySettingsGatewayProvider.overrideWithValue(settings),
        ],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No rules yet.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('merchant-rules-add')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('rule-patterns')),
      'Sai Stores, ganesh stores',
    );
    await tester.enterText(find.byKey(const Key('rule-name')), 'Kirana');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('rule-save')));
    await tester.tap(find.byKey(const Key('rule-save')));
    await tester.pumpAndSettle();

    final saved = parseMerchantRules(settings.values[merchantRulesSettingKey])
        .single;
    expect(saved.kind, MerchantRuleKind.contains);
    expect(saved.patterns, ['sai stores', 'ganesh stores']);
    expect(saved.name, 'Kirana');
    expect(saved.type, TxnType.expense);
    expect(saved.category, 'Food & Dining');
    expect(find.text('Rule added'), findsOneWidget);
  });

  testWidgets('own transfers: Make it a transfer, or Not a transfer', (
    tester,
  ) async {
    late _FakeQuickAdd fake;
    final out = _t('out', TxnType.expense, 'hdfc', 1);
    final into = _t('in', TxnType.income, 'sbi', 2);
    await tester.pumpWidget(
      host(
        const LedgerMerchantCards(),
        overrides: [
          merchantHistoryRowsProvider.overrideWith(
            (ref) => Stream.value([out, into]),
          ),
          workspaceAccountsProvider.overrideWith(
            (ref) => Stream.value(const [
              AccountEntity(id: 'hdfc', name: 'HDFC', type: 'bank'),
              AccountEntity(id: 'sbi', name: 'SBI', type: 'bank'),
            ]),
          ),
          hiddenChargesProvider.overrideWith(
            (ref) => Stream.value((
              total: 590.0,
              count: 2,
              rows: const <TransactionEntity>[],
            )),
          ),
          quickAddControllerProvider.overrideWith(
            (ref) => fake = _FakeQuickAdd(ref),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('1 payment looks like a move'), findsOneWidget);
    expect(find.textContaining('Hidden charges this year'), findsOneWidget);
    expect(find.textContaining('in 2 charges'), findsOneWidget);

    await tester.tap(find.byKey(const Key('own-transfers-banner')));
    await tester.pumpAndSettle();
    expect(find.textContaining('HDFC → SBI'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('make-transfer-out')));
    await tester.pumpAndSettle();

    final s = fake.submitted.single;
    expect(s.kind, QuickAddKind.transfer);
    expect((s.from, s.to, s.id), ('hdfc', 'sbi', 'out'));
    expect(fake.deleted, ['in']);

    await tester.tap(find.byKey(const ValueKey('not-transfer-out')));
    await tester.pumpAndSettle();
    expect(find.text('Nothing left to review.'), findsOneWidget);
  });
}
