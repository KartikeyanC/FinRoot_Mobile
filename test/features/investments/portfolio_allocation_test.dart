import 'package:finroot_mobile/features/investments/domain/investment.dart';
import 'package:finroot_mobile/features/investments/domain/portfolio_allocation.dart';
import 'package:flutter_test/flutter_test.dart';

// The same cases as the web's src/lib/portfolioAllocation.test.ts.

var _n = 0;
InvestmentRecord stock(
  String ticker,
  double invested,
  double current, [
  String currency = 'INR',
]) => InvestmentRecord(
  id: 's${++_n}',
  asset: 'stocks',
  currency: currency,
  fields: {'ticker': ticker, 'name': ticker, 'current': '$current'},
  derived: {'total': invested},
);

InvestmentRecord fund(String scheme, double invested, double current) =>
    InvestmentRecord(
      id: 'f${++_n}',
      asset: 'mutual_funds',
      currency: 'INR',
      fields: {'scheme': scheme, 'invested': '$invested'},
      derived: {'currentValue': current},
    );

void main() {
  group('buildAllocation', () {
    test('merges two purchases of the same stock into one holding', () {
      final a = buildAllocation([
        stock('TMB', 100, 120),
        stock('NSE:TMB', 50, 60),
        stock('ITC', 100, 90),
      ]);
      expect(a.holdings.map((h) => h.name), ['TMB', 'ITC']);
      final tmb = a.holdings.first;
      expect(tmb.records, 2);
      expect(tmb.current, 180);
      expect(tmb.invested, 150);
      expect(tmb.returnPct, closeTo(20, 1e-9));
    });

    test('works out share of the portfolio and of the type', () {
      final a = buildAllocation([
        stock('TMB', 100, 300),
        stock('ITC', 100, 100),
        fund('UTI Nifty 50', 80, 100),
      ]);
      expect(a.current, 500);
      final [tmb, itc, uti] = a.holdings;
      expect(tmb.share, closeTo(60, 1e-9));
      expect(tmb.shareOfType, closeTo(75, 1e-9));
      expect(itc.share, closeTo(20, 1e-9));
      expect(uti.shareOfType, closeTo(100, 1e-9));
      expect(
        [for (final t in a.types) (t.type, t.count, t.share.round())],
        [('Stocks', 2, 80), ('Mutual Funds', 1, 20)],
      );
      expect(a.holdings.map((h) => h.rank), [1, 2, 3]);
    });

    test('converts foreign holdings to rupees', () {
      final a = buildAllocation([
        stock('AAPL', 10, 10, 'USD'),
        stock('TMB', 10, 10),
      ]);
      final aapl = a.holdings.firstWhere((h) => h.name == 'AAPL');
      expect(aapl.current, greaterThan(10));
      expect(aapl.share, greaterThan(50));
    });

    test('counts a priced holding at its live value', () {
      final a = buildAllocation(
        [
          const InvestmentRecord(
            id: 'x',
            asset: 'stocks',
            currency: 'INR',
            fields: {
              'ticker': 'NSE:ITC',
              'name': 'ITC',
              'quantity': '10',
              'invested': '100',
              'current': '100',
              '_mobile': '1',
            },
            derived: {},
          ),
        ],
        {'yahoo:ITC.NS': 30},
      );
      expect(a.current, 300);
    });

    test('skips empty records and handles an empty portfolio', () {
      expect(buildAllocation([stock('X', 0, 0)]).holdings, isEmpty);
      final empty = buildAllocation([]);
      expect(empty.current, 0);
      expect(empty.returnPct, 0);
      expect(flowNodes(empty), isEmpty);
    });
  });

  group('flowNodes', () {
    final many = buildAllocation([
      for (var i = 0; i < 60; i++) stock('S$i', 1000, 2000 - i * 10),
      for (var i = 0; i < 15; i++) fund('F$i', 1000, 1000 - i * 10),
    ]);

    test('keeps a fixed size however many holdings there are', () {
      final nodes = flowNodes(many);
      final named = nodes.where((x) => x.holding != null).length;
      final others = nodes.where((x) => x.others != null).toList();
      expect(named, lessThanOrEqualTo(12));
      expect(others.map((o) => assetLabel(o.asset)), [
        'Stocks',
        'Mutual Funds',
      ]);
      expect(others.fold(0, (s, o) => s + o.others!) + named, 75);
      expect(
        nodes.fold(0.0, (s, x) => s + x.value),
        closeTo(many.current, 1e-6),
      );
    });

    test('gives every type at least one named holding', () {
      final nodes = flowNodes(many, 3);
      expect(
        nodes.where((x) => x.holding != null && x.asset == 'mutual_funds'),
        hasLength(1),
      );
    });

    test("names a single leftover instead of writing '1 other'", () {
      final small = buildAllocation([
        stock('A', 1, 10),
        stock('B', 1, 5),
        fund('F', 1, 3),
      ]);
      final nodes = flowNodes(small, 2);
      expect(nodes.any((x) => x.others == 1), isFalse);
      expect(nodes.map((x) => x.label), ['A', 'B', 'F']);
    });
  });

  group('filterHoldings', () {
    final a = buildAllocation([
      stock('SBIN', 100, 150),
      stock('TMB', 100, 300),
      fund('SBI Small Cap', 100, 80),
    ]);
    List<String> names(List<AllocationHolding> l) => [
      for (final h in l) h.name,
    ];

    test('searches names and filters by type', () {
      expect(names(filterHoldings(a.holdings, query: 'sbi')), [
        'SBIN',
        'SBI Small Cap',
      ]);
      expect(names(filterHoldings(a.holdings, query: 'sbi', asset: 'stocks')), [
        'SBIN',
      ]);
    });

    test('sorts by any column, both ways', () {
      expect(
        names(filterHoldings(a.holdings, sort: AllocationSort.returnPct)),
        ['TMB', 'SBIN', 'SBI Small Cap'],
      );
      expect(
        names(filterHoldings(a.holdings, sort: AllocationSort.name, asc: true)),
        ['SBI Small Cap', 'SBIN', 'TMB'],
      );
      expect(filterHoldings(a.holdings, asc: true).first.name, 'SBI Small Cap');
    });
  });
}
