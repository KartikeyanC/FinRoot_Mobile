import 'dart:io';
import 'dart:ui' as ui;

import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/investments/application/investments_providers.dart';
import 'package:finroot_mobile/features/investments/domain/investment.dart';
import 'package:finroot_mobile/features/investments/presentation/portfolio_allocation_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// R11: Portfolio Allocation on the phone. Set SNAPSHOT_DIR to also save the
/// screen as PNGs, light and dark.

InvestmentRecord _rec(
  String name,
  double invested,
  double current, {
  String asset = 'stocks',
}) => InvestmentRecord(
  id: name,
  asset: asset,
  currency: 'INR',
  fields: {
    'name': name,
    'invested': '$invested',
    'current': '$current',
    '_mobile': '1',
  },
  derived: const {},
);

final _records = [
  _rec('TMB', 40000, 61000),
  _rec('ITC', 30000, 34500),
  _rec('SBIN', 25000, 23800),
  _rec('Tata Motors', 18000, 15200),
  _rec('Infosys', 15000, 16900),
  _rec('HDFC Bank', 12000, 13100),
  _rec('Karur Vysya', 8000, 9900),
  _rec('PFC', 6000, 8200),
  _rec('UTI Nifty 50 Index', 50000, 63400, asset: 'mutual_funds'),
  _rec('Parag Parikh Flexi Cap', 40000, 52100, asset: 'mutual_funds'),
  _rec('SBI Small Cap', 20000, 18700, asset: 'mutual_funds'),
  _rec('Sovereign Gold Bond', 30000, 38900, asset: 'gold'),
  _rec('SBI FD', 50000, 53600, asset: 'fd'),
];

Widget _host({bool dark = false, Key? boundary}) => RepaintBoundary(
  key: boundary,
  child: ProviderScope(
    overrides: [
      investmentsProvider.overrideWith((ref) async => _records),
      holdingPricesProvider.overrideWith((ref) async => const {}),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: dark ? AppTheme.dark : AppTheme.light,
      home: const PortfolioAllocationScreen(),
    ),
  ),
);

Widget debugHost() => _host();

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  testWidgets(
    'draws the donut and the flow and lists every holding with its share',
    (tester) async {
      final semantics = tester.ensureSemantics();
      tester.view.physicalSize = const Size(390, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(_host());
      await _settle(tester);

      expect(find.byKey(const Key('account-donut')), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^Worth today ')), findsOneWidget);
      // Each type's return, in rupees and percent.
      expect(
        find.textContaining(RegExp(r'^[+−]₹[\d,]+ · [+−][\d.]+%$')),
        findsWidgets,
      );
      expect(find.byKey(const Key('holdings-flow')), findsOneWidget);
      expect(find.text('Stocks'), findsWidgets);
      expect(find.textContaining('Total · 13 holdings ·'), findsOneWidget);
      // UTI is the biggest holding: rank 1 and the most of the portfolio.
      expect(
        find.bySemanticsLabel(
          RegExp(r'^UTI Nifty 50 Index, Mutual Funds: 15\.5% of the portfolio'),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      semantics.dispose();
    },
  );

  testWidgets('a type chip filters the list, and search finds by name', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_host());
    await _settle(tester);

    await tester.ensureVisible(find.byKey(const Key('allocation-type-gold')));
    await tester.tap(find.byKey(const Key('allocation-type-gold')));
    await _settle(tester);
    expect(find.textContaining('Total · 1 holding ·'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('allocation-type-all')));
    await tester.tap(find.byKey(const Key('allocation-type-all')));
    await tester.enterText(find.byKey(const Key('allocation-search')), 'sbi');
    await _settle(tester);
    expect(find.textContaining('Total · 3 holdings ·'), findsOneWidget);
  });

  testWidgets('tapping a type in the Account card narrows the list to it', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(390, 3200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(_host());
    await _settle(tester);

    await tester.tap(
      find.bySemanticsLabel(RegExp(r'^Fixed Deposit: .* today, ')),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Total · 1 holding ·'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(
      find.byKey(const Key('allocation-type-fd')),
    );
    expect(chip.selected, isTrue);
    semantics.dispose();
  });

  final dir = Platform.environment['SNAPSHOT_DIR'];
  for (final dark in [false, true]) {
    testWidgets('snapshot portfolio allocation ${dark ? 'dark' : 'light'}', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final inter = FontLoader('Inter');
        for (final w in [
          'Regular',
          'Medium',
          'SemiBold',
          'Bold',
          'ExtraBold',
        ]) {
          inter.addFont(rootBundle.load('assets/fonts/Inter-$w.ttf'));
        }
        await inter.load();
      });
      tester.view.physicalSize = const Size(390, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final key = GlobalKey();
      await tester.pumpWidget(_host(dark: dark, boundary: key));
      await _settle(tester);
      await tester.runAsync(() async {
        final b =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await b.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final out = File(
          '$dir/portfolio-allocation-${dark ? 'dark' : 'light'}.png',
        );
        await out.create(recursive: true);
        await out.writeAsBytes(bytes!.buffer.asUint8List());
      });
    }, skip: dir == null);
  }
}
