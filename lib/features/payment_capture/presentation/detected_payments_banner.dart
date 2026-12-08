import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design/design.dart';
import '../../review/application/review_providers.dart';
import '../../review/presentation/review_screen.dart';
import '../application/payment_capture_controller.dart';

/// "3 to review" on Home, above the cards: imported rows waiting in To review
/// plus payments detected on this phone, shown only while something is
/// waiting. Not one of the movable cards: it asks for action, so it stays at
/// the top. [route] is still the detection set-up page and the pop-up's
/// target; the pill opens To review.
class DetectedPaymentsBanner extends ConsumerStatefulWidget {
  const DetectedPaymentsBanner({super.key});

  static const route = '/detected-payments';

  @override
  ConsumerState<DetectedPaymentsBanner> createState() =>
      _DetectedPaymentsBannerState();
}

class _DetectedPaymentsBannerState
    extends ConsumerState<DetectedPaymentsBanner> {
  // New payments land while FinRoot is in the background.
  late final _lifecycle = AppLifecycleListener(
    onResume: () => ref.read(paymentCaptureProvider.notifier).refresh(),
  );

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = ref.watch(reviewCountProvider);
    if (count == 0) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: InfoPill(
        key: const Key('review-pill'),
        icon: Icons.inbox_outlined,
        text: '$count to review',
        detail: 'Confirm in one tap',
        onTap: () => context.push(ReviewScreen.route),
      ),
    );
  }
}
