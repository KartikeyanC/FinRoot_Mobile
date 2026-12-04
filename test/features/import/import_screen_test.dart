import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/import/data/holdings_import_gateway.dart';
import 'package:finroot_mobile/features/import/data/import_gateway.dart';
import 'package:finroot_mobile/features/import/data/pdf_text_reader.dart';
import 'package:finroot_mobile/features/import/domain/holdings_import.dart';
import 'package:finroot_mobile/features/import/domain/import_rows.dart';
import 'package:finroot_mobile/features/import/domain/office_crypto.dart';
import 'package:finroot_mobile/features/import/domain/pdf_statement.dart';
import 'package:finroot_mobile/features/import/presentation/import_screen.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Gateway implements ImportGateway {
  List<ImportRow>? sent;
  @override
  Future<ImportOutcome> importRows({
    required String tenantId,
    required String userId,
    required List<ImportRow> rows,
  }) async {
    sent = rows;
    // Pretend one row was already stored.
    return ImportOutcome(inserted: rows.length - 1, attempted: rows.length);
  }
}

class _Holdings implements HoldingsImportGateway {
  List<Map<String, dynamic>>? saved;
  final searched = <String>[];
  @override
  Future<void> save(List<Map<String, dynamic>> rows) async => saved = rows;
  @override
  Future<List<ShareHit>> findShare(String query) async {
    searched.add(query);
    return query == 'INE002A01018'
        ? [(ticker: 'NSE:RELIANCE', name: 'Reliance Industries Limited')]
        : const [];
  }
}

Future<void> _pumpHoldings(
  WidgetTester tester,
  _Holdings holdings,
  ImportFile file, {
  String? broker,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentRoleProvider.overrideWithValue(WorkspaceRole.owner),
        currentTenantIdProvider.overrideWithValue('t1'),
        currentUserIdProvider.overrideWithValue('u1'),
        isOnlineProvider.overrideWithValue(true),
        effectiveMenusProvider.overrideWith(
          (ref) async => {for (final m in FeatureMenu.values) m.id},
        ),
        importGatewayProvider.overrideWithValue(_Gateway()),
        holdingsImportGatewayProvider.overrideWithValue(holdings),
        importFilePickerProvider.overrideWithValue(() async => file),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: ImportScreen(broker: broker),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('import-pick-file')));
  await tester.pumpAndSettle();
}

const _kite =
    '"Instrument","Qty.","Avg. cost","LTP","Invested","Cur. val","P&L","Net chg.","Day chg.",""\n'
    '"TATASTEEL",110,90.91,165.6,9999.95,18216,8216.05,82.16,0.91,""\n'
    '"ARE&M",12,478.55,725.8,5742.55,8709.6,2967.05,51.67,-0.43,""\n'
    '"YESBANK",22,18.89,17.91,415.49,394.02,-21.47,-5.17,0.62,""\n';

const _statement =
    'Date,Narration,Withdrawal Amt.,Deposit Amt.\n'
    '23/11/26,UPI-SWIGGY,450.00,\n'
    '22/11/26,NEFT SALARY,,85000.00\n'
    '21/11/26,UPI-UBER,220.00,\n';

/// A one-row PDF statement as PDFium would hand it over.
List<PdfWord> _pdfWords() {
  PdfWord w(String t, double x, double y) =>
      PdfWord(t, left: x, right: x + t.length * 5, top: y, bottom: y + 10);
  return [
    w('Date', 20, 20),
    w('Narration', 90, 20),
    w('Debit', 300, 20),
    w('23/11/2026', 20, 36),
    w('UPI-ZOMATO', 90, 36),
    w('640.00', 300, 36),
  ];
}

Future<void> _pumpPdf(
  WidgetTester tester,
  PdfWordReader reader, {
  ImportFile file = (name: 'sbi-nov.pdf', bytes: const [1, 2, 3]),
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentRoleProvider.overrideWithValue(WorkspaceRole.owner),
        currentTenantIdProvider.overrideWithValue('t1'),
        currentUserIdProvider.overrideWithValue('u1'),
        isOnlineProvider.overrideWithValue(true),
        effectiveMenusProvider.overrideWith(
          (ref) async => {for (final m in FeatureMenu.values) m.id},
        ),
        importGatewayProvider.overrideWithValue(_Gateway()),
        importFilePickerProvider.overrideWithValue(() async => file),
        importPdfReaderProvider.overrideWithValue(reader),
      ],
      child: MaterialApp(theme: AppTheme.light, home: const ImportScreen()),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('import-pick-file')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a protected PDF asks for its password, says when it is wrong', (
    tester,
  ) async {
    final tried = <String?>[];
    await _pumpPdf(tester, (bytes, {password}) async {
      tried.add(password);
      if (password == null) {
        throw const PdfReadException(PdfReadProblem.needsPassword);
      }
      if (password != 'ABCD0101') {
        throw const PdfReadException(PdfReadProblem.wrongPassword);
      }
      return _pdfWords();
    });
    expect(find.text('Password-protected PDF'), findsOneWidget);
    expect(find.textContaining('date of birth, PAN'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('import-pdf-password')),
      'nope',
    );
    await tester.tap(find.byKey(const ValueKey('import-pdf-password-open')));
    await tester.pumpAndSettle();
    expect(find.text('Wrong password'), findsOneWidget);
    expect(find.textContaining("didn't open sbi-nov.pdf"), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('import-pdf-password')),
      'ABCD0101',
    );
    await tester.tap(find.byKey(const ValueKey('import-pdf-password-open')));
    await tester.pumpAndSettle();
    expect(tried, [null, 'nope', 'ABCD0101']);
    expect(find.text('sbi-nov.pdf'), findsOneWidget);
    expect(find.text('UPI-ZOMATO'), findsOneWidget);
    expect(find.text('Import 1 transaction'), findsOneWidget);
  });

  testWidgets('a protected Excel file asks for its password, says when it is '
      'wrong, and is never read without it', (tester) async {
    final bytes = File('test/fixtures/import/statement_protected.xls')
        .readAsBytesSync();
    await _pumpPdf(
      tester,
      (bytes, {password}) async => throw StateError('not a PDF'),
      file: (name: 'hdfc-nov.xls', bytes: bytes),
    );
    expect(find.text('Password-protected Excel file'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('import-pdf-password')),
      'nope',
    );
    await tester.tap(find.byKey(const ValueKey('import-pdf-password-open')));
    await tester.pumpAndSettle();
    expect(find.text('Wrong password'), findsOneWidget);
    expect(find.textContaining("didn't open hdfc-nov.xls"), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('import-pdf-password')),
      'Fin@2026',
    );
    await tester.tap(find.byKey(const ValueKey('import-pdf-password-open')));
    await tester.pumpAndSettle();
    expect(find.text('hdfc-nov.xls'), findsOneWidget);
    expect(find.text('NEFT CR-ACME PAYROLL'), findsOneWidget);
    expect(find.text('Import 4 transactions'), findsOneWidget);
  });

  testWidgets('cancelling an Excel password explains how to try again', (
    tester,
  ) async {
    final bytes = File('test/fixtures/import/statement_protected.xls')
        .readAsBytesSync();
    await _pumpPdf(
      tester,
      (bytes, {password}) async => throw StateError('not a PDF'),
      file: (name: 'hdfc-nov.xls', bytes: bytes),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('is password-protected'), findsOneWidget);
  });

  testWidgets('an Excel file that is only protected (Excel\'s built-in '
      'password) imports with no password asked', (tester) async {
    final bytes = File('test/fixtures/import/statement_velvet.xls')
        .readAsBytesSync();
    await _pumpPdf(
      tester,
      (bytes, {password}) async => throw StateError('not a PDF'),
      file: (name: 'hdfc-nov.xls', bytes: bytes),
    );
    expect(find.text('Password-protected Excel file'), findsNothing);
    expect(find.text('hdfc-nov.xls'), findsOneWidget);
    expect(find.text('NEFT CR-ACME PAYROLL'), findsOneWidget);
    expect(find.text('Import 4 transactions'), findsOneWidget);
  });

  testWidgets('protection FinRoot can\'t open says what it is and the fix', (
    tester,
  ) async {
    await _pumpPdf(
      tester,
      (bytes, {password}) async => throw StateError('not a PDF'),
      file: (
        name: 'hdfc-nov.xls',
        bytes: compoundFileWith('\x09DRMContent', Uint8List(4096)),
      ),
    );
    expect(find.text('Password-protected Excel file'), findsNothing);
    expect(
      find.textContaining(
        'hdfc-nov.xls is protected with Information Rights Management',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('save a copy without the restriction or a password'),
      findsOneWidget,
    );
  });

  testWidgets('cancelling the password, and a scanned PDF, explain why', (
    tester,
  ) async {
    await _pumpPdf(
      tester,
      (bytes, {password}) async =>
          throw const PdfReadException(PdfReadProblem.needsPassword),
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.textContaining('is password-protected'), findsOneWidget);

    await _pumpPdf(
      tester,
      (bytes, {password}) async =>
          throw const PdfReadException(PdfReadProblem.noText),
    );
    expect(find.textContaining('scanned image'), findsOneWidget);
    expect(find.textContaining('as Excel or CSV'), findsOneWidget);
  });

  testWidgets('pick a statement, untick a row, import the rest', (
    tester,
  ) async {
    final gateway = _Gateway();
    var refreshed = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentRoleProvider.overrideWithValue(WorkspaceRole.owner),
          currentTenantIdProvider.overrideWithValue('t1'),
          currentUserIdProvider.overrideWithValue('u1'),
          isOnlineProvider.overrideWithValue(true),
          effectiveMenusProvider.overrideWith(
            (ref) async => {for (final m in FeatureMenu.values) m.id},
          ),
          importGatewayProvider.overrideWithValue(gateway),
          importRefreshProvider.overrideWithValue(() async => refreshed = true),
          importFilePickerProvider.overrideWithValue(
            () async => (name: 'hdfc-nov.csv', bytes: utf8.encode(_statement)),
          ),
        ],
        child: MaterialApp(theme: AppTheme.light, home: const ImportScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('import-pick-file')));
    await tester.pumpAndSettle();
    expect(find.text('hdfc-nov.csv'), findsOneWidget);
    expect(find.text('UPI-SWIGGY'), findsOneWidget);
    expect(find.text('NEFT SALARY'), findsOneWidget);
    expect(find.text('Import 3 transactions'), findsOneWidget);

    await tester.tap(find.text('UPI-UBER'));
    await tester.pump();
    expect(find.text('Import 2 transactions'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('import-save')));
    await tester.pumpAndSettle();
    expect(gateway.sent!.map((r) => r.description), [
      'UPI-SWIGGY',
      'NEFT SALARY',
    ]);
    expect(gateway.sent![1].type, 'income');
    expect(refreshed, isTrue);
    expect(
      find.textContaining('Added 1 transaction. 1 was already in FinRoot'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a Kite holdings download comes in as holdings, not transactions',
    (tester) async {
      final holdings = _Holdings();
      await _pumpHoldings(tester, holdings, (
        name: 'holdings.csv',
        bytes: utf8.encode(_kite),
      ));
      expect(find.text('holdings.csv'), findsOneWidget);
      expect(find.text('TATASTEEL'), findsOneWidget);
      expect(find.text('Broker: Zerodha'), findsOneWidget);
      expect(
        find.textContaining('Instrument → symbol · Qty. → quantity'),
        findsOneWidget,
      );
      expect(find.text('Add 3 holdings to Investments'), findsOneWidget);
      // A file that names its symbols needs no lookup.
      expect(holdings.searched, isEmpty);

      await tester.tap(find.text('YESBANK'));
      await tester.pump();
      expect(find.text('Add 2 holdings to Investments'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('import-save-holdings')));
      await tester.pumpAndSettle();
      final saved = holdings.saved!;
      expect(
        [for (final r in saved) (r['fields'] as Map)['ticker']],
        ['NSE:TATASTEEL', 'NSE:ARE&M'],
      );
      // The id the web gives the same holding, so either app updates it.
      expect(saved.first['id'], stableUuid('import|t1|Zerodha|NSE:TATASTEEL'));
      expect(saved.first['tenant_id'], 't1');
      expect(saved.first['derived'], {'total': 9999.95, 'avg': 90.9086});
      expect(
        find.textContaining('Added 2 holdings to Investments'),
        findsOneWidget,
      );
    },
  );

  testWidgets('a sheet that names shares gets their symbols looked up', (
    tester,
  ) async {
    final holdings = _Holdings();
    await _pumpHoldings(tester, holdings, (
      name: 'my-shares.csv',
      bytes: utf8.encode(
        'Stock Name,ISIN,Quantity,Average buy price,Closing price\n'
        'RELIANCE INDUSTRIES LTD,INE002A01018,10,2450.5,2890\n',
      ),
    ));
    expect(holdings.searched, ['INE002A01018']);
    expect(find.textContaining('NSE:RELIANCE'), findsOneWidget);
    expect(find.text('Broker: Other / Direct Holding'), findsOneWidget);
  });

  testWidgets('opened from a demat account, holdings go into that account', (
    tester,
  ) async {
    final holdings = _Holdings();
    // A Kite file would be guessed as Zerodha; the account it came from wins.
    await _pumpHoldings(tester, holdings, (
      name: 'holdings.csv',
      bytes: utf8.encode(_kite),
    ), broker: 'Groww');
    expect(find.text('Broker: Groww'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('import-save-holdings')));
    await tester.pumpAndSettle();
    expect(
      holdings.saved!.first['id'],
      stableUuid('import|t1|Groww|NSE:TATASTEEL'),
    );
  });
}
