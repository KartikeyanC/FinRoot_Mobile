import 'dart:math' as math;

/// Geometry for the Portfolio Allocation Account donut — the phone port of the
/// web's `src/lib/allocationLayout.ts`, same rules and same tests. Pure.

/// A slice of the donut: start and end angle in radians, 0 at the top,
/// clockwise.
typedef Slice = ({double a0, double a1});

/// Cuts a full turn into slices in proportion to [values], leaving [gap]
/// radians between neighbours. A lone value gets the whole ring, no gap.
List<Slice> donutSlices(List<double> values, {double gap = 0.04}) {
  final total = values.fold(0.0, (s, v) => s + math.max(v, 0));
  if (total <= 0) return [for (final _ in values) (a0: 0.0, a1: 0.0)];
  final shown = values.where((v) => v > 0).length;
  final g = shown > 1 ? gap : 0.0;
  var a = 0.0;
  return [
    for (final v in values)
      () {
        final span = math.max(v, 0) / total * math.pi * 2;
        final s = (a0: a + g / 2, a1: math.max(a + g / 2, a + span - g / 2));
        a += span;
        return s;
      }(),
  ];
}
