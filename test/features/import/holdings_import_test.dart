import 'dart:convert';
import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/features/import/domain/holdings_import.dart';
import 'package:finroot_mobile/features/import/domain/import_rows.dart';
import 'package:finroot_mobile/features/import/domain/pdf_statement.dart';
import 'package:flutter_test/flutter_test.dart';

List<List<Object?>> _csv(List<String> lines) =>
    csvTable(utf8.encode(lines.join('\n')));

List<ImportedHolding> _holdings(List<String> lines) =>
    rowsToHoldings(holdingRowsFromTable(_csv(lines)));

void main() {
  group('holdingColumnOf — a header read by meaning (same as the web)', () {
    const cases = {
      'Instrument': HoldingColumn.symbol,
      'Qty.': HoldingColumn.quantity,
      'Avg. cost': HoldingColumn.price,
      'LTP': HoldingColumn.ltp,
      'Invested': HoldingColumn.invested,
      'Cur. val': HoldingColumn.value,
      'Quantity Available': HoldingColumn.quantity,
      'Previous Closing Price': HoldingColumn.ltp,
      'trade_type': HoldingColumn.action,
      'Stock Name': HoldingColumn.name,
      'Average buy price': HoldingColumn.price,
      'Buy value': HoldingColumn.invested,
      'Closing value': HoldingColumn.value,
      'Units': HoldingColumn.quantity,
      'Stock Symbol': HoldingColumn.symbol,
      'ISIN Code': HoldingColumn.isin,
      'Current Market Price': HoldingColumn.ltp,
      'Value at Cost': HoldingColumn.invested,
      'Avg NAV': HoldingColumn.price,
      'Current NAV': HoldingColumn.ltp,
      'No. of Shares': HoldingColumn.quantity,
      'Asset Type': HoldingColumn.kind,
      'Buy Date': HoldingColumn.date,
    };
    cases.forEach((header, meaning) {
      test('$header → ${meaning.name}', () {
        expect(holdingColumnOf(header), meaning);
      });
    });

    test('ignores profit, change, folio, pledged units and bank columns', () {
      for (final h in [
        'P&L',
        'Net chg.',
        'Day chg.',
        'Unrealised P&L',
        'XIRR',
        'Folio No.',
        'Quantity Pledged (Margin)',
        'Narration',
        'Closing Balance',
        'Withdrawal Amt.',
      ]) {
        expect(holdingColumnOf(h), isNull, reason: h);
      }
    });

    test('knows a holdings header from a bank statement or the template', () {
      expect(
        isHoldingsHeader(['Instrument', 'Qty.', 'Avg. cost', 'LTP']),
        true,
      );
      expect(
        isHoldingsHeader([
          'Date',
          'Narration',
          'Withdrawal Amt.',
          'Closing Balance',
        ]),
        false,
      );
      expect(
        isHoldingsHeader(['date', 'type', 'amount', 'category', 'description']),
        false,
      );
    });
  });

  group('a Kite holdings download', () {
    const kite = [
      '"Instrument","Qty.","Avg. cost","LTP","Invested","Cur. val","P&L","Net chg.","Day chg.",""',
      '"TATASTEEL",110,90.91,165.6,9999.95,18216,8216.05,82.16,0.91,""',
      '"ARE&M",12,478.55,725.8,5742.55,8709.6,2967.05,51.67,-0.43,""',
      '"GOLDBEES",210,78.99,102.42,16587.35,21508.2,4920.85,29.67,-1.31,""',
    ];

    test(
      'every stock with its quantity, exact invested total and last price',
      () {
        final hs = _holdings(kite);
        expect(hs.map((h) => h.ticker), [
          'NSE:TATASTEEL',
          'NSE:ARE&M',
          'NSE:GOLDBEES',
        ]);
        expect(hs.first.qty, 110);
        expect(hs.first.invested, 9999.95);
        expect(hs.first.ltp, 165.6);
        expect(hs.every((h) => !h.isFund), true);
      },
    );

    test('is recognised as Zerodha', () {
      expect(brokerFromHeader(_csv(kite)), 'Zerodha');
    });
  });

  group('holdings files FinRoot has never seen', () {
    test(
      'Groww-style: title rows above, names not symbols, worked-out average',
      () {
        final rows = holdingRowsFromTable(
          _csv([
            'Name,A Investor',
            'Holdings statement as on 01-12-2026',
            '',
            'Stock Name,ISIN,Quantity,Average buy price,Buy value,Closing price,Closing value,Unrealised P&L',
            'RELIANCE INDUSTRIES LTD,INE002A01018,10,2450.5,24505,2890,28900,4395',
            'TATA STEEL LIMITED,,110,,"10,000.10",165.6,18216,8216',
            'Total,,,,34505.10,,47116,',
          ]),
        );
        expect(rows, hasLength(2));
        expect(rows.first.asset, 'RELIANCE INDUSTRIES LTD');
        expect(rows.first.kind, 'stock');
        expect(rows.first.needsTicker, true);
        expect(rows[1].price, closeTo(90.91, 0.01));
      },
    );

    test('a fund house sheet: a mutual fund with no ISIN, NAV from its value', () {
      final h = _holdings([
        'Scheme Name,AMC,Folio No.,Units,Invested Value,Current Value,Returns',
        'Parag Parikh Flexi Cap Fund Direct Growth,PPFAS,123/45,152.345,8868,13010.26,4142.26',
      ]).single;
      expect(h.isFund, true);
      expect(h.qty, 152.345);
      expect(h.avg, closeTo(58.21, 0.001));
      expect(h.ltp, closeTo(85.4, 0.001));
    });

    test("FinRoot's example sheet: asset type, exchange and buy date", () {
      final hs = _holdings([
        'Name,Symbol,Exchange,ISIN,Asset Type,Quantity,Avg Buy Price,Current Price,Buy Date',
        'Reliance Industries,RELIANCE,NSE,INE002A01018,Stock,10,2450.50,2890.00,2024-03-15',
        'Nippon India ETF Gold BeES,GOLDBEES,NSE,,ETF,210,78.99,102.42,2023-01-10',
        'Parag Parikh Flexi Cap Fund - Direct Plan - Growth,,,,Mutual Fund,152.345,58.21,85.40,2023-04-05',
      ]);
      expect(
        [for (final h in hs) (h.isFund, h.ticker, h.since)],
        [
          (false, 'NSE:GOLDBEES', '2023-01-10'),
          (true, null, '2023-04-05'),
          (false, 'NSE:RELIANCE', '2024-03-15'),
        ],
      );
      expect(hs.last.name, 'Reliance Industries');
    });

    test('a tradebook: sells come off at the running average', () {
      final h = _holdings([
        'symbol,trade_date,trade_type,quantity,price,trade_id',
        'ITC,2024-01-02,buy,10,400,1',
        'ITC,2024-02-02,buy,10,420,2',
        'ITC,2024-03-02,sell,5,450,3',
      ]).single;
      expect(h.qty, 15);
      expect(h.avg, 410);
      expect(h.lots!.map((l) => (l.date, l.qty)), [
        ('2024-01-02', 5.0),
        ('2024-02-02', 10.0),
      ]);
    });

    test('a bank statement gives no holdings', () {
      expect(
        holdingRowsFromTable(
          _csv([
            'Date,Narration,Withdrawal Amt.,Deposit Amt.,Closing Balance',
            '01/11/26,UPI-SWIGGY,450,,10000',
          ]),
        ),
        isEmpty,
      );
    });
  });

  group('every buy and sale of the open position, for XIRR (R6)', () {
    HoldingImportRow trade(
      String date,
      double qty,
      double price, {
      bool sell = false,
    }) => HoldingImportRow(
      asset: 'ITC',
      quantity: qty,
      price: price,
      date: date,
      sell: sell,
      exchange: 'NSE',
    );
    // Each trade as (day, units, amount as saved).
    List<(String, double, String)>? trades(ImportedHolding h) => h.txns == null
        ? null
        : [for (final t in h.txns!) (t.date, t.units, '${t.amount}')];
    Map<String, dynamic> fieldsOf(ImportedHolding h) =>
        holdingToInvestmentRow(
              h,
              tenantId: 't1',
              now: '2026-11-04T00:00:00Z',
            )['fields']
            as Map<String, dynamic>;

    test('a sale is what it brought in, below zero; oldest first', () {
      final h = rowsToHoldings([
        trade('2024-05-02', 10, 420),
        trade('2024-04-15', 10, 400),
        trade('2024-06-01', 15, 450, sell: true),
      ]).single;
      expect(trades(h), [
        ('2024-04-15', 10.0, '4000'),
        ('2024-05-02', 10.0, '4200'),
        ('2024-06-01', -15.0, '-6750'),
      ]);
      // The web's JSON.stringify, character for character.
      expect(
        fieldsOf(h)['_txns'],
        '[["2024-04-15",10,4000],["2024-05-02",10,4200],["2024-06-01",-15,-6750]]',
      );
    });

    test('a position sold to nothing starts its history again', () {
      final h = rowsToHoldings([
        trade('2024-01-10', 2, 1500),
        trade('2024-02-10', 2, 1600, sell: true),
        trade('2024-03-10', 1, 1700),
      ]).single;
      expect(trades(h), [('2024-03-10', 1.0, '1700')]);
    });

    test('amounts to the paisa, rounded half up as the web rounds', () {
      final h = rowsToHoldings([
        trade('2024-01-02', 3, 10.111),
        trade('2024-02-02', 1, 10.125, sell: true),
      ]).single;
      expect(trades(h), [
        ('2024-01-02', 3.0, '30.33'),
        ('2024-02-02', -1.0, '-10.13'),
      ]);
      expect(
        fieldsOf(h)['_txns'],
        '[["2024-01-02",3,30.33],["2024-02-02",-1,-10.13]]',
      );
    });

    test(
      'a row that lists its own trades (a CAS) brings them, not one buy',
      () {
        final h = rowsToHoldings([
          HoldingImportRow(
            asset: 'Some Flexi Cap Fund',
            quantity: 3,
            price: 100,
            date: '2024-01-05',
            isin: 'INF000X01AB1',
            txns: [
              HoldingTxn(
                date: '2024-03-01',
                units: 1,
                amount: Decimal.parse('100.5'),
              ),
              HoldingTxn(
                date: '2024-01-05',
                units: 2,
                amount: Decimal.parse('199.5'),
              ),
            ],
          ),
        ]).single;
        expect(trades(h), [
          ('2024-01-05', 2.0, '199.5'),
          ('2024-03-01', 1.0, '100.5'),
        ]);
        expect(
          fieldsOf(h)['_txns'],
          '[["2024-01-05",2,199.5],["2024-03-01",1,100.5]]',
        );
      },
    );

    test('no history when a date is missing or not yyyy-mm-dd', () {
      final undated = rowsToHoldings([
        const HoldingImportRow(asset: 'ITC', quantity: 10, price: 400),
      ]).single;
      expect(undated.lots, isNull);
      expect(undated.txns, isNull);
      expect(fieldsOf(undated).containsKey('_lots'), isFalse);
      expect(fieldsOf(undated).containsKey('_txns'), isFalse);

      final mixed = rowsToHoldings([
        trade('2024-04-15', 10, 400),
        trade('02/05/2024', 5, 420),
      ]).single;
      expect(mixed.txns, isNull);
      expect(fieldsOf(mixed).containsKey('_txns'), isFalse);
    });
  });

  group('saved exactly as the web saves it', () {
    test('stableUuid matches the web byte for byte', () {
      expect(
        stableUuid('import|t-1|Zerodha|NSE:ITC'),
        'ec58f82d-abd5-5fff-8180-2311f49a8607',
      );
      expect(
        stableUuid('import|tenant-abc|Other / Direct Holding|INF879O01027'),
        'b4461dcc-e3ee-59a6-b4a6-dab07fbc6dde',
      );
      expect(stableUuid('héllo ₹'), '5b80a63c-61ee-538a-9c3d-d9108f01b3f2');
    });

    // The web's holdingToRecord for the same rows (src/lib/importHoldings.ts).
    test('a share, a fund and a traded share give the web records', () {
      final hs = rowsToHoldings([
        holdingRowFrom([
          ('Instrument', 'TATASTEEL'),
          ('Qty.', '110'),
          ('Avg. cost', '90.91'),
          ('LTP', '165.6'),
          ('Invested', '9999.95'),
        ])!,
        holdingRowFrom([
          ('Scheme Name', 'Parag Parikh Flexi Cap Fund Direct Growth'),
          ('Units', '152.345'),
          ('Invested Value', '8868'),
          ('Current Value', '13010.26'),
        ])!,
        holdingRowFrom([
          ('Symbol', 'ITC'),
          ('Trade Date', '2024-01-02'),
          ('Quantity', '10'),
          ('Price', '400.5'),
          ('Type', 'buy'),
        ])!,
      ]);
      final recs = [
        for (final h in hs)
          holdingToInvestmentRow(
            h,
            tenantId: 't-1',
            broker: 'zerodha',
            now: '2026-12-01T00:00:00.000Z',
          ),
      ];
      expect(recs[0]['id'], '4c5ad810-f75e-50e2-9e43-8b9cf1ee546a');
      expect(recs[0]['fields'], {
        'name': 'TATASTEEL',
        'ticker': 'NSE:TATASTEEL',
        'qty': '110',
        'buy': '90.9086',
        'current': '18216',
        '_import': '1',
      });
      expect(recs[0]['derived'], {'total': 9999.95, 'avg': 90.9086});
      expect(recs[0]['broker'], 'Zerodha');

      expect(recs[1]['id'], 'bc6bd496-c700-5558-9a32-c90a00704450');
      expect(recs[1]['asset'], 'mutual_funds');
      expect(recs[1]['fields'], {
        'name': 'Parag Parikh Flexi Cap Fund Direct Growth',
        'scheme': 'Parag Parikh Flexi Cap Fund Direct Growth',
        'units': '152.345',
        'invested': '8868',
        'nav': '85.39998030785388',
        '_import': '1',
      });
      expect(recs[1]['derived'], {'avgNav': 58.21, 'currentValue': 13010.26});

      expect(recs[2]['id'], 'ec58f82d-abd5-5fff-8180-2311f49a8607');
      expect(recs[2]['fields'], {
        'name': 'ITC',
        'ticker': 'NSE:ITC',
        'qty': '10',
        'buy': '400.5',
        'buy_date': '2024-01-02',
        '_lots': '[["2024-01-02",10,400.5]]',
        '_txns': '[["2024-01-02",10,4005]]',
        '_import': '1',
      });
      expect(recs[2]['tenant_id'], 't-1');
    });
  });

  test('the example sheet the app shares imports as five holdings', () {
    final sheets = xlsxSheets(
      File('assets/samples/finroot-holdings-example.xlsx').readAsBytesSync(),
    );
    expect(sheets, hasLength(2));
    // The notes sheet reads as nothing.
    expect(holdingRowsFromTable(sheets[1]), isEmpty);
    final hs = rowsToHoldings(holdingRowsFromTable(sheets[0]));
    expect(hs, hasLength(5));
    expect(hs.where((h) => h.isFund).map((h) => h.name), [
      'Parag Parikh Flexi Cap Fund - Direct Plan - Growth',
    ]);
    final reliance = hs.firstWhere((h) => h.ticker == 'NSE:RELIANCE');
    expect(reliance.qty, 10);
    expect(reliance.avg, 2450.5);
    expect(reliance.ltp, 2890);
    expect(reliance.since, '2024-03-15');
  });

  test(
    'a holdings table in a PDF, a long name wrapping onto a second line',
    () {
      PdfWord w(String t, double x, double y) =>
          PdfWord(t, left: x, right: x + t.length * 5, top: y, bottom: y + 10);
      final lines = pdfLines([
        w('Holdings statement', 20, 4),
        w('Instrument', 20, 20),
        w('Qty.', 200, 20),
        w('Avg.', 260, 20),
        w('cost', 284, 20),
        w('LTP', 340, 20),
        w('TATA', 20, 36),
        w('STEEL', 45, 36),
        w('110', 200, 36),
        w('90.91', 260, 36),
        w('165.60', 340, 36),
        w('LIMITED', 20, 48),
        w('ITC', 20, 64),
        w('40', 200, 64),
        w('410.20', 260, 64),
        w('452.10', 340, 64),
        w('Total', 20, 80),
        w('4,15,000', 260, 80),
      ]);
      final rows = holdingRowsFromTable(pdfHoldingsTable(lines));
      expect(
        [for (final r in rows) (r.asset, r.quantity, r.price, r.ltp)],
        [
          ('TATA STEEL LIMITED', 110.0, 90.91, 165.6),
          ('ITC', 40.0, 410.2, 452.1),
        ],
      );
    },
  );
}
