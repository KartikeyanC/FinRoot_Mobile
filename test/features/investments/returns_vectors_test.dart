import 'dart:convert';
import 'dart:io';

import 'package:finroot_mobile/features/investments/domain/returns.dart';
import 'package:flutter_test/flutter_test.dart';

/// The shared returns vectors (R6). test/fixtures/returns_vectors.json is
/// byte-identical to the web's src/lib/returns/returnsVectors.json, and both
/// apps must agree with it to the paisa.
void main() {
  final v = jsonDecode(
    File('test/fixtures/returns_vectors.json').readAsStringSync(),
  ) as Map<String, dynamic>;
  final series = IndexSeries.fromJson(v['series'] as Map<String, dynamic>);

  List<Trade> trades(Object? rows) => [
    for (final r in (rows as List).cast<List<dynamic>>())
      Trade(r[0] as String, (r[1] as num).toDouble()),
  ];
  double? d(Object? x) => x == null ? null : (x as num).toDouble();

  void expectFigure(ReturnFigure? got, Object? want, String name) {
    if (want == null) return expect(got, isNull, reason: name);
    final w = want as Map<String, dynamic>;
    expect(got, isNotNull, reason: name);
    expect(got!.kind.name, w['kind'], reason: name);
    expect(
      (got.pct - (w['pct'] as num)).abs(),
      lessThanOrEqualTo(0.01),
      reason: name,
    );
  }

  test('the web and phone copies are the same file', () {
    final web = File('../_extracted/src/lib/returns/returnsVectors.json');
    if (!web.existsSync()) return; // a checkout without the web app beside it
    expect(
      File('test/fixtures/returns_vectors.json').readAsBytesSync(),
      web.readAsBytesSync(),
    );
  });

  group('xirr', () {
    for (final c in (v['xirr'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final got = xirr(trades(c['flows']));
        if (c['result'] == null) return expect(got, isNull);
        expect((got! - (c['result'] as num)).abs(), lessThanOrEqualTo(0.01));
      });
    }
  });

  group('trades', () {
    for (final c in (v['trades'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final got = tradesOf(
          (c['fields'] as Map).cast<String, dynamic>(),
          (c['invested'] as num).toDouble(),
          sipUntil: c['sipUntil'] as String?,
        );
        expect(
          [
            for (final t in got) [t.date, t.amount],
          ],
          [
            for (final r in (c['result'] as List).cast<List<dynamic>>())
              [r[0], (r[1] as num).toDouble()],
          ],
        );
      });
    }
  });

  group('return', () {
    for (final c in (v['returns'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        expectFigure(
          returnOf(
            trades(c['trades']),
            (c['current'] as num).toDouble(),
            c['asOf'] as String,
          ),
          c['result'],
          c['name'] as String,
        );
      });
    }
  });

  group('index on a date', () {
    for (final c in (v['indexOn'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final got = indexOn(
          series,
          c['date'] as String,
          asOf: c['asOf'] as String?,
          live: d(c['live']),
        );
        if (c['result'] == null) return expect(got, isNull);
        expect((got! - (c['result'] as num)).abs(), lessThan(0.001));
      });
    }
  });

  group('against the index', () {
    for (final c in (v['compare'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final got = compareWithIndex(
          trades(c['trades']),
          (c['current'] as num).toDouble(),
          series,
          c['asOf'] as String,
          live: d(c['live']),
        );
        final want = c['result'] as Map<String, dynamic>;
        expectFigure(got.yours, want['yours'], 'yours');
        expectFigure(got.index, want['index'], 'index');
        if (want['indexValue'] == null) {
          expect(got.indexValue, isNull);
        } else {
          expect(
            (got.indexValue! - (want['indexValue'] as num)).abs(),
            lessThanOrEqualTo(0.01),
          );
        }
      });
    }
  });

  group('monthly buys and sells', () {
    for (final c in (v['monthly'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final got = monthlyFlows(
          trades(c['trades']),
          c['asOf'] as String,
          months: c['months'] as int,
        );
        expect(
          [
            for (final f in got)
              {'month': f.month, 'bought': f.bought, 'sold': f.sold},
          ],
          [
            for (final r in (c['result'] as List).cast<Map<String, dynamic>>())
              {
                'month': r['month'],
                'bought': (r['bought'] as num).toDouble(),
                'sold': (r['sold'] as num).toDouble(),
              },
          ],
        );
      });
    }
  });

  group('best and worst', () {
    for (final c in (v['rank'] as List).cast<Map<String, dynamic>>()) {
      test(c['name'] as String, () {
        final items = [
          for (final r in (c['items'] as List).cast<List<dynamic>>())
            Ranked(
              r[0] as String,
              ReturnFigure(
                ReturnKind.values.byName(r[1] as String),
                (r[2] as num).toDouble(),
              ),
            ),
        ];
        final got = bestAndWorst(items, n: c['n'] as int);
        final want = c['result'] as Map<String, dynamic>;
        expect([for (final x in got.best) x.id], want['best']);
        expect([for (final x in got.worst) x.id], want['worst']);
      });
    }
  });

  group('the bundled Nifty 50 history', () {
    final raw = jsonDecode(
      File('assets/data/nifty50_closes.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final s = IndexSeries.fromJson(raw);

    test('has a close for every date, oldest first', () {
      expect(s.closes.length, s.gaps.length);
      expect(s.closes.length, greaterThan(4000));
      expect(s.gaps.first, 0);
      expect(s.gaps.skip(1).every((g) => g >= 1 && g <= 10), isTrue);
    });

    test('ends on the date it says it ends on', () {
      final last = epochDay(s.start) + s.gaps.fold<int>(0, (a, b) => a + b);
      expect(last, epochDay(raw['end'] as String));
      expect(indexOn(s, raw['end'] as String), s.closes.last);
    });

    test('knows the index on a well-known day', () {
      expect(indexOn(s, '2020-03-23')!, closeTo(7610.25, 0.5));
    });
  });

  test('a figure reads in plain words', () {
    expect(const ReturnFigure(ReturnKind.xirr, 12.4).text, '+12.40% a year');
    expect(const ReturnFigure(ReturnKind.absolute, -3).text, '-3.00%');
  });
}
