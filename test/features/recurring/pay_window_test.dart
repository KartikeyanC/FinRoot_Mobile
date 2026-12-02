import 'package:finroot_mobile/features/recurring/domain/pay_window.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mirrors the web's src/lib/recurringPayWindow.test.ts — both apps read the
/// same `recurring_pay_window` workspace setting and must agree on it.
void main() {
  const w = RecurringPayWindow.defaults;

  test('defaults to opening 10 days before the due date', () {
    expect(w.enabled, isTrue);
    expect(w.daysBefore, 10);
    expect(w.label, '10 days before due date');
  });

  test("keeps next month's Mark paid shut until 10 days before it is due", () {
    final due = DateTime(2027, 1, 15);
    expect(w.canMark(due, now: DateTime(2026, 12, 16, 9)), isFalse);
    expect(w.canMark(due, now: DateTime(2027, 1, 4, 23, 59)), isFalse);
    expect(w.canMark(due, now: DateTime(2027, 1, 5)), isTrue);
    expect(w.canMark(due, now: DateTime(2027, 1, 15, 18)), isTrue);
    expect(w.opensOn(due), DateTime(2027, 1, 5));
  });

  test('always lets an overdue item be marked', () {
    expect(
      w.canMark(DateTime(2026, 11, 20), now: DateTime(2026, 12, 2)),
      isTrue,
    );
  });

  test("follows the workspace's own number of days", () {
    const three = RecurringPayWindow(daysBefore: 3);
    final due = DateTime(2027, 1, 15);
    expect(three.canMark(due, now: DateTime(2027, 1, 11)), isFalse);
    expect(three.canMark(due, now: DateTime(2027, 1, 12)), isTrue);
  });

  test("'Any time' never locks", () {
    const any = RecurringPayWindow(enabled: false);
    expect(any.canMark(DateTime(2027, 6, 2), now: DateTime(2026, 12, 2)), isTrue);
    expect(any.opensOn(DateTime(2027, 6, 2)), isNull);
    expect(any.label, 'Any time');
  });

  test('crosses a month end without drifting', () {
    expect(w.opensOn(DateTime(2027, 3, 3)), DateTime(2027, 2, 21));
  });

  test('reads the stored JSON, and anything malformed as the default', () {
    expect(
      RecurringPayWindow.fromJson({'enabled': false, 'days_before': 7}),
      const RecurringPayWindow(enabled: false, daysBefore: 7),
    );
    expect(RecurringPayWindow.fromJson(null), w);
    expect(RecurringPayWindow.fromJson('10'), w);
    expect(
      RecurringPayWindow.fromJson({'enabled': 'yes', 'days_before': -4}),
      w,
    );
    expect(
      const RecurringPayWindow(daysBefore: 5).toJson(),
      {'enabled': true, 'days_before': 5},
    );
  });
}
