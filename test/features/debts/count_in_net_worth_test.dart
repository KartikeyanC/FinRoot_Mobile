import 'package:finroot_mobile/core/error/error_mapper.dart';
import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/debts/debt_editor.dart';
import 'package:finroot_mobile/features/debts/debts.dart';
import 'package:finroot_mobile/features/debts/debts_screen.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

// R6 (Fold parity #43, #44): "Count in net worth" on each loan, and Debts
// opened from a Net worth row, scrolled to that loan.

class _Gw implements DebtsGateway {
  _Gw({this.columnMissing = false});
  final bool columnMissing;
  final updates = <Map<String, dynamic>>[];

  @override
  Future<void> updateDebt(
    String tenantId,
    String debtId,
    Map<String, dynamic> patch,
  ) async {
    if (columnMissing) {
      // As the real gateway hands it over: mapped, the cause kept.
      throw mapError(
        const PostgrestException(
          code: 'PGRST204',
          message:
              "Could not find the 'count_in_net_worth' column of 'debts' in "
              'the schema cache',
        ),
      );
    }
    updates.add({'id': debtId, ...patch});
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Debt _loan(String id, {bool counted = true}) => Debt.fromRow({
  'id': id,
  'lender': 'Lender $id',
  'category': 'Other',
  'currency': 'INR',
  'total_amount': 120000,
  'monthly': 10000,
  'duration': 12,
  'count_in_net_worth': counted,
  'installments': [
    for (var m = 1; m <= 12; m++)
      {
        'month': m,
        'dueDate': '2027-${m.toString().padLeft(2, '0')}-05',
        'amount': 10000,
        'status': 'pending',
      },
  ],
});

List<Override> _overrides(
  _Gw gw, {
  WorkspaceRole role = WorkspaceRole.owner,
  List<Debt> debts = const [],
}) => [
  currentTenantIdProvider.overrideWithValue('t1'),
  currentRoleProvider.overrideWithValue(role),
  isOnlineProvider.overrideWithValue(true),
  effectiveMenusProvider.overrideWith(
    (ref) async => {for (final m in FeatureMenu.values) m.id},
  ),
  debtsGatewayProvider.overrideWithValue(gw),
  debtsProvider.overrideWith((ref) async => debts),
];

Future<void> _pump(WidgetTester tester, Widget screen, List<Override> o) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: o,
      child: MaterialApp(theme: AppTheme.light, home: screen),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('DebtEditor.setCountInNetWorth', () {
    ProviderContainer container(_Gw gw, {WorkspaceRole? role}) {
      final c = ProviderContainer(
        overrides: _overrides(gw, role: role ?? WorkspaceRole.owner),
      );
      addTearDown(c.dispose);
      return c;
    }

    test('writes only the switch', () async {
      final gw = _Gw();
      await container(gw)
          .read(debtEditorProvider)
          .setCountInNetWorth(_loan('d1'), on: false);
      expect(gw.updates.single, {'id': 'd1', 'count_in_net_worth': false});
    });

    test('an older database says so in plain words', () async {
      await expectLater(
        container(_Gw(columnMissing: true))
            .read(debtEditorProvider)
            .setCountInNetWorth(_loan('d1'), on: false),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            kLoanSwitchNeedsUpdate,
          ),
        ),
      );
    });

    test('a viewer cannot change it', () async {
      final gw = _Gw();
      await expectLater(
        container(
          gw,
          role: WorkspaceRole.viewer,
        ).read(debtEditorProvider).setCountInNetWorth(_loan('d1'), on: false),
        throwsA(isA<PermissionFailure>()),
      );
      expect(gw.updates, isEmpty);
    });
  });

  testWidgets('each loan has the switch; turning it off saves at once', (
    tester,
  ) async {
    final gw = _Gw();
    await _pump(
      tester,
      const DebtsScreen(),
      _overrides(gw, debts: [_loan('d1'), _loan('d2', counted: false)]),
    );
    expect(find.text('Count in net worth'), findsNWidgets(2));
    expect(find.text('Left out of net worth'), findsOneWidget);
    expect(
      tester.widget<Switch>(find.byKey(const ValueKey('debt-count-d1'))).value,
      isTrue,
    );
    expect(
      tester.widget<Switch>(find.byKey(const ValueKey('debt-count-d2'))).value,
      isFalse,
    );

    await tester.tap(find.byKey(const ValueKey('debt-count-d1')));
    await tester.pumpAndSettle();
    expect(gw.updates.single, {'id': 'd1', 'count_in_net_worth': false});
  });

  testWidgets('without the database update the switch says why', (
    tester,
  ) async {
    await _pump(
      tester,
      const DebtsScreen(),
      _overrides(_Gw(columnMissing: true), debts: [_loan('d1')]),
    );
    await tester.tap(find.byKey(const ValueKey('debt-count-d1')));
    await tester.pumpAndSettle();
    expect(find.text(kLoanSwitchNeedsUpdate), findsOneWidget);
    // Nothing changed: the loan still counts.
    expect(
      tester.widget<Switch>(find.byKey(const ValueKey('debt-count-d1'))).value,
      isTrue,
    );
  });

  testWidgets('a viewer sees the switch but cannot move it', (tester) async {
    await _pump(
      tester,
      const DebtsScreen(),
      _overrides(_Gw(), role: WorkspaceRole.viewer, debts: [_loan('d1')]),
    );
    expect(
      tester
          .widget<Switch>(find.byKey(const ValueKey('debt-count-d1')))
          .onChanged,
      isNull,
    );
  });

  testWidgets('opened from Net worth: scrolled to the loan, ringed a moment', (
    tester,
  ) async {
    final loans = [for (var i = 1; i <= 8; i++) _loan('d$i')];
    await _pump(
      tester,
      const DebtsScreen(focusId: 'd7'),
      _overrides(_Gw(), debts: loans),
    );
    final card = find.byKey(const ValueKey('debt-emis-d7'));
    final top = tester.getTopLeft(card).dy;
    expect(top, greaterThan(0));
    expect(top, lessThan(800), reason: 'the loan is on screen');

    // One card is ringed, then the ring fades.
    final ringed = find.byWidgetPredicate(
      (w) =>
          w is AnimatedContainer &&
          (w.foregroundDecoration as BoxDecoration?)?.border?.top.color !=
              Colors.transparent,
    );
    expect(ringed, findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(ringed, findsNothing);
  });
}
