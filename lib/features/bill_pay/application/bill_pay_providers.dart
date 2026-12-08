import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../data/bbps_gateway.dart';

/// "Pay bills" is switched on: bbps answers its ping with ok and ready.
/// Pinged only when signed in and online, with a 10 s timeout, as bank sync
/// does.
final billPayAvailableProvider = FutureProvider<bool>((ref) async {
  if (!ref.watch(isSignedInProvider) || !ref.watch(isOnlineProvider)) {
    return false;
  }
  return ref.watch(bbpsGatewayProvider).available();
}, name: 'billPayAvailable');

/// The billers of one category.
final billersProvider = FutureProvider.family<List<Biller>, String>(
  (ref, category) => ref.watch(bbpsGatewayProvider).billers(category),
  name: 'billers',
);
