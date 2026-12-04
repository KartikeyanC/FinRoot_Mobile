import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/accounts/application/accounts_providers.dart';
import 'package:finroot_mobile/features/categories/data/category_settings.dart';
import 'package:finroot_mobile/features/merchants/application/merchant_providers.dart';
import 'package:finroot_mobile/features/payment_capture/application/payment_capture_controller.dart';
import 'package:finroot_mobile/features/payment_capture/data/payment_capture_gateway.dart';
import 'package:finroot_mobile/features/payment_capture/domain/detected_payment.dart';
import 'package:finroot_mobile/features/quick_add/application/quick_add_controller.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_categories.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_subcategories.dart';
import 'package:finroot_mobile/features/quick_add/domain/quick_add_draft.dart';
import 'package:finroot_mobile/features/review/application/review_providers.dart';
import 'package:finroot_mobile/features/review/data/review_gateway.dart';
import 'package:finroot_mobile/features/review/presentation/review_screen.dart';
import 'package:finroot_mobile/features/transactions/domain/transaction.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeReviewGateway implements ReviewGateway {
  final confirmed = <List<String>>[];

  @override
  Future<void> confirm(String tenantId, List<String> ids) async =>
      confirmed.add(List.of(ids));
}

class _FakeCapture implements PaymentCaptureGateway {
  _FakeCapture(this.notices);

  final List<PaymentNotice> notices;

  @override
  Future<PaymentCaptureStatus> status() async => const PaymentCaptureStatus(
    supported: true,
    enabled: true,
    hasAccess: true,
  );

  @override
  Future<List<PaymentNotice>> pending() async => List.of(notices);

  @override
  Future<void> remove(List<String> ids) async =>
      notices.removeWhere((n) => ids.contains(n.id));

  @override
  Future<void> setEnabled(bool on) async {}
  @override
  Future<void> setSmsEnabled(bool on) async {}
  @override
  Future<void> setPopupEnabled(bool on) async {}
  @override
  Future<void> requestPopupPermission() async {}
  @override
  Future<void> openAccessSettings() async {}
  @override
  Future<String?> takeLaunchNotice() async => null;
  @override
  Stream<String> get openRequests => const Stream.empty();
  @override
  Future<String?> takeSharedText() async => null;
  @override
  Stream<String> get sharedTexts => const Stream.empty();
}

/// Records what a one-tap Confirm would save, without the database.
class _FakeQuickAdd extends QuickAddController {
  _FakeQuickAdd(super.ref);

  final saved = <({String? category, String? note, Money amount})>[];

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
    saved.add((category: category, note: note, amount: amount));
    return 'new';
  }
}

extension<T> on T {
  T also(void Function(T) f) {
    f(this);
    return this;
  }
}

class _NoCustomSubs extends CustomSubcategories {
  @override
  Future<Map<String, List<String>>> build() async => const {};
}

class _NoCustomCategories extends CustomExpenseCategories {
  @override
  Future<List<String>> build() async => const [];
}

TransactionEntity _txn(
  String id,
  String note, {
  bool needsReview = true,
  String amount = '385',
  int hour = 10,
}) => TransactionEntity(
  id: id,
  type: TxnType.expense,
  amount: Money.parse(amount),
  category: 'Transport',
  occurredAt: DateTime(2026, 12, 3, hour),
  description: note,
  needsReview: needsReview,
);

Future<({_FakeReviewGateway review, List<_FakeQuickAdd> quickAdd})> _pump(
  WidgetTester tester, {
  List<TransactionEntity> pending = const [],
  List<TransactionEntity> around = const [],
  List<PaymentNotice> notices = const [],
  WorkspaceRole role = WorkspaceRole.owner,
}) async {
  tester.view.physicalSize = const Size(420, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final review = _FakeReviewGateway();
  final quickAdd = <_FakeQuickAdd>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentRoleProvider.overrideWithValue(role),
        currentTenantIdProvider.overrideWithValue('t1'),
        currentUserIdProvider.overrideWithValue('u1'),
        isOnlineProvider.overrideWithValue(true),
        needsReviewProvider.overrideWith((ref) => Stream.value(pending)),
        reviewNeighboursProvider.overrideWith(
          (ref) => Stream.value([...pending, ...around]),
        ),
        reviewGatewayProvider.overrideWithValue(review),
        paymentCaptureGatewayProvider.overrideWithValue(
          _FakeCapture(List.of(notices)),
        ),
        recentLedgerForMatchingProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        merchantHistoryRowsProvider.overrideWith(
          (ref) => Stream.value(const []),
        ),
        categorySettingProvider.overrideWith((ref, key) async => null),
        customExpenseCategoriesProvider.overrideWith(_NoCustomCategories.new),
        customSubcategoriesProvider.overrideWith(_NoCustomSubs.new),
        workspaceAccountsProvider.overrideWith((ref) => Stream.value(const [])),
        quickAddControllerProvider.overrideWith(
          (ref) => (_FakeQuickAdd(ref)..also(quickAdd.add)),
        ),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const ReviewScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return (review: review, quickAdd: quickAdd);
}

void main() {
  testWidgets('nothing waiting shows the empty state', (tester) async {
    await _pump(tester);
    expect(find.text('Nothing to review'), findsOneWidget);
  });

  testWidgets('a pending row confirms, and Confirm all takes the rest', (
    tester,
  ) async {
    final fakes = await _pump(
      tester,
      pending: [
        _txn('a', 'UBER'),
        _txn('b', 'Swiggy', amount: '250', hour: 9),
        _txn('c', 'Zomato', amount: '120', hour: 8),
      ],
    );
    expect(find.text('Imported (3)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('review-confirm-a')));
    await tester.pumpAndSettle();
    expect(fakes.review.confirmed, [
      ['a'],
    ]);
    expect(find.text('Imported (2)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('review-confirm-all')));
    await tester.pumpAndSettle();
    expect(fakes.review.confirmed.last, ['b', 'c']);
    expect(find.text('Nothing to review'), findsOneWidget);
  });

  testWidgets('a likely duplicate says so and offers Keep both', (
    tester,
  ) async {
    await _pump(
      tester,
      pending: [_txn('p', 'UPI/DR/412345678901/UBER INDIA/YESB/uber@ybl')],
      around: [_txn('m', 'Uber', needsReview: false, hour: 11)],
    );
    expect(
      find.textContaining('Looks like a duplicate of ₹385'),
      findsOneWidget,
    );
    expect(find.text('Keep both'), findsOneWidget);
    expect(find.byTooltip('Delete this one'), findsOneWidget);
  });

  testWidgets('a viewer sees the rows but no buttons', (tester) async {
    await _pump(
      tester,
      pending: [_txn('a', 'UBER')],
      role: WorkspaceRole.viewer,
    );
    expect(find.text('Imported (1)'), findsOneWidget);
    expect(find.byKey(const Key('review-confirm-a')), findsNothing);
    expect(
      find.text('View only: an owner or admin confirms these.'),
      findsOneWidget,
    );
  });

  testWidgets('a detected payment is saved in one tap and leaves the queue', (
    tester,
  ) async {
    final fakes = await _pump(
      tester,
      notices: [
        PaymentNotice(
          id: 'n1',
          packageName: 'com.google.android.apps.nbu.paisa.user',
          title: '₹385 paid to Uber',
          text: '',
          postedAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
      ],
    );
    expect(find.text('From your payment apps (1)'), findsOneWidget);

    await tester.tap(find.byKey(const Key('detected-confirm-n1')));
    await tester.pumpAndSettle();
    final saved = fakes.quickAdd.single.saved.single;
    expect(saved.amount, Money.parse('385'));
    expect(saved.note, contains('Uber'));
    expect(find.text('From your payment apps (1)'), findsNothing);
  });
}
