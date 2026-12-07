import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/live_price_gateway.dart';
import '../domain/live_price.dart';
import '../domain/returns.dart';

/// The Nifty 50's daily closes, bundled with the app (R6): the same file the
/// web ships (scripts/nifty50-history.mjs writes both). Null when it cannot
/// be read — the comparison then simply does not show.
final nifty50SeriesProvider = FutureProvider<IndexSeries?>((ref) async {
  try {
    final raw = await rootBundle.loadString(kNifty50Asset);
    return IndexSeries.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    return null;
  }
}, name: 'nifty50Series');

const kNifty50Asset = 'assets/data/nifty50_closes.json';
const kNifty50Want = LiveWant(LiveProvider.yahoo, '^NSEI');

/// Today's Nifty 50 from the live-price function, to bridge the days since
/// the bundled closes end. Null on any failure: the last bundled close stands.
final nifty50LiveProvider = FutureProvider<double?>((ref) async {
  try {
    final prices = await ref.watch(livePriceGatewayProvider).fetch(const [
      kNifty50Want,
    ]);
    final v = prices[kNifty50Want.key];
    return v != null && v > 0 ? v : null;
  } catch (_) {
    return null;
  }
}, name: 'nifty50Live');
