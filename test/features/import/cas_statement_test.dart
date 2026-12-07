import 'dart:convert';

import 'package:finroot_mobile/features/import/domain/cas_statement.dart';
import 'package:finroot_mobile/features/import/domain/holdings_import.dart';
import 'package:flutter_test/flutter_test.dart';

// The shape of a CAMS + KFintech detailed CAS, one entry per printed line.
final _cas =
    '''Consolidated Account Statement
01-Apr-2024 To 31-Oct-2026
Folio No: 1234567890 / 0   PAN: ABCDE1234F   KYC: OK  PAN: OK
HDFC Mutual Fund
H03 - HDFC Flexi Cap Fund - Direct Plan - Growth Option (formerly HDFC Equity Fund) - ISIN: INF179K01UT0(Advisor: DIRECT) Registrar : CAMS
Opening Unit Balance: 0.000
15-Apr-2024 Purchase - via Internet 50,000.00 40.123 1,246.17 40.123
10-Jan-2025 Purchase - via Internet 1,00,000.00 80.222 1,246.54 120.345
Closing Unit Balance: 120.345 NAV on 31-Oct-2026: INR 1,800.50 Total Cost Value: 1,50,000.00 Market Value on 31-Oct-2026: INR 2,16,681.17
Folio No: 99887766 / 12   PAN: ABCDE1234F   KYC: OK  PAN: OK
Axis Mutual Fund
B205RG-Axis Bluechip Fund -
Direct Growth - ISIN: INF846K01EW2(Advisor: DIRECT) Registrar : KFINTECH
Opening Unit Balance: 0.000
03-Jun-2025 SIP Purchase 10,000.00 166.667 60.00 166.667
Closing Unit Balance: 166.667 NAV on 31-Oct-2026: INR 65.10
Total Cost Value: 10,000.00 Market Value on 31-Oct-2026: INR 10,850.02
Folio No: 55555 / 1   PAN: ABCDE1234F
P8020 - Parag Parikh Flexi Cap Fund - Direct Plan Growth - ISIN: INF879O01027(Advisor: DIRECT)
Opening Unit Balance: 20.000
02-Feb-2026 Redemption 1,600.00 -20.000 80.00 0.000
Closing Unit Balance: 0.000 NAV on 31-Oct-2026: INR 85.00 Total Cost Value: 0.00 Market Value on 31-Oct-2026: INR 0.00'''
        .split('\n');

void main() {
  group('isCasText', () {
    test('knows a CAS from a broker statement', () {
      expect(isCasText(_cas.join('\n')), isTrue);
      expect(
        isCasText('Tradebook  Symbol  ISIN  Trade Type  Quantity  Price'),
        isFalse,
      );
    });
  });

  group('parseCasLines', () {
    final rows = parseCasLines(_cas);

    // Each trade as (day, units, amount as saved).
    List<(String, double, String)>? trades(HoldingImportRow r) => r.txns == null
        ? null
        : [for (final t in r.txns!) (t.date, t.units, '${t.amount}')];

    test('one row per fund still held; a fully redeemed one is left out', () {
      expect(rows.map((r) => r.isin), ['INF179K01UT0', 'INF846K01EW2']);
    });

    test('reads units, cost, NAV and the first purchase date (Indian digit grouping)', () {
      expect(
        rows[0].asset,
        'HDFC Flexi Cap Fund - Direct Plan - Growth Option',
      );
      expect(rows[0].quantity, 120.345);
      expect(rows[0].ltp, 1800.5);
      expect(rows[0].date, '2024-04-15');
      expect(rows[0].sell, isFalse);
      expect(rows[0].currency, 'INR');
      expect(rows[0].needsTicker, isFalse);
      expect(rows[0].quantity * rows[0].price, closeTo(150000, 0.01));
    });

    test('joins a scheme name that wraps onto the ISIN line, and figures split over lines', () {
      expect(rows[1].asset, 'Axis Bluechip Fund - Direct Growth');
      expect(rows[1].quantity, 166.667);
      expect(rows[1].ltp, 65.1);
      expect(rows[1].quantity * rows[1].price, closeTo(10000, 0.01));
    });

    test('adds the same fund held in two folios into one', () {
      final twice = parseCasLines([
        ..._cas.sublist(0, 9),
        ..._cas.sublist(2, 9),
      ]);
      expect(twice, hasLength(1));
      expect(twice[0].quantity, closeTo(240.69, 0.0005));
      expect(twice[0].quantity * twice[0].price, closeTo(300000, 0.01));
    });

    test('with no cost value, values the fund at its market value', () {
      final r = parseCasLines([
        'X1 - Some Liquid Fund - Direct Growth - ISIN: INF000X01AB1',
        'Closing Unit Balance: 10.000 NAV on 31-Oct-2026: INR 2,000.00 Valuation on 31-Oct-2026: INR 20,000.00',
      ]).first;
      expect(r.quantity * r.price, closeTo(20000, 0.01));
    });

    test('keeps each purchase still held, for the tax-harvest planner', () {
      final lots = rows[0].lots!;
      expect(lots, hasLength(2));
      expect(lots[0].date, '2024-04-15');
      expect(lots[0].qty, 40.123);
      expect(lots[0].cost, 50000 / 40.123);
      expect(lots[1].date, '2025-01-10');
      expect(lots[1].qty, 80.222);
      expect(lots[1].cost, 100000 / 80.222);
    });

    test("a redemption takes the oldest units; an opening balance is dated the period's first day", () {
      final r = parseCasLines([
        '01-Apr-2024 To 31-Oct-2026',
        'P1 - Some Flexi Cap Fund - Direct Growth - ISIN: INF000X01AB1',
        'Opening Unit Balance: 10.000',
        '05-May-2024 Purchase 2,000.00 20.000 100.00 30.000',
        '06-Jun-2025 Redemption (1,800.00) (15.000) 120.00 15.000',
        'Closing Unit Balance: 15.000 NAV on 31-Oct-2026: INR 150.00 Total Cost Value: 1,500.00',
      ]).first;
      // 10 opening units + 5 of the purchase went out; 15 purchase units remain.
      expect(r.lots, hasLength(1));
      expect(r.lots![0].date, '2024-05-05');
      expect(r.lots![0].qty, 15);
      expect(r.lots![0].cost, 100);

      final kept = parseCasLines([
        '01-Apr-2024 To 31-Oct-2026',
        'P1 - Some Flexi Cap Fund - Direct Growth - ISIN: INF000X01AB1',
        'Opening Unit Balance: 10.000',
        '05-May-2024 Purchase 2,000.00 20.000 100.00 30.000',
        'Closing Unit Balance: 30.000 NAV on 31-Oct-2026: INR 150.00 Total Cost Value: 2,800.00',
      ]).first;
      expect(kept.lots, hasLength(2));
      expect(kept.lots![0].date, '2024-04-01');
      expect(kept.lots![0].qty, 10);
      expect(kept.lots![0].cost, 80);
      expect(kept.lots![1].date, '2024-05-05');
      expect(kept.lots![1].qty, 20);
      expect(kept.lots![1].cost, 100);
    });

    test('keeps every purchase and redemption, for XIRR (R6)', () {
      expect(trades(rows[0]), [
        ('2024-04-15', 40.123, '50000'),
        ('2025-01-10', 80.222, '100000'),
      ]);

      final partly = parseCasLines([
        '01-Apr-2024 To 31-Oct-2026',
        'P1 - Some Flexi Cap Fund - Direct Growth - ISIN: INF000X01AB1',
        'Opening Unit Balance: 10.000',
        '05-May-2024 Purchase 2,000.00 20.000 100.00 30.000',
        '06-Jun-2025 Redemption (600.00) (5.000) 120.00 25.000',
        'Closing Unit Balance: 25.000 NAV on 31-Oct-2026: INR 150.00 Total Cost Value: 2,400.00',
      ]).single;
      // The 5 opening units left cost 400 between them: 80 a unit, 800 for all 10.
      expect(trades(partly), [
        ('2024-04-01', 10.0, '800'),
        ('2024-05-05', 20.0, '2000'),
        ('2025-06-06', -5.0, '-600'),
      ]);
    });

    test('no history when the opening units were all redeemed (their cost is unknown)', () {
      final r = parseCasLines([
        '01-Apr-2024 To 31-Oct-2026',
        'P1 - Some Flexi Cap Fund - Direct Growth - ISIN: INF000X01AB1',
        'Opening Unit Balance: 10.000',
        '05-May-2024 Purchase 2,000.00 20.000 100.00 30.000',
        '06-Jun-2025 Redemption (1,800.00) (15.000) 120.00 15.000',
        'Closing Unit Balance: 15.000 NAV on 31-Oct-2026: INR 150.00 Total Cost Value: 1,500.00',
      ]).single;
      expect(r.lots, hasLength(1));
      expect(r.txns, isNull);
    });

    test('two folios of one fund: their trades together, oldest first', () {
      List<String> folio(String closing, List<String> trades) => [
        'Folio No: 2222 / 1   PAN: ABCDE1234F',
        'H03 - HDFC Flexi Cap Fund - Direct Plan - Growth Option - ISIN: INF179K01UT0(Advisor: DIRECT)',
        'Opening Unit Balance: 0.000',
        ...trades,
        'Closing Unit Balance: $closing NAV on 31-Oct-2026: INR 1,800.50 Total Cost Value: 3,703.50',
      ];
      const buys = [
        '01-Jun-2024 Purchase - via Internet 2,469.00 2.000 1,234.50 2.000',
        '10-Jan-2025 Purchase - via Internet 1,234.50 1.000 1,234.50 3.000',
      ];
      final twice = parseCasLines([
        ..._cas.sublist(0, 9),
        ...folio('3.000', buys),
      ]).single;
      // On one day, the first folio's trade stays first.
      expect(trades(twice), [
        ('2024-04-15', 40.123, '50000'),
        ('2024-06-01', 2.0, '2469'),
        ('2025-01-10', 80.222, '100000'),
        ('2025-01-10', 1.0, '1234.5'),
      ]);

      // A folio whose history doesn't add up leaves the fund without one.
      final unread = parseCasLines([
        ..._cas.sublist(0, 9),
        ...folio('4.000', buys),
      ]).single;
      expect(unread.txns, isNull);
    });

    test("no lots when they don't add up to the closing balance", () {
      final r = parseCasLines([
        'P1 - Some Flexi Cap Fund - Direct Growth - ISIN: INF000X01AB1',
        '05-May-2024 Purchase 2,000.00 20.000 100.00 20.000',
        'Closing Unit Balance: 25.000 NAV on 31-Oct-2026: INR 150.00 Total Cost Value: 2,500.00',
      ]).first;
      expect(r.lots, isNull);
      expect(r.txns, isNull);
    });

    test('becomes mutual-fund holdings in Investments', () {
      final holdings = rowsToHoldings(rows);
      expect(holdings.map((h) => h.isFund), [true, true]);
      final rec = holdingToInvestmentRow(
        holdings[0],
        tenantId: 't1',
        now: '2026-11-04T00:00:00Z',
      );
      expect(rec['asset'], 'mutual_funds');
      final fields = rec['fields'] as Map<String, dynamic>;
      expect(fields['units'], '120.345');
      expect(fields['invested'], '150000');
      expect(fields['nav'], '1800.5');
      expect(fields['isin'], 'INF179K01UT0');
      expect(jsonDecode(fields['_lots'] as String), [
        ['2024-04-15', 40.123, 1246.1680],
        ['2025-01-10', 80.222, 1246.5408],
      ]);
      // The web's JSON.stringify, character for character.
      expect(
        fields['_txns'],
        '[["2024-04-15",40.123,50000],["2025-01-10",80.222,100000]]',
      );
      expect(jsonDecode(fields['_txns'] as String), [
        ['2024-04-15', 40.123, 50000],
        ['2025-01-10', 80.222, 100000],
      ]);
    });
  });
}
