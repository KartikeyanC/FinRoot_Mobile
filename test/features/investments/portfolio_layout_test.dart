import 'dart:math' as math;

import 'package:finroot_mobile/features/investments/domain/portfolio_layout.dart';
import 'package:flutter_test/flutter_test.dart';

/// Same cases as the web's src/lib/allocationLayout.test.ts.
void main() {
  group('donutSlices', () {
    test('splits a full turn in proportion, with gaps between slices', () {
      final s = donutSlices([90, 10]);
      expect(s[0].a0, closeTo(0.02, 1e-9));
      expect(s[1].a1, closeTo(math.pi * 2 - 0.02, 1e-9));
      expect(s[0].a1 - s[0].a0 + 0.04, closeTo(math.pi * 2 * 0.9, 1e-9));
    });

    test('gives a lone value the whole ring and handles nothing at all', () {
      expect(donutSlices([5, 0]).first, (a0: 0.0, a1: math.pi * 2));
      expect(donutSlices([0, 0]), [(a0: 0.0, a1: 0.0), (a0: 0.0, a1: 0.0)]);
    });
  });
}
