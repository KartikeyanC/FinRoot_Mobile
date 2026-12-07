import 'package:finroot_mobile/features/statements/application/statements_controller.dart';
import 'package:finroot_mobile/features/statements/data/statements_gateway.dart';
import 'package:finroot_mobile/features/statements/domain/share_links.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('periods, Indian financial year', () {
    const today = '2025-02-15';
    expect(periodRange(PeriodKey.thisMonth, today), (
      from: '2025-02-01',
      to: today,
    ));
    expect(periodRange(PeriodKey.lastMonth, today), (
      from: '2025-01-01',
      to: '2025-01-31',
    ));
    expect(periodRange(PeriodKey.last3Months, today), (
      from: '2024-12-01',
      to: today,
    ));
    expect(periodRange(PeriodKey.thisFy, today), (
      from: '2024-04-01',
      to: today,
    ));
    expect(periodRange(PeriodKey.lastFy, today), (
      from: '2023-04-01',
      to: '2024-03-31',
    ));
    expect(periodRange(PeriodKey.lastMonth, '2025-01-10'), (
      from: '2024-12-01',
      to: '2024-12-31',
    ));
    expect(periodRange(PeriodKey.thisFy, '2025-04-01').from, '2025-04-01');
    expect(PeriodKey.values.map((p) => p.label), [
      'This month',
      'Last month',
      'Last 3 months',
      'This financial year',
      'Last financial year',
      'Pick dates',
    ]);
    expect(kExpiryDays, [1, 7, 30]);
  });

  test('links open on the public site and carry the signed URL', () {
    expect(
      publicSiteOrigin(true, '', 'https://finroot.app/'),
      'https://finroot.app',
    );
    expect(publicSiteOrigin(true, 'https://x.test'), 'https://finroot.app');
    expect(publicSiteOrigin(false, 'https://x.test'), 'https://x.test');
    const signed =
        'https://abc.supabase.co/storage/v1/object/sign/statement-shares/t/a.frs1?token=x.y_z';
    final link = shareLink('https://finroot.app', signed);
    expect(link, startsWith('https://finroot.app/shared-statement#'));
    const base = 'https://abc.supabase.co';
    final frag = '#${link.split('#').last}';
    expect(signedUrlFromFragment(frag, base), signed);
    expect(signedUrlFromFragment(frag, 'https://other.supabase.co'), isNull);
    final foreign = shareLink(
      'https://finroot.app',
      'https://evil.test/storage/v1/object/sign/statement-shares/t/a.frs1',
    );
    expect(signedUrlFromFragment('#${foreign.split('#').last}', base), isNull);
    expect(signedUrlFromFragment('#aGVsbG8', base), isNull);
    expect(signedUrlFromFragment('', base), isNull);
  });

  test('file names and header details', () {
    expect(
      statementFileName('HDFC Savings!', '2025-04-01', '2025-04-30'),
      'Statement-HDFC-Savings-2025-04-01-to-2025-04-30.pdf',
    );
    expect(statementFileName('₹₹', 'a', 'b'), 'Statement-Account-a-to-b.pdf');
    expect(
      statementDetail((
        holder: 'Ravi',
        bank: 'HDFC Bank',
        type: 'bank',
        last4: '4321',
      ), 'bank'),
      'HDFC Bank - Bank Account - **4321',
    );
    expect(
      statementDetail((holder: '', bank: '', type: '', last4: ''), 'cash'),
      'Cash',
    );
  });

  test('tells a missing shares table apart', () {
    expect(isSharesTableMissing(code: '42P01'), isTrue);
    expect(isSharesTableMissing(code: 'PGRST205'), isTrue);
    expect(
      isSharesTableMissing(
        message: 'relation "statement_shares" does not exist',
      ),
      isTrue,
    );
    expect(isSharesTableMissing(code: '42501', message: 'denied'), isFalse);
  });
}
