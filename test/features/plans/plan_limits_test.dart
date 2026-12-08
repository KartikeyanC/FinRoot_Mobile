import 'package:finroot_mobile/features/plans/domain/plan_limits.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('limitFits: negative is unlimited, 0 allows nothing', () {
    expect(limitFits(-1, 99), isTrue);
    expect(limitFits(0, 1), isFalse);
    expect(limitFits(3, 3), isTrue);
    expect(limitFits(3, 4), isFalse);
  });

  test('limitText', () {
    expect(limitText(-1), 'Unlimited');
    expect(limitText(0), 'Not included');
    expect(limitText(5), '5');
  });

  test('limitFromWire reads ints, numbers and strings', () {
    expect(limitFromWire(4), 4);
    expect(limitFromWire(2.9), 2);
    expect(limitFromWire('7'), 7);
    expect(limitFromWire('x'), 0);
    expect(limitFromWire(null), 0);
  });

  test('wire names match the SQL keys', () {
    expect(PlanLimitKey.values.map((k) => k.wire), [
      'ai_chat_monthly',
      'spaces',
      'space_members',
      'aa_connections',
      'aa_refreshes_daily',
      'sync_refund_days',
      'credit_scores_monthly',
      'cibil_reports_monthly',
    ]);
  });
}
