import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/device/device_prefs.dart';
import '../../core/money/money_format.dart';
import '../../design/design.dart';

/// "Demo numbers" (Settings → Privacy, R1 spec §6): every amount the central
/// money formatters print is multiplied by one random factor, so screenshots
/// don't show real money. Charts keep their shape; forms still show real
/// amounts; nothing stored changes.
///
/// Per device, not synced. The factor is made once per device and kept with
/// the switch, so turning it off and on again gives the same numbers.
const _kOn = 'finroot.demo_numbers.on';
const _kFactor = 'finroot.demo_numbers.factor';

const double kDemoFactorMin = 0.35;
const double kDemoFactorMax = 2.85;

/// A new factor: uniform in [kDemoFactorMin, kDemoFactorMax], 2 dp.
double newDemoFactor(Random random) {
  final raw =
      kDemoFactorMin + random.nextDouble() * (kDemoFactorMax - kDemoFactorMin);
  final rounded = (raw * 100).round() / 100;
  return rounded.clamp(kDemoFactorMin, kDemoFactorMax).toDouble();
}

/// A stored factor, or null when it is missing or outside the range.
double? validDemoFactor(double? stored) =>
    stored != null &&
        stored.isFinite &&
        stored >= kDemoFactorMin &&
        stored <= kDemoFactorMax
    ? stored
    : null;

class DemoNumbers {
  const DemoNumbers({this.on = false, this.factor});
  final bool on;
  final double? factor;

  /// What the formatters multiply by: the factor while on, else null.
  double? get active => on ? factor : null;
}

class DemoNumbersController extends Notifier<DemoNumbers> {
  DemoNumbersController([Random? random]) : _random = random ?? Random();
  final Random _random;

  @override
  DemoNumbers build() {
    final p = _prefs();
    final s = DemoNumbers(
      on: p?.getBool(_kOn) ?? false,
      factor: validDemoFactor(p?.getDouble(_kFactor)),
    );
    final value = s.on && s.factor == null
        ? DemoNumbers(on: true, factor: newDemoFactor(_random))
        : s;
    MoneyFormat.demoFactor = value.active;
    return value;
  }

  SharedPreferences? _prefs() {
    try {
      return ref.read(sharedPreferencesProvider);
    } on Object {
      return null;
    }
  }

  Future<void> setOn(bool on) async {
    final factor = state.factor ?? newDemoFactor(_random);
    state = DemoNumbers(on: on, factor: factor);
    MoneyFormat.demoFactor = state.active;
    final p = _prefs();
    await p?.setDouble(_kFactor, factor);
    await p?.setBool(_kOn, on);
  }
}

final demoNumbersProvider =
    NotifierProvider<DemoNumbersController, DemoNumbers>(
      DemoNumbersController.new,
      name: 'demoNumbers',
    );

/// At the app root (above the navigator): keeps [MoneyFormat.demoFactor] in
/// step with the switch, redraws every screen when it flips, and while it is
/// on shows a small "Demo numbers" pill at the top of the app so the numbers
/// are never mistaken for real ones.
class DemoNumbersScope extends ConsumerStatefulWidget {
  const DemoNumbersScope({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<DemoNumbersScope> createState() => _DemoNumbersScopeState();
}

class _DemoNumbersScopeState extends ConsumerState<DemoNumbersScope> {
  @override
  Widget build(BuildContext context) {
    ref.listen(demoNumbersProvider, (prev, next) {
      if (prev?.active == next.active) return;
      MoneyFormat.demoFactor = next.active;
      // Every amount on screen was formatted with the old factor: build all
      // of them again, kept-alive tabs and routes below included.
      void rebuild(Element e) {
        e.markNeedsBuild();
        e.visitChildren(rebuild);
      }

      (context as Element).visitChildren(rebuild);
    });
    final on = ref.watch(demoNumbersProvider.select((s) => s.on));

    // The same tree either way, so flipping the switch never rebuilds the
    // navigator below from scratch.
    return Column(
      children: [
        if (on)
          Material(
            color: context.palette.page,
            child: const SafeArea(
              bottom: false,
              child: Padding(
                padding: EdgeInsets.only(top: AppSpacing.xs),
                child: Center(child: DemoNumbersPill()),
              ),
            ),
          ),
        Expanded(
          key: const ValueKey('demo-numbers-body'),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: on,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

/// The "Demo numbers" pill.
class DemoNumbersPill extends StatelessWidget {
  const DemoNumbersPill({super.key});

  @override
  Widget build(BuildContext context) {
    final finance = context.finance;
    return Container(
      key: const ValueKey('demo-numbers-pill'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: 3,
      ),
      decoration: ShapeDecoration(
        color: finance.warningContainer,
        shape: const StadiumBorder(),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.theater_comedy_outlined, size: 14, color: finance.warning),
          const SizedBox(width: AppSpacing.xs),
          Text(
            'Demo numbers',
            style: AppTypography.label.copyWith(
              color: finance.warning,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
