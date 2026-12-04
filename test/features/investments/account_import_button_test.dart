import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/investments/presentation/account_shares.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<List<String>> _pump(
  WidgetTester tester, {
  String? selected,
  WorkspaceRole role = WorkspaceRole.owner,
}) async {
  final opened = <String>[];
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => Scaffold(
          body: AccountSharesChart(
            title: 'Share by account',
            shares: const [
              (
                account: 'Zerodha',
                color: Colors.blue,
                percent: 60,
                amount: '6K',
                private: false,
              ),
              (
                account: 'Other / Direct Holding',
                color: Colors.grey,
                percent: 40,
                amount: '4K',
                private: false,
              ),
            ],
            selected: selected,
            onSelected: (_) {},
          ),
        ),
      ),
      GoRoute(
        path: '/import',
        builder: (_, state) {
          opened.add(state.uri.queryParameters['broker']!);
          return const Scaffold(body: Text('Import screen'));
        },
      ),
    ],
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [currentRoleProvider.overrideWithValue(role)],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ),
  );
  await tester.pumpAndSettle();
  return opened;
}

void main() {
  testWidgets('no Import button until an account is picked', (tester) async {
    await _pump(tester);
    expect(find.byKey(const Key('import-account')), findsNothing);
  });

  testWidgets('a picked account imports straight into itself', (tester) async {
    final opened = await _pump(tester, selected: 'Zerodha');
    await tester.tap(find.byKey(const Key('import-account')));
    await tester.pumpAndSettle();
    expect(find.text('Import screen'), findsOneWidget);
    expect(opened, ['Zerodha']);
  });

  testWidgets('Other keeps its full broker name', (tester) async {
    final opened = await _pump(tester, selected: 'Other / Direct Holding');
    await tester.tap(find.byKey(const Key('import-account')));
    await tester.pumpAndSettle();
    expect(opened, ['Other / Direct Holding']);
  });

  testWidgets('a viewer sees no Import button', (tester) async {
    await _pump(tester, selected: 'Zerodha', role: WorkspaceRole.viewer);
    expect(find.byKey(const Key('import-account')), findsNothing);
  });
}
