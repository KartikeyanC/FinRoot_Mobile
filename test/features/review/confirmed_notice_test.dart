import 'package:finroot_mobile/features/import/data/import_gateway.dart';
import 'package:finroot_mobile/features/payment_capture/application/payment_capture_controller.dart';
import 'package:finroot_mobile/features/payment_capture/data/payment_capture_gateway.dart';
import 'package:finroot_mobile/features/payment_capture/domain/detected_payment.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Capture implements PaymentCaptureGateway {
  _Capture(this.notices);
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

void main() {
  test('the queue JSON carries the Confirm button press', () {
    final n = PaymentNotice.fromJson({
      'id': 'n1',
      'package': 'com.phonepe.app',
      'title': '₹385 paid to Uber',
      'text': '',
      'postedAt': 1764750000000,
      'confirmed': true,
    });
    expect(n.confirmed, isTrue);
    expect(
      PaymentNotice.fromJson({'id': 'n2', 'postedAt': 1764750000000}).confirmed,
      isFalse,
    );
  });

  test(
    'confirmed notices reach the state, and leave it once resolved',
    () async {
      final now = DateTime.now().subtract(const Duration(minutes: 5));
      final container = ProviderContainer(
        overrides: [
          paymentCaptureGatewayProvider.overrideWithValue(
            _Capture([
              PaymentNotice(
                id: 'n1',
                packageName: 'com.google.android.apps.nbu.paisa.user',
                title: '₹385 paid to Uber',
                text: '',
                postedAt: now,
                confirmed: true,
              ),
              PaymentNotice(
                id: 'n2',
                packageName: 'com.google.android.apps.nbu.paisa.user',
                title: '₹120 paid to Zomato',
                text: '',
                postedAt: now,
              ),
            ]),
          ),
        ],
      );
      addTearDown(container.dispose);
      final state = await container.read(paymentCaptureProvider.future);
      expect(state.payments, hasLength(2));
      expect(state.confirmedNoticeIds, {'n1'});

      final uber = state.payments.firstWhere((p) => p.noticeIds.contains('n1'));
      await container.read(paymentCaptureProvider.notifier).resolve(uber);
      expect(
        container.read(paymentCaptureProvider).value!.confirmedNoticeIds,
        isEmpty,
      );
    },
  );

  test('a missing review_status column is recognised', () {
    expect(
      isMissingReviewColumn(
        const PostgrestException(
          message:
              "Could not find the 'review_status' column of 'transactions' in "
              'the schema cache',
          code: 'PGRST204',
        ),
      ),
      isTrue,
    );
    expect(
      isMissingReviewColumn(
        const PostgrestException(message: 'permission denied', code: '42501'),
      ),
      isFalse,
    );
  });
}
