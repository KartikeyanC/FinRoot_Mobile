import 'package:finroot_mobile/design/design.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CapsuleLayout', () {
    test('spending fills its income capsule; the excess pokes out on top', () {
      final l = CapsuleLayout.of(
        const Size(300, 176),
        const [
          CapsuleColumn(label: 'Aug', value: 29800, track: 45500),
          CapsuleColumn(label: 'Sep', value: 47350, track: 42000),
        ],
        maxBarWidth: 24,
        fraction: 0.5,
      );
      expect(l.barWidth, 24);
      expect(l.overs[0], isNull);
      expect(l.fills[0]!.top, greaterThan(l.tracks[0]!.top));
      // September: the fill stops at income, the red cap reaches the spend.
      expect(l.fills[1]!.top, l.tracks[1]!.top);
      expect(l.overs[1]!.top, lessThan(l.tracks[1]!.top));
      expect(l.topOf(1), l.overs[1]!.top);
      expect(l.fills[1]!.bottom, l.zeroY);
    });

    test('below zero, columns hang from the ₹0 line', () {
      final l = CapsuleLayout.of(
        const Size(240, 188),
        const [
          CapsuleColumn(label: 'Oct', value: -27300),
          CapsuleColumn(label: 'Nov', value: -19265),
        ],
        maxBarWidth: 20,
        zeroLine: true,
      );
      expect(l.fills[0]!.top, l.zeroY);
      expect(l.fills[1]!.top, l.zeroY);
      expect(l.fills[0]!.height, greaterThan(l.fills[1]!.height));
      expect(l.indexAt(10), 0);
      expect(l.indexAt(239), 1);
      expect(l.indexAt(-5), 0);
    });

    test('a zero month draws nothing, a tiny one stays a round dot', () {
      final l = CapsuleLayout.of(const Size(200, 176), const [
        CapsuleColumn(label: 'A', value: 0),
        CapsuleColumn(label: 'B', value: 1),
        CapsuleColumn(label: 'C', value: 1000),
      ], maxBarWidth: 24);
      expect(l.fills[0], isNull);
      expect(l.fills[1]!.height, l.barWidth);
    });
  });

  group('CapsuleColumns', () {
    Widget host(ValueNotifier<int> sel) => MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            child: ValueListenableBuilder<int>(
              valueListenable: sel,
              builder: (context, i, _) => CapsuleColumns(
                key: const Key('chart'),
                columns: const [
                  CapsuleColumn(label: 'Jan', value: 10),
                  CapsuleColumn(label: 'Feb', value: 20),
                  CapsuleColumn(label: 'Mar', value: 30),
                ],
                selected: i,
                onSelect: (v) => sel.value = v,
                bubble: (i) => ('₹${(i + 1) * 10}', 'month ${i + 1}'),
                semanticsLabel: 'Test: Jan ₹10, Feb ₹20, Mar ₹30',
              ),
            ),
          ),
        ),
      ),
    );

    testWidgets('the selected column shows its bubble; a tap moves it', (
      tester,
    ) async {
      final sel = ValueNotifier(2);
      await tester.pumpWidget(host(sel));
      expect(find.text('₹30'), findsOneWidget);
      expect(find.text('month 3'), findsOneWidget);

      final box = tester.getRect(find.byKey(const Key('chart')));
      await tester.tapAt(Offset(box.left + 20, box.center.dy));
      await tester.pump();
      expect(sel.value, 0);
      expect(find.text('₹10'), findsOneWidget);
      expect(find.text('₹30'), findsNothing);
    });

    testWidgets('arrow keys move the selection', (tester) async {
      final sel = ValueNotifier(0);
      await tester.pumpWidget(host(sel));
      // The chart's own Focus is the nearest one above its gesture detector.
      Focus.of(
        tester.element(
          find
              .descendant(
                of: find.byKey(const Key('chart')),
                matching: find.byType(GestureDetector),
              )
              .first,
        ),
      ).requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump();
      expect(sel.value, 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump();
      expect(sel.value, 0, reason: 'stops at the first column');
    });

    testWidgets('screen readers hear every value and can step through', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final sel = ValueNotifier(1);
      await tester.pumpWidget(host(sel));
      final node = tester.getSemantics(
        find
            .descendant(
              of: find.byKey(const Key('chart')),
              matching: find.byType(Semantics),
            )
            .first,
      );
      expect(node.label, contains('Mar ₹30'));
      expect(node.value, 'Feb: ₹20, month 2');
      expect(node.increasedValue, 'Mar: ₹30, month 3');
      handle.dispose();
    });
  });

  testWidgets('RingGauge clamps an over-budget fraction', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: const Scaffold(
          body: RingGauge(
            fraction: 1.16,
            size: 64,
            stroke: 7,
            color: Colors.red,
            child: Center(child: Text('116%')),
          ),
        ),
      ),
    );
    expect(find.text('116%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
