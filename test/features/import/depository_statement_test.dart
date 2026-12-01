import 'package:finroot_mobile/features/import/domain/depository_statement.dart';
import 'package:finroot_mobile/features/import/domain/holdings_import.dart';
import 'package:flutter_test/flutter_test.dart';

final _nsdl =
    '''NSDL Consolidated Account Statement
Statement for the period from 01-Oct-2026 to 31-Oct-2026
NSDL Demat Account   DP ID: IN300000   Client ID: 12345678
ISIN  Security  Current Bal.  Frozen Bal.  Pledged Bal.  Market Price  Value
INE002A01018 RELIANCE INDUSTRIES LIMITED 10.000 0.000 0.000 2,945.10 29,451.00
INE154A01025 ITC LIMITED# 400.000 0.000 0.000 455.00 1,82,000.00
CDSL Demat Account   BO ID: 1208160000000000
INE154A01025 ITC LIMITED 100.000 0.000 455.00 45,500.00
INF204KB14I2 NIPPON INDIA ETF NIFTY 50 BEES 50.000 0.000 245.10 12,255.00
Mutual Fund Folios
ISIN  Scheme  Folio No.  Closing Bal (Units)  NAV  Cumulative Amount Invested  Valuation  Unrealised Profit/(Loss)
INF879O01027 Parag Parikh Flexi Cap Fund - Direct Plan Growth 12345/67 1,000.000 85.00 60,000.00 85,000.00 25,000.00
INF109K01Z48 ICICI Prudential Nifty 50 Index Fund 9988776 200.000 210.50 45,000.00 42,100.00 (2,900.00)
Total Portfolio Value 3,96,306.00'''
        .split('\n');

void main() {
  group('isDepositoryText', () {
    test('knows an NSDL / CDSL statement, and not a CAMS one', () {
      expect(isDepositoryText(_nsdl.join('\n')), isTrue);
      expect(
        isDepositoryText(
          'Consolidated Account Statement CAMS ISIN: INF179K01UT0 Closing Unit Balance: 1',
        ),
        isFalse,
      );
    });
  });

  group('parseDepositoryLines', () {
    final rows = parseDepositoryLines(_nsdl);
    HoldingImportRow by(String isin) => rows.firstWhere((r) => r.isin == isin);

    test('one row per security; headers and totals are not rows', () {
      expect(rows.map((r) => r.isin), [
        'INE002A01018',
        'INE154A01025',
        'INF204KB14I2',
        'INF879O01027',
        'INF109K01Z48',
      ]);
    });

    test("a share: quantity and price found whatever the columns between them; no cost, so today's price", () {
      final r = by('INE002A01018');
      expect(r.name, 'RELIANCE INDUSTRIES LIMITED');
      expect(r.quantity, 10);
      expect(r.price, 2945.1);
      expect(r.ltp, 2945.1);
      expect(r.exchange, 'NSE');
      // Named, not symbolled: the ticker is looked up by ISIN.
      expect(r.needsTicker, isTrue);
    });

    test('the same share in two demat accounts is added into one', () {
      final r = by('INE154A01025');
      expect(r.name, 'ITC LIMITED');
      expect(r.quantity, 500);
      expect(r.ltp, 455);
    });

    test('a number in the name stays in the name', () {
      final r = by('INF204KB14I2');
      expect(r.name, 'NIPPON INDIA ETF NIFTY 50 BEES');
      expect(r.quantity, 50);
      expect(r.ltp, 245.1);
      expect(r.needsTicker, isFalse);
    });

    test('a fund folio: units, NAV and the amount invested; the folio number is not the name', () {
      final r = by('INF879O01027');
      expect(r.name, 'Parag Parikh Flexi Cap Fund - Direct Plan Growth');
      expect(r.quantity, 1000);
      expect(r.ltp, 85);
      expect(r.exchange, isNull);
      expect(r.needsTicker, isFalse);
      expect(r.price * 1000, closeTo(60000, 0.01));
      // A folio number without a slash, and a loss in brackets, don't confuse it.
      expect(by('INF109K01Z48').name, 'ICICI Prudential Nifty 50 Index Fund');
      expect(by('INF109K01Z48').price * 200, closeTo(45000, 0.01));
    });
  });
}
