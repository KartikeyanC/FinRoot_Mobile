import 'package:finroot_mobile/features/spaces/domain/spaces.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('SpaceMemberTotals.fromJson reads space_totals rows', () {
    final m = SpaceMemberTotals.fromJson({
      'user_id': 'u1',
      'display_name': 'Ravi',
      'role': 'owner',
      'is_me': true,
      'net_worth': '200000.5',
      'net_worth_on': '2026-12-01',
      'spent': 1200,
      'income': null,
    });
    expect(m.name, 'Ravi');
    expect(m.isOwner, isTrue);
    expect(m.isMe, isTrue);
    expect(m.netWorth, 200000.5);
    expect(m.spent, 1200);
    expect(m.income, isNull);
  });

  test('sumOf adds only what is shared', () {
    const members = [
      SpaceMemberTotals(userId: 'a', name: 'A', isOwner: true, isMe: true, spent: 100.10),
      SpaceMemberTotals(userId: 'b', name: 'B', isOwner: false, isMe: false, spent: 50.20),
      SpaceMemberTotals(userId: 'c', name: 'C', isOwner: false, isMe: false),
    ];
    final s = sumOf(members, (m) => m.spent);
    expect(s.total, 150.3);
    expect(s.count, 2);
    expect(sumOf(members, (m) => m.income).total, isNull);
  });

  test('invite codes', () {
    expect(cleanCode('abcd-efgh '), 'ABCDEFGH');
    expect(isCodeShape('ABCDEFGH'), isTrue);
    expect(isCodeShape('ABCDEFG0'), isFalse); // no zero
    expect(isCodeShape('ABC'), isFalse);
    expect(showCode('ABCDEFGH'), 'ABCD-EFGH');
    expect(
      inviteLink('https://app.example.com/', 'ABCDEFGH'),
      'https://app.example.com/app/spaces?join=ABCDEFGH',
    );
  });

  test('server refusals in plain words', () {
    expect(spaceErrorText('PLAN_LIMIT: x'), contains('no room'));
    expect(spaceErrorText('SPACE_FULL: x'), contains('full'));
    expect(spaceErrorText('BAD_CODE: x'), contains('expired'));
    expect(spaceErrorText('boom'), "That didn't work. Try again.");
  });

  test('monthLabel and asOfText', () {
    expect(monthLabel('2026-11'), 'Nov 26');
    expect(monthLabel('bad'), 'bad');
    expect(asOfText('2026-12-03', '2026-12-07'), 'as of 3 Dec');
    expect(asOfText('2026-12-07', '2026-12-07'), isNull);
    expect(asOfText(null, '2026-12-07'), isNull);
  });

  test('isSpacesMissing spots the unapplied migration', () {
    expect(isSpacesMissing(code: '42P01'), isTrue);
    expect(
      isSpacesMissing(message: 'relation "public.spaces" does not exist'),
      isTrue,
    );
    expect(isSpacesMissing(message: 'permission denied'), isFalse);
  });

  test('SpaceShare equality drives the Save button', () {
    const a = SpaceShare(tenantId: 't', netWorth: true, spending: false, income: false);
    expect(a.copyWith(), a);
    expect(a.copyWith(spending: true) == a, isFalse);
  });
}
