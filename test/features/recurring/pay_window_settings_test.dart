import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/recurring/data/pay_window_gateway.dart';
import 'package:finroot_mobile/features/recurring/domain/pay_window.dart';
import 'package:finroot_mobile/features/recurring/presentation/pay_window_settings.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeGateway implements PayWindowGateway {
  _FakeGateway(this.stored);
  RecurringPayWindow stored;
  final saves = <(String, RecurringPayWindow)>[];

  @override
  Future<RecurringPayWindow> load(String tenantId) async => stored;

  @override
  Future<void> save(
    String tenantId,
    String? userId,
    RecurringPayWindow value,
  ) async {
    saves.add((tenantId, value));
    stored = value;
  }
}

Widget _host(_FakeGateway gateway, WorkspaceRole role) => ProviderScope(
  overrides: [
    currentRoleProvider.overrideWithValue(role),
    currentTenantIdProvider.overrideWithValue('t1'),
    currentUserProvider.overrideWithValue(null),
    payWindowGatewayProvider.overrideWithValue(gateway),
  ],
  child: MaterialApp(
    theme: AppTheme.light,
    home: const Scaffold(body: RecurringPayWindowRow()),
  ),
);

void main() {
  testWidgets('shows 10 days by default and saves an owner\'s pick', (
    tester,
  ) async {
    final gateway = _FakeGateway(RecurringPayWindow.defaults);
    await tester.pumpWidget(_host(gateway, WorkspaceRole.owner));
    await tester.pumpAndSettle();
    expect(find.text('Mark paid opens'), findsOneWidget);
    expect(find.text('10 days before due date'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pay-window-row')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pay-window-5')));
    await tester.pumpAndSettle();

    expect(gateway.saves, [('t1', const RecurringPayWindow(daysBefore: 5))]);
    // The row re-reads the workspace setting.
    expect(find.text('5 days before due date'), findsOneWidget);
  });

  testWidgets("'Any time' turns the lock off", (tester) async {
    final gateway = _FakeGateway(RecurringPayWindow.defaults);
    await tester.pumpWidget(_host(gateway, WorkspaceRole.admin));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pay-window-row')));
    await tester.pumpAndSettle();
    // Last in the list: on the short test screen it starts below the fold.
    await tester.scrollUntilVisible(
      find.byKey(const Key('pay-window-any')),
      100,
    );
    await tester.tap(find.byKey(const Key('pay-window-any')));
    await tester.pumpAndSettle();
    expect(gateway.saves.single.$2.enabled, isFalse);
    expect(find.text('Any time'), findsOneWidget);
  });

  testWidgets('a viewer sees the rule but cannot change it', (tester) async {
    final gateway = _FakeGateway(const RecurringPayWindow(daysBefore: 7));
    await tester.pumpWidget(_host(gateway, WorkspaceRole.viewer));
    await tester.pumpAndSettle();
    expect(
      find.text(
        '7 days before due date · only the owner or an admin can change this',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('pay-window-row')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pay-window-5')), findsNothing);
    expect(gateway.saves, isEmpty);
  });
}
