import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/sync/application/sync_status.dart';
import 'package:finroot_mobile/features/sync/presentation/sync_status_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> pumpBanner(WidgetTester tester, SyncStatusView view) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [syncStatusProvider.overrideWithValue(view)],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(body: SyncStatusBanner()),
      ),
    ),
  );
  await tester.pump();
}

SyncStatusView refused(int n, String? reason) => SyncStatusView(
  tone: SyncTone.problem,
  online: true,
  pendingCount: 0,
  failedCount: n,
  failedReason: reason,
);

void main() {
  testWidgets('one refused change shows why', (tester) async {
    await pumpBanner(
      tester,
      refused(1, 'Its account was deleted. Edit it and pick another account.'),
    );
    expect(
      find.text(
        "1 change didn't sync: Its account was deleted. "
        'Edit it and pick another account.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('several refused changes show the latest reason', (tester) async {
    await pumpBanner(tester, refused(3, 'Its tracker was deleted.'));
    expect(
      find.text("3 changes didn't sync. The latest: Its tracker was deleted."),
      findsOneWidget,
    );
  });

  testWidgets('with no stored reason it points to the transaction', (
    tester,
  ) async {
    await pumpBanner(tester, refused(1, null));
    expect(find.textContaining('marked "Not synced"'), findsOneWidget);
  });
}
