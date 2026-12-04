import 'package:finroot_mobile/features/accounts/domain/low_balance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses the stored map, dropping junk', () {
    expect(
      parseLowBalanceAlerts({
        'a': 5000,
        'b': '2500.5',
        'c': 0,
        'd': -1,
        'e': 'x',
        'f': null,
      }),
      {'a': 5000.0, 'b': 2500.5},
    );
    expect(parseLowBalanceAlerts(null), isEmpty);
    expect(parseLowBalanceAlerts([1, 2]), isEmpty);
  });

  test('empty or 0 removes the key', () {
    final m = {'a': 100.0};
    expect(withLowBalanceAlert(m, 'b', 50), {'a': 100.0, 'b': 50.0});
    expect(withLowBalanceAlert(m, 'a', null), isEmpty);
    expect(withLowBalanceAlert(m, 'a', 0), isEmpty);
    expect(m, {'a': 100.0}, reason: 'the input is not changed');
  });

  test('lowBalanceAccounts: balance strictly below the threshold', () {
    final low = lowBalanceAccounts(
      [
        (id: 'a', name: 'SBI', balance: 4999),
        (id: 'b', name: 'HDFC', balance: 5000),
        (id: 'c', name: 'Cash', balance: 10),
      ],
      {'a': 5000, 'b': 5000},
    );
    expect(low.map((l) => l.id), ['a']);
    expect(low.single.threshold, 5000);
    expect(low.single.name, 'SBI');
  });

  test('notifies once per crossing', () {
    const a = (id: 'a', name: 'SBI', balance: 10.0, threshold: 100.0);
    const b = (id: 'b', name: 'HDFC', balance: 10.0, threshold: 100.0);

    // First drop: notify.
    var r = lowBalanceCrossings([a], {});
    expect(r.notify, [a]);
    expect(r.remember, {'a'});

    // Still low: no repeat; b drops too.
    r = lowBalanceCrossings([a, b], r.remember);
    expect(r.notify, [b]);
    expect(r.remember, {'a', 'b'});

    // a is topped up: forgotten.
    r = lowBalanceCrossings([b], r.remember);
    expect(r.notify, isEmpty);
    expect(r.remember, {'b'});

    // a drops again: alerts again.
    r = lowBalanceCrossings([a, b], r.remember);
    expect(r.notify, [a]);
  });
}
