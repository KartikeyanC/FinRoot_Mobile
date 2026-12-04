import 'dart:math';

import 'package:finroot_mobile/core/device/device_prefs.dart';
import 'package:finroot_mobile/core/money/money_format.dart';
import 'package:finroot_mobile/features/privacy/demo_numbers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  tearDown(() => MoneyFormat.demoFactor = null);

  test('the factor is in [0.35, 2.85], 2 dp', () {
    final random = Random(7);
    for (var i = 0; i < 2000; i++) {
      final f = newDemoFactor(random);
      expect(f, inInclusiveRange(kDemoFactorMin, kDemoFactorMax));
      expect((f * 100).roundToDouble(), closeTo(f * 100, 1e-9));
    }
  });

  test('a stored factor outside the range is not trusted', () {
    expect(validDemoFactor(1.5), 1.5);
    expect(validDemoFactor(null), isNull);
    expect(validDemoFactor(0.2), isNull);
    expect(validDemoFactor(3), isNull);
    expect(validDemoFactor(double.nan), isNull);
  });

  test('the formatters multiply only while a factor is set', () {
    expect(MoneyFormat.money(1000), '₹1,000');
    MoneyFormat.demoFactor = 1.5;
    expect(MoneyFormat.money(1000), '₹1,500');
    expect(MoneyFormat.compact(-200), '-₹300');
    expect(MoneyFormat.short(100000), '₹1.50L');
    MoneyFormat.demoFactor = null;
    expect(MoneyFormat.money(1000), '₹1,000');
  });

  test('off and on again keeps the same factor; stored per device', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(container.dispose);
    final c = container.read(demoNumbersProvider.notifier);

    expect(container.read(demoNumbersProvider).on, isFalse);
    expect(MoneyFormat.demoFactor, isNull);

    await c.setOn(true);
    final first = container.read(demoNumbersProvider).factor!;
    expect(MoneyFormat.demoFactor, first);

    await c.setOn(false);
    expect(MoneyFormat.demoFactor, isNull);
    await c.setOn(true);
    expect(container.read(demoNumbersProvider).factor, first);

    // A fresh start on this device reads the same switch and factor.
    final again = ProviderContainer(
      overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
    );
    addTearDown(again.dispose);
    expect(again.read(demoNumbersProvider).on, isTrue);
    expect(again.read(demoNumbersProvider).factor, first);
  });
}
