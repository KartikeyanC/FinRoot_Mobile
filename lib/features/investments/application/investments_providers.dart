import 'package:decimal/decimal.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money.dart';
import '../../../domain/constants.dart';
import '../../privacy/investment_privacy.dart';
import '../../transactions/data/transactions_repository.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/investments_gateway.dart';
import '../data/live_price_gateway.dart';
import '../domain/dividend_links.dart';
import '../domain/holding_accounts.dart';
import '../domain/investment.dart';
import '../domain/live_price.dart';

/// Every investment holding in the workspace, private accounts included —
/// live from PostgREST (not cached). Invalidate this one to refresh.
///
/// Show [investmentsProvider] instead: this is for the few places that must
/// count everything (the saved net-worth history) or name the private
/// accounts to their owner.
final allInvestmentsProvider = FutureProvider<List<InvestmentRecord>>((
  ref,
) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return const [];
  return ref.watch(investmentsGatewayProvider).list(tenantId);
}, name: 'allInvestments');

/// The holdings to show: [allInvestmentsProvider] without the private
/// accounts while those are locked. Every total, Home card and list reads
/// this one. To refresh it, invalidate [allInvestmentsProvider].
final investmentsProvider = FutureProvider<List<InvestmentRecord>>((ref) {
  final hidden = ref.watch(
    investmentPrivacyProvider.select((p) => p.hiddenAccounts),
  );
  List<InvestmentRecord> shown(List<InvestmentRecord> all) => hidden.isEmpty
      ? all
      : [
          for (final r in all)
            if (!hidden.contains(accountOf(r))) r,
        ];
  // Watch the future, read the value: watching both would leave a reader of
  // this future (the net-worth snapshot) waiting on a build that was dropped.
  final loading = ref.watch(allInvestmentsProvider.future);
  final all = ref.read(allInvestmentsProvider);
  if (!all.hasValue) return loading.then(shown);
  // At once whenever there is a list, even while it refreshes: waiting would
  // keep the unfiltered list on screen after private accounts lock.
  if (all.isLoading) {
    loading.then((_) {
      if (ref.mounted) ref.invalidateSelf();
    }, onError: (_) {}).ignore();
  }
  return shown(all.requireValue);
}, name: 'investments');

/// What the private accounts hold, while they are locked: empty when nothing
/// is hidden, null when it is not known yet.
final _hiddenRecordsProvider = Provider<List<InvestmentRecord>?>((ref) {
  final hidden = ref.watch(
    investmentPrivacyProvider.select((p) => p.hiddenAccounts),
  );
  if (hidden.isEmpty) return const [];
  final all = ref.watch(allInvestmentsProvider).value;
  return all == null
      ? null
      : [
          for (final r in all)
            if (hidden.contains(accountOf(r))) r,
        ];
}, name: 'hiddenRecords');

/// Tickers only a locked private account holds, so their price alerts can be
/// left out too. Null when that is not known yet.
final hiddenSymbolsProvider = Provider<Set<String>?>((ref) {
  final hidden = ref.watch(_hiddenRecordsProvider);
  if (hidden == null) return null;
  Set<String> symbols(Iterable<InvestmentRecord> rs) => {
    for (final r in rs) ?resolveLiveSymbol(r)?.symbol,
  };
  final shown = hidden.isEmpty
      ? const <InvestmentRecord>[]
      : ref.watch(investmentsProvider).value ?? const [];
  return symbols(hidden).difference(symbols(shown));
}, name: 'hiddenSymbols');

class PortfolioSummary {
  const PortfolioSummary({
    required this.invested,
    required this.current,
    required this.byAsset,
  });

  final Money invested;
  final Money current;

  /// asset → current value, largest first.
  final List<MapEntry<String, Money>> byAsset;

  Money get gain => current - invested;
  double get returnPct {
    final i = invested.amount.toDouble();
    return i == 0 ? 0 : (gain.amount.toDouble() / i * 100);
  }
}

/// Totals for [records]. Holdings with a live price and quantity count at
/// live value; others at their stored current value. Default [prices] is
/// empty, i.e. stored values only.
PortfolioSummary summarisePortfolio(
  Iterable<InvestmentRecord> records, [
  Map<String, double> prices = const {},
]) {
  var invested = Money.zero();
  var current = Money.zero();
  final byAsset = <String, Money>{};
  for (final r in records) {
    // V1 sums figures as-is (INR assumption, like the web portfolio totals).
    final value = Money(
      Decimal.parse(effectiveCurrent(r, prices).toStringAsFixed(2)),
    );
    invested = invested + Money(r.invested.amount);
    current = current + value;
    byAsset[r.asset] = (byAsset[r.asset] ?? Money.zero()) + value;
  }
  final sorted = byAsset.entries.toList()
    ..sort((a, b) => b.value.amount.compareTo(a.value.amount));
  return PortfolioSummary(
    invested: invested,
    current: current,
    byAsset: sorted,
  );
}

final portfolioSummaryProvider = Provider<PortfolioSummary>((ref) {
  final records = ref.watch(investmentsProvider).value ?? const [];
  final prices = ref.watch(holdingPricesProvider).value ?? const {};
  return summarisePortfolio(records, prices);
}, name: 'portfolioSummary');

/// How often the Investments screen re-asks for live prices while open.
const livePriceRefresh = Duration(seconds: 60);

/// Live prices for every holding that has a ticker or scheme code, keyed like
/// the function answers (`yahoo:ITC.NS`). Empty until holdings load, and on
/// any failure. The screen invalidates this every [livePriceRefresh].
final holdingPricesProvider = FutureProvider<Map<String, double>>((ref) async {
  final records = ref.watch(investmentsProvider).value ?? const [];
  final wants = liveWantsFor(records);
  if (wants.isEmpty) return const {};
  final gateway = ref.watch(livePriceGatewayProvider);
  if (gateway is CheckedLivePriceGateway) {
    final r = await gateway.fetchChecked(wants);
    return LivePrices(r.prices, lookupFailed: r.failed);
  }
  return gateway.fetch(wants);
}, name: 'holdingPrices');

/// True when priceable holdings exist but the last live-price lookup failed
/// - the screen then quietly says it is showing saved values.
final livePricesUnavailableProvider = Provider<bool>((ref) {
  final prices = ref.watch(holdingPricesProvider).value;
  return prices is LivePrices && prices.lookupFailed;
}, name: 'livePricesUnavailable');

/// Dividends received per stock ([stockKeyOf]): the Dividend-category income
/// on this phone, each linked to the holding whose company paid it
/// (`dividend_links.dart`). The phone keeps about the last 180 days, so older
/// dividends show on the web only.
final holdingDividendsProvider = StreamProvider<Map<String, DividendTotal>>((
  ref,
) {
  final tenantId = ref.watch(currentTenantIdProvider);
  final shown = ref.watch(investmentsProvider).value ?? const [];
  final hidden = ref.watch(_hiddenRecordsProvider);
  if (tenantId == null || shown.isEmpty || hidden == null) {
    return Stream.value(const {});
  }
  // Matched against every stock, so a hidden one's dividend is not handed to
  // the next best name; then a stock a locked private account also holds is
  // dropped, since its dividends cannot be split between the accounts.
  final records = [...shown, ...hidden];
  final private = {for (final r in hidden) ?stockKeyOf(r)};
  return ref
      .watch(transactionsRepositoryProvider)
      .watchLedger(
        tenantId,
        type: TxnType.income,
        categories: const {'Dividend'},
        limit: 1000,
      )
      .map(
        (txns) => dividendsByStock([
          for (final t in txns)
            (
              description: t.description ?? '',
              amount: t.amount.amount.toDouble(),
              date: t.occurredAt,
              accountId: t.accountId,
            ),
        ], records)..removeWhere((stock, _) => private.contains(stock)),
      );
}, name: 'holdingDividends');
