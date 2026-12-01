import 'package:finroot_mobile/features/investments/domain/dividend_links.dart';
import 'package:finroot_mobile/features/investments/domain/investment.dart';
import 'package:flutter_test/flutter_test.dart';

// The same cases as the web's dividendLinks.test.ts.
var _n = 0;
InvestmentRecord stock(
  Map<String, dynamic> fields, {
  String asset = 'stocks',
}) => InvestmentRecord(
  id: 'r${_n++}',
  asset: asset,
  currency: 'INR',
  fields: fields,
  derived: const {},
);

// A Kite holdings import: name and ticker are the trading symbol.
const symbols = [
  'ABCAPITAL', 'ARE&M', 'DRREDDY', 'EXIDEIND', 'GOLDBEES', 'IRFC', //
  'JYOTHYLAB', 'KARURVYSYA', 'MUTHOOTFIN', 'NATCOPHARM', 'PFC', 'TATAPOWER',
  'TATASTEEL', 'TMB', 'TMCV', 'TMPV', 'YESBANK',
];
final holdings = [
  for (final s in symbols) stock({'name': s, 'ticker': 'NSE:$s'}),
];

/// The stock one dividend links to among [holdings].
String? linkOf(String description, [List<InvestmentRecord>? among]) {
  final totals = dividendsByStock([
    (description: description, amount: 1, date: DateTime(2026, 11, 30)),
  ], among ?? holdings);
  return totals.keys.singleOrNull;
}

void main() {
  group('the company a dividend SMS names', () {
    const cases = {
      'Power Finance Corporation · Tamilnad Mercantile Bank …6789': 'PFC',
      'Tamilnad Mercantile Bank · Tamilnad Mercantile Bank …6789': 'TMB',
      'Karur Vysya Bank': 'KARURVYSYA',
      'The Karur Vysya Bank Ltd': 'KARURVYSYA',
      'Tata Steel Limited': 'TATASTEEL',
      'Tata Power Company Limited': 'TATAPOWER',
      'Amara Raja Energy & Mobility Ltd': 'ARE&M',
      "Dr. Reddy's Laboratories Ltd": 'DRREDDY',
      'Exide Industries Ltd': 'EXIDEIND',
      'Indian Railway Finance Corporation': 'IRFC',
      'Jyothy Labs Limited': 'JYOTHYLAB',
      'Muthoot Finance Ltd': 'MUTHOOTFIN',
      'Natco Pharma Limited': 'NATCOPHARM',
      'Aditya Birla Capital': 'ABCAPITAL',
      'Yes Bank Limited': 'YESBANK',
      'Tata Motors Passenger Vehicles': 'TMPV',
      'PFC final dividend': 'PFC',
    };
    cases.forEach((description, want) {
      test('$description → $want', () => expect(linkOf(description), want));
    });

    test('never the bank the dividend reached', () {
      expect(
        linkOf('Infosys Limited · Tamilnad Mercantile Bank …6789'),
        isNull,
      );
    });

    test('nothing for a company not held, or plain words', () {
      expect(linkOf('Coal India Ltd'), isNull);
      expect(linkOf('Tata Motors Limited'), isNull);
      expect(
        linkOf('Dividend received', [
          ...holdings,
          stock({'name': 'REC', 'ticker': 'NSE:REC'}),
        ]),
        isNull,
      );
    });
  });

  test("adds a holding's dividends", () {
    final totals = dividendsByStock([
      (
        description:
            'Power Finance Corporation · Tamilnad Mercantile Bank …6789',
        amount: 73.8,
        date: DateTime(2026, 11, 30),
      ),
      (
        description:
            'Power Finance Corporation · Tamilnad Mercantile Bank …6789',
        amount: 63,
        date: DateTime(2026, 8, 21),
      ),
      (description: 'Coal India Ltd', amount: 50, date: DateTime(2026, 9, 2)),
    ], holdings);
    final pfc = totals['PFC']!;
    expect(pfc.total, 136.8);
    expect(pfc.count, 2);
    expect(pfc.last, DateTime(2026, 11, 30));
    expect(totals, hasLength(1));
  });

  test('a holding added by name, and every purchase of one stock', () {
    final byName = stock({'name': 'Power Finance Corporation Ltd'});
    expect(stockKeyOf(byName), 'POWER FINANCE CORPORATION');
    expect(linkOf('Power Finance Corporation', [byName]), stockKeyOf(byName));
    expect(
      stockKeyOf(stock({'ticker': 'NSE:PFC'})),
      stockKeyOf(stock({'ticker': 'PFC.NS'})),
    );
  });

  test('only shares', () {
    expect(stockKeyOf(stock({'name': 'PFC'}, asset: 'mutual_funds')), isNull);
  });

  test('symbolWordsUsed', () {
    expect(symbolWordsUsed('PFC', ['POWER', 'FINANCE', 'CORPORATION']), 3);
    expect(symbolWordsUsed('KARURVYSYA', ['KARUR', 'VYSYA', 'BANK']), 2);
    expect(symbolWordsUsed('TMCV', ['TAMILNAD', 'MERCANTILE', 'BANK']), 0);
  });
}
