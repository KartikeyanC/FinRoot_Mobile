import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/accounts/domain/account.dart';
import 'package:finroot_mobile/features/accounts/domain/bank_details.dart';
import 'package:finroot_mobile/features/accounts/presentation/account_details_screen.dart';
import 'package:finroot_mobile/features/categories/data/category_settings.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _account = AccountEntity(id: 'acc-1', name: 'Salary', type: 'bank');

Widget _host({
  Object? stored,
  WorkspaceRole role = WorkspaceRole.owner,
  List<(String, String)>? shared,
}) => ProviderScope(
  overrides: [
    categorySettingProvider.overrideWith(
      (ref, key) async => key == accountDetailsSettingKey ? stored : null,
    ),
    accountBankMetaProvider.overrideWith(
      (ref, id) async =>
          (holder: 'A Kumar', bank: 'HDFC Bank', branch: 'Anna Nagar'),
    ),
    currentRoleProvider.overrideWithValue(role),
    textSharerProvider.overrideWithValue(
      (text, subject) async => shared?.add((text, subject)),
    ),
  ],
  child: MaterialApp(
    theme: AppTheme.light,
    home: const Scaffold(body: BankDetailsSection(account: _account)),
  ),
);

void main() {
  testWidgets('shows the block; Copy copies it and Share shares it', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final shared = <(String, String)>[];
    await tester.pumpWidget(
      _host(
        shared: shared,
        stored: {
          'acc-1': {
            'accountNumber': '50100123456789',
            'ifsc': 'HDFC0001234',
            'upi': 'akumar@okhdfc',
          },
        },
      ),
    );
    await tester.pumpAndSettle();

    const block =
        'A Kumar\n'
        'HDFC Bank · Anna Nagar\n'
        'A/c 50100123456789\n'
        'IFSC HDFC0001234\n'
        'UPI akumar@okhdfc';
    expect(find.text(block), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('bank-details-copy')));
    await tester.pump();
    expect(copied, block);
    expect(find.text('Bank details copied'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('bank-details-share')));
    await tester.pump();
    expect(shared, [(block, 'Salary bank details')]);
    expect(find.text('Edit'), findsOneWidget);
  });

  testWidgets('none yet: an invitation, no Copy or Share; viewers cannot add', (
    tester,
  ) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    expect(find.textContaining('No bank details yet'), findsOneWidget);
    expect(find.byKey(const ValueKey('bank-details-copy')), findsNothing);
    expect(find.text('Add details'), findsOneWidget);

    await tester.pumpWidget(_host(role: WorkspaceRole.viewer));
    await tester.pumpAndSettle();
    expect(find.text('Add details'), findsNothing);
  });

  testWidgets('the edit sheet checks the IFSC', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add details'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('bank-ifsc')), 'HDFC123');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(
      find.text('An IFSC is 11 characters, like HDFC0001234'),
      findsOneWidget,
    );
  });
}
