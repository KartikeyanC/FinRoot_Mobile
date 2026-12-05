import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/accounts/application/account_editor_controller.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/accounts/domain/account.dart';
import 'package:finroot_mobile/features/accounts/domain/account_draft.dart';
import 'package:finroot_mobile/features/merchants/application/merchant_providers.dart';
import 'package:finroot_mobile/features/quick_add/application/quick_add_controller.dart';
import 'package:finroot_mobile/features/quick_add/domain/atm_withdrawal.dart';
import 'package:finroot_mobile/features/quick_add/domain/quick_add_draft.dart';
import 'package:finroot_mobile/features/quick_add/presentation/quick_add_sheet.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

AccountEntity _acc(String id, String name, String type) =>
    AccountEntity(id: id, name: name, type: type);

final _tmb = _acc('tmb', 'TMB', 'bank');
final _iob = _acc('iob', 'IOB', 'bank');
final _cash = _acc('cash', 'Pocket', 'cash');

class _FakeQuickAdd extends QuickAddController {
  _FakeQuickAdd(super.ref, {this.fail});
  final Failure? fail;
  final calls =
      <
        ({
          QuickAddKind kind,
          Money amount,
          String? note,
          String? from,
          String? to,
        })
      >[];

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
    if (fail != null) throw fail!;
    calls.add((
      kind: kind,
      amount: amount,
      note: note,
      from: fromAccountId,
      to: toAccountId,
    ));
    return 'txn-1';
  }
}

class _FakeAccounts extends AccountEditorController {
  _FakeAccounts(super.ref);
  final created = <AccountDraft>[];

  @override
  Future<String?> create(AccountDraft draft) async {
    created.add(draft);
    return 'new-cash';
  }
}

late _FakeQuickAdd _qa;
_FakeAccounts? _editor;

Widget _host(
  List<AccountEntity> accounts, {
  QuickAddKind kind = QuickAddKind.expense,
  bool atm = false,
  Failure? fail,
}) {
  return ProviderScope(
    overrides: [
      merchantHistoryRowsProvider.overrideWith((ref) => Stream.value(const [])),
      currentRoleProvider.overrideWithValue(WorkspaceRole.owner),
      currentTenantIdProvider.overrideWithValue('t1'),
      currentUserIdProvider.overrideWithValue('u1'),
      workspaceAccountsProvider.overrideWith((ref) => Stream.value(accounts)),
      quickAddControllerProvider.overrideWith(
        (ref) => _qa = _FakeQuickAdd(ref, fail: fail),
      ),
      accountEditorControllerProvider.overrideWith(
        (ref) => _editor = _FakeAccounts(ref),
      ),
    ],
    child: MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: QuickAddSheet(initialKind: kind, initialAtm: atm),
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 10));
}

/// Taps Save, which sits below the fold in a test-sized window.
Future<void> _save(WidgetTester tester) async {
  await tester.ensureVisible(find.byType(FilledButton));
  await tester.tap(find.byType(FilledButton));
  await _settle(tester);
}

void main() {
  setUp(() => _editor = null);

  group('atm rules', () {
    test('sources: bank and debit first, never cash or investment', () {
      final list = [
        _acc('w', 'Paytm', 'wallet'),
        _acc('c', 'Cash', 'cash'),
        _acc('b', 'SBI', 'bank'),
        _acc('i', 'Zerodha', 'investment'),
        _acc('d', 'HDFC debit', 'debit'),
        _acc('cc', 'Amex', 'credit'),
      ];
      expect(atmSourcesOf(list).map((a) => a.id), ['b', 'd', 'w', 'cc']);
    });

    test('defaults: the only source, and the first Cash account', () {
      expect(atmDefaults([_tmb, _cash]), (fromId: 'tmb', toId: 'cash'));
      // Two banks: a choice to make, so none is picked.
      expect(atmDefaults([_tmb, _iob, _cash]).fromId, isNull);
    });

    test('no Cash account: the new one stands in', () {
      expect(atmDefaults([_tmb]).toId, kNewCashId);
      expect(offersNewCash([_tmb]), isTrue);
      expect(offersNewCash([_tmb, _cash]), isFalse);
    });
  });

  group('ATM in Quick Add', () {
    testWidgets('the switch offers ATM, which opens the withdrawal form', (
      tester,
    ) async {
      await tester.pumpWidget(_host([_tmb, _cash]));
      await _settle(tester);

      await tester.tap(find.text('ATM'));
      await _settle(tester);

      expect(find.text('ATM withdrawal'), findsWidgets); // title and note
      expect(find.text('Withdrawn from'), findsOneWidget);
      expect(find.text('Into cash'), findsOneWidget);
      // The only bank and the Cash account are already chosen.
      expect(find.text('TMB · Bank'), findsOneWidget);
      expect(find.text('Pocket · Cash'), findsOneWidget);
      expect(find.text('Save withdrawal'), findsOneWidget);
    });

    testWidgets('saves a transfer from the bank into Cash', (tester) async {
      await tester.pumpWidget(_host([_tmb, _cash], atm: true));
      await _settle(tester);

      await tester.enterText(find.byType(TextField).first, '2500');
      await _save(tester);

      expect(_qa.calls, hasLength(1));
      final c = _qa.calls.single;
      expect(c.kind, QuickAddKind.transfer);
      expect(c.amount, Money.parse('2500'));
      expect((c.from, c.to), ('tmb', 'cash'));
      expect(c.note, kAtmNote);
      // An existing Cash account: no account is made.
      expect(_editor, isNull);
    });

    testWidgets('with no Cash account, adds one named Cash on save', (
      tester,
    ) async {
      await tester.pumpWidget(_host([_iob], atm: true));
      await _settle(tester);

      expect(find.text(kNewCashLabel), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '2500');
      await _save(tester);

      expect(_editor!.created.single.name, 'Cash');
      expect(_editor!.created.single.type, 'cash');
      expect((_qa.calls.single.from, _qa.calls.single.to), ('iob', 'new-cash'));
    });

    testWidgets('a failed save keeps the new Cash account for the retry', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host([_iob], atm: true, fail: const NetworkFailure()),
      );
      await _settle(tester);

      await tester.enterText(find.byType(TextField).first, '2500');
      await _save(tester);
      await _save(tester);

      // The second try reuses the account the first one added.
      expect(_editor!.created, hasLength(1));
    });

    testWidgets('two banks: asks which one the cash came out of', (
      tester,
    ) async {
      await tester.pumpWidget(_host([_tmb, _iob, _cash], atm: true));
      await _settle(tester);

      await tester.enterText(find.byType(TextField).first, '2500');
      await _save(tester);

      expect(
        find.text('Choose the account the cash came out of'),
        findsOneWidget,
      );
      expect(_qa.calls, isEmpty);
    });

    testWidgets('no bank account: explains, and Save is off', (tester) async {
      await tester.pumpWidget(_host([_cash], atm: true));
      await _settle(tester);

      expect(find.textContaining('Add your bank account'), findsOneWidget);
      final save = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(save.onPressed, isNull);
    });
  });

  group('Cash in Transfer', () {
    testWidgets('one bank and no Cash account: Cash is offered', (
      tester,
    ) async {
      await tester.pumpWidget(_host([_tmb], kind: QuickAddKind.transfer));
      await _settle(tester);

      // Not the "add an account first" note: Cash makes the second account.
      expect(find.text('From'), findsOneWidget);
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      expect(find.text(kNewCashLabel), findsWidgets);
    });

    testWidgets('choosing Cash adds the account and moves money into it', (
      tester,
    ) async {
      await tester.pumpWidget(_host([_tmb], kind: QuickAddKind.transfer));
      await _settle(tester);

      await tester.enterText(find.byType(TextField).first, '2000');
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('TMB · Bank').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(kNewCashLabel).last);
      await tester.pumpAndSettle();
      await _save(tester);

      expect(_editor!.created.single.type, 'cash');
      expect((_qa.calls.single.from, _qa.calls.single.to), ('tmb', 'new-cash'));
    });

    testWidgets('with a Cash account, no extra Cash choice', (tester) async {
      await tester.pumpWidget(
        _host([_tmb, _cash], kind: QuickAddKind.transfer),
      );
      await _settle(tester);

      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      expect(find.text(kNewCashLabel), findsNothing);
      expect(find.text('Pocket · Cash'), findsWidgets);
    });

    testWidgets('a single account with Cash: still asks for another', (
      tester,
    ) async {
      await tester.pumpWidget(_host([_cash], kind: QuickAddKind.transfer));
      await _settle(tester);

      expect(find.textContaining('transfer moves money'), findsOneWidget);
      final save = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(save.onPressed, isNull);
    });
  });
}
