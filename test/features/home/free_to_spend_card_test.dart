import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/home/domain/free_to_spend.dart';
import 'package:finroot_mobile/features/home/presentation/widgets/free_to_spend_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(
  theme: AppTheme.light,
  home: Scaffold(body: child),
);

void main() {
  final monthEnd = DateTime(2026, 12, 31);

  testWidgets('shows the figure, the sum, and low accounts in red', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        FreeToSpendView(
          figures: FreeToSpend(
            cash: 52000,
            cardDues: 8000,
            bills: 7000,
            billCount: 3,
            free: 37000,
            monthEnd: monthEnd,
          ),
          low: const [
            (id: 'a', name: 'SBI Savings', balance: 900, threshold: 5000),
          ],
        ),
      ),
    );

    expect(find.text('FREE TO SPEND'), findsOneWidget);
    expect(find.text('₹37,000'), findsOneWidget);
    expect(
      find.text(
        '₹52,000 in accounts − ₹8,000 card dues − ₹7,000 in 3 bills before '
        '31 Dec',
      ),
      findsOneWidget,
    );
    expect(find.text('SBI Savings · Below ₹5,000'), findsOneWidget);
  });

  testWidgets('a negative figure is red; nothing due says so', (tester) async {
    await tester.pumpWidget(
      _host(
        FreeToSpendView(
          figures: FreeToSpend(
            cash: 1000,
            cardDues: 0,
            bills: 0,
            billCount: 0,
            free: -500,
            monthEnd: monthEnd,
          ),
        ),
      ),
    );
    final figure = tester.widget<Text>(
      find.byKey(const ValueKey('free-to-spend-figure')),
    );
    final context = tester.element(find.byType(FreeToSpendView));
    expect(figure.style?.color, context.finance.expense);
    expect(find.text('-₹500'), findsOneWidget);

    await tester.pumpWidget(
      _host(
        FreeToSpendView(
          figures: FreeToSpend(
            cash: 1000,
            cardDues: 0,
            bills: 0,
            billCount: 0,
            free: 1000,
            monthEnd: monthEnd,
          ),
        ),
      ),
    );
    expect(find.text('Nothing due before 31 Dec'), findsOneWidget);
  });
}
