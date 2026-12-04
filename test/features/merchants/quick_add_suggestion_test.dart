import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/categories/data/category_settings.dart';
import 'package:finroot_mobile/features/merchants/application/merchant_providers.dart';
import 'package:finroot_mobile/features/merchants/domain/merchant_engine.dart';
import 'package:finroot_mobile/features/quick_add/application/quick_add_controller.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_categories.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_subcategories.dart';
import 'package:finroot_mobile/features/quick_add/domain/quick_add_draft.dart';
import 'package:finroot_mobile/features/quick_add/presentation/quick_add_sheet.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeQuickAdd extends QuickAddController {
  _FakeQuickAdd(super.ref);
  final calls = <({String? category, String? note})>[];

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
    calls.add((category: category, note: note));
    return 'txn-1';
  }
}

class _NoSubs extends CustomSubcategories {
  @override
  Future<Map<String, List<String>>> build() async => const {};
}

class _NoCats extends CustomExpenseCategories {
  @override
  Future<List<String>> build() async => const [];
}

class _FakeSettings implements CategorySettingsGateway {
  _FakeSettings({this.fail = false});
  final bool fail;
  final values = <String, Object?>{};

  @override
  Future<Object?> load(String tenantId, String key) async => values[key];

  @override
  Future<void> save(
    String tenantId,
    String? userId,
    String key,
    Object value,
  ) async {
    if (fail) throw StateError('denied');
    values[key] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_FakeQuickAdd Function()> _open(
  WidgetTester tester, {
  List<HistoryTxn> history = const [],
  List<MerchantRule> rules = const [],
  _FakeSettings? settings,
}) async {
  late _FakeQuickAdd fake;
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        merchantHistoryRowsProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        merchantHistoryProvider.overrideWithValue(history),
        merchantRulesProvider.overrideWithValue(rules),
        categorySettingsGatewayProvider.overrideWithValue(
          settings ?? _FakeSettings(),
        ),
        isOnlineProvider.overrideWithValue(true),
        currentRoleProvider.overrideWithValue(WorkspaceRole.owner),
        currentTenantIdProvider.overrideWithValue('t1'),
        currentUserIdProvider.overrideWithValue('u1'),
        customExpenseCategoriesProvider.overrideWith(_NoCats.new),
        customSubcategoriesProvider.overrideWith(_NoSubs.new),
        quickAddControllerProvider.overrideWith(
          (ref) => fake = _FakeQuickAdd(ref),
        ),
        workspaceAccountsProvider.overrideWith((ref) => Stream.value(const [])),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showModalBottomSheet<bool>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => const QuickAddSheet(),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return () => fake;
}

Future<void> _type(WidgetTester tester, String note) async {
  await tester.enterText(find.byType(TextField).first, '250');
  await tester.enterText(find.byType(TextField).last, note);
  await tester.pumpAndSettle();
}

Future<void> _save(WidgetTester tester) async {
  await tester.tap(find.byType(FilledButton).first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a known shop fills the category and sub, and says so', (
    tester,
  ) async {
    final fake = await _open(tester);
    await _type(tester, 'Swiggy');

    expect(find.text('Suggested from Swiggy'), findsOneWidget);
    await _save(tester);
    expect(fake().calls.single.category, 'Food & Dining');
    expect(fake().calls.single.note, 'Outside Food · Swiggy');
    // Kept as suggested: nothing to ask.
    expect(find.textContaining('Always put', findRichText: true), findsNothing);
  });

  testWidgets('a category the person picked is never overwritten', (
    tester,
  ) async {
    final fake = await _open(tester);
    await tester.tap(find.text('Shopping'));
    await tester.pumpAndSettle();
    await _type(tester, 'Swiggy');

    expect(find.text('Suggested from Swiggy'), findsNothing);
    await _save(tester);
    expect(fake().calls.single.category, 'Shopping');
    // Differs from the suggestion: "Always?" is offered.
    expect(
      find.textContaining('Always put', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('Always saves a payee rule in the stored names', (tester) async {
    final settings = _FakeSettings();
    await _open(
      tester,
      settings: settings,
      history: const [
        HistoryTxn(
          description: 'Ravi tea stall',
          type: TxnType.expense,
          amount: 20,
          date: '2026-11-20',
          category: 'Travel & Transport',
        ),
      ],
    );
    await _type(tester, 'Ravi tea stall');
    // Used before: the top pick is offered and chosen with a tap.
    final pick = find.byKey(const ValueKey('top-pick-Transport-'));
    await tester.ensureVisible(pick);
    await tester.tap(pick);
    await tester.pumpAndSettle();
    await _save(tester);

    await tester.tap(find.byKey(const Key('learn-rule-always')));
    await tester.pumpAndSettle();
    final rule = parseMerchantRules(settings.values[merchantRulesSettingKey])
        .single;
    expect(rule.kind, MerchantRuleKind.payee);
    expect(rule.patterns, ['ravi tea stall']);
    expect(rule.category, 'Travel & Transport');
    expect(find.textContaining('will go in'), findsOneWidget);
  });

  testWidgets('a one-off note never asks', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Food & Dining'));
    await tester.pumpAndSettle();
    await _type(tester, 'Lunch with team');
    await _save(tester);
    expect(find.textContaining('Always put', findRichText: true), findsNothing);
  });

  testWidgets('a rule that can\'t be saved says so; the entry is saved', (
    tester,
  ) async {
    final fake = await _open(tester, settings: _FakeSettings(fail: true));
    await tester.tap(find.text('Shopping'));
    await tester.pumpAndSettle();
    await _type(tester, 'Swiggy');
    await _save(tester);
    expect(fake().calls, hasLength(1));
    await tester.tap(find.byKey(const Key('learn-rule-always')));
    await tester.pumpAndSettle();
    expect(find.textContaining('rule wasn\'t saved'), findsOneWidget);
  });
}
