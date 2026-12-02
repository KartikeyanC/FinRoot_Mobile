import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/recurring/application/recurring_providers.dart';
import 'package:finroot_mobile/features/recurring/domain/pay_window.dart';
import 'package:finroot_mobile/features/recurring/domain/recurring_item.dart';
import 'package:finroot_mobile/features/recurring/domain/reminder_setting.dart';
import 'package:finroot_mobile/features/recurring/presentation/recurring_screen.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';

RecurringItem _item(String name, RecurringType type, int daysOut) => RecurringItem(
  id: name,
  type: type,
  name: name,
  category: type == RecurringType.income ? 'Salary' : 'Rent',
  amount: Money.parse('25000'),
  frequency: RecurringFrequency.monthly,
  nextDueDate: DateTime.now().add(Duration(days: daysOut)),
  isActive: true,
);

Widget _host({
  List<RecurringItem> items = const [],
  WorkspaceRole role = WorkspaceRole.owner,
  RecurringPayWindow payWindow = RecurringPayWindow.defaults,
}) {
  return ProviderScope(
    overrides: [
      currentRoleProvider.overrideWithValue(role),
      recurringPayWindowProvider.overrideWith((ref) async => payWindow),
      recurringItemsProvider.overrideWith((ref) async => items),
      recurringRemindersProvider.overrideWith(
        (ref) async => const <String, ReminderSetting>{},
      ),
    ],
    child: MaterialApp(theme: AppTheme.light, home: const RecurringScreen()),
  );
}

void main() {
  testWidgets('shows Income / Expenses tabs', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('Expenses'), findsOneWidget);
  });

  testWidgets('empty state on the income tab', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpAndSettle();
    expect(find.text('No recurring income'), findsOneWidget);
  });

  testWidgets('lists an expense item with a mark-paid action', (tester) async {
    await tester.pumpWidget(
      _host(items: [_item('Apartment rent', RecurringType.expense, 5)]),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expenses'));
    await tester.pumpAndSettle();
    expect(find.text('Apartment rent'), findsOneWidget);
    expect(find.text('Mark paid'), findsOneWidget);
    expect(find.textContaining('Due in 5d'), findsOneWidget);
  });

  testWidgets("next month's Mark paid stays locked until 10 days before", (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        items: [
          _item('Rent', RecurringType.expense, 4),
          _item('Gym', RecurringType.expense, 25),
        ],
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expenses'));
    await tester.pumpAndSettle();

    OutlinedButton button(String id) => tester.widget<OutlinedButton>(
      find.descendant(
        of: find.byKey(Key('recurring-mark-$id')),
        matching: find.byType(OutlinedButton),
        matchRoot: true,
      ),
    );
    // Due in 4 days: open.
    expect(button('Rent').onPressed, isNotNull);
    expect(find.text('Mark paid'), findsOneWidget);
    // Due in 25 days: opens 15 days from now, and says when.
    expect(button('Gym').onPressed, isNull);
    final opens = DateTime.now().add(const Duration(days: 15));
    expect(
      find.text('Opens ${DateFormat('d MMM').format(opens)}'),
      findsOneWidget,
    );
  });

  testWidgets("'Any time' and overdue items can always be marked", (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        items: [
          _item('Rent', RecurringType.expense, -3),
          _item('Gym', RecurringType.expense, 40),
        ],
        payWindow: const RecurringPayWindow(enabled: false),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expenses'));
    await tester.pumpAndSettle();
    expect(find.text('Mark paid'), findsNWidgets(2));
    expect(find.textContaining('Opens '), findsNothing);
  });

  testWidgets('a viewer sees no FAB and no actions', (tester) async {
    await tester.pumpWidget(
      _host(
        items: [_item('Rent', RecurringType.expense, 3)],
        role: WorkspaceRole.viewer,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Expenses'));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.text('Mark paid'), findsNothing);
  });
}
