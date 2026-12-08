import 'package:finroot_mobile/features/bank_sync/domain/bank_sync.dart';
import 'package:flutter_test/flutter_test.dart';

AaConnection _conn({
  String status = 'active',
  String? lastSynced,
  String created = '2026-12-01T00:00:00Z',
}) => AaConnection.fromJson({
  'id': 'c1',
  'tenant_id': 't1',
  'user_id': 'u1',
  'mobile_last4': '1234',
  'label': 'HDFC',
  'status': status,
  'track_from': '2026-09-08',
  'refresh': 'daily',
  'refresh_hour': 8,
  'created_at': created,
  'last_synced_at': lastSynced,
});

void main() {
  group('status', () {
    test('wire names and what each allows', () {
      expect(AaStatus.fromWire('active'), AaStatus.active);
      expect(AaStatus.fromWire('nonsense'), AaStatus.failed);
      expect(AaStatus.active.canSync, isTrue);
      expect(AaStatus.failed.canSync, isTrue);
      expect(AaStatus.pending.canSync, isFalse);
      expect(AaStatus.paused.canReconnect, isTrue);
      expect(AaStatus.expired.canReconnect, isTrue);
      expect(AaStatus.revoked.canReconnect, isTrue);
      expect(AaStatus.rejected.canReconnect, isTrue);
      expect(AaStatus.active.canReconnect, isFalse);
      expect(AaStatus.pending.canReconnect, isFalse);
    });
  });

  group('parsing', () {
    test('a connection row', () {
      final c = AaConnection.fromJson({
        'id': 'c1',
        'tenant_id': 't1',
        'user_id': 'u1',
        'mobile_last4': '9876',
        'label': 'SBI',
        'status': 'pending',
        'track_from': '2026-10-01',
        'refresh': 'manual',
        'refresh_hour': '21',
        'created_at': '2026-12-07T10:00:00Z',
        'last_error': '',
        'last_counts': {'inserted': 4, 'skipped_before_track_from': 2},
      });
      expect(c.status, AaStatus.pending);
      expect(c.daily, isFalse);
      expect(c.refreshHour, 21);
      expect(c.lastError, isNull);
      expect(c.lastCounts!.inserted, 4);
      expect(c.lastCounts!.skippedBeforeTrackFrom, 2);
    });

    test('camelCase counts from the webhook', () {
      final n = AaCounts.fromJson({
        'inserted': 1,
        'duplicate': 2,
        'skippedBeforeTrackFrom': 3,
        'rejected': 0,
      });
      expect(
        countsText(n),
        'Last sync: 1 new, 2 already here, '
        '3 before your start date.',
      );
      expect(countsText(null), isNull);
    });

    test('ping, start, check and quota replies', () {
      expect(isBankSyncLive({'ok': true, 'ready': true}), isTrue);
      expect(isBankSyncLive({'ok': true, 'ready': false}), isFalse);
      expect(isBankSyncLive({'ok': false, 'ready': true}), isFalse);
      expect(isBankSyncLive(null), isFalse);
      expect(
        parseStart({'connection_id': 'c9', 'url': 'https://aa.example/x'}),
        (id: 'c9', url: 'https://aa.example/x'),
      );
      expect(parseStart({'connection_id': 'c9', 'url': 'http://x'}), isNull);
      expect(parseStart('nope'), isNull);
      expect(parseStatus({'status': 'active'}), AaStatus.active);
      expect(parseStatus({}), isNull);
      final q = AaQuota.fromJson([
        {'used': 2, 'cap': 5},
      ])!;
      expect(q.text, '2 of 5 syncs today');
      expect(q.left, isTrue);
      expect(AaQuota.fromJson({'used': 5, 'cap': 5})!.left, isFalse);
      expect(const AaQuota(9, -1).left, isTrue);
      expect(const AaQuota(0, 0).left, isFalse);
      expect(AaQuota.fromJson({'error': 'x'}), isNull);
    });

    test('holding kinds', () {
      expect(holdingKindLabel('mutual_fund'), 'Mutual fund');
      expect(holdingKindLabel('equity'), 'Shares');
      expect(holdingKindLabel('zzz'), 'Other');
    });
  });

  group('choices', () {
    test('mobile numbers follow the server rule', () {
      expect(cleanMobile('98765 43210'), '9876543210');
      expect(cleanMobile('+91 98765 43210'), '9876543210');
      expect(cleanMobile('919876543210'), '9876543210');
      expect(cleanMobile('5876543210'), isNull);
      expect(cleanMobile('98765'), isNull);
      expect(mobileError(''), isNotNull);
      expect(mobileError('12345'), isNotNull);
      expect(mobileError('9876543210'), isNull);
    });

    test('track-from: within two years, not in the future (IST days)', () {
      // 7 Dec 2026, 20:00 UTC is already 8 Dec in India.
      final now = DateTime.utc(2026, 12, 7, 20);
      expect(istToday(now), DateTime(2026, 12, 8));
      expect(trackFromOk(DateTime(2026, 12, 8), now), isTrue);
      expect(trackFromOk(DateTime(2026, 12, 9), now), isFalse);
      expect(earliestTrackFrom(now), DateTime(2024, 12, 8));
      expect(trackFromOk(earliestTrackFrom(now), now), isTrue);
      expect(trackFromOk(DateTime(2024, 12, 7), now), isFalse);
      expect(dateWire(defaultTrackFrom(now)), '2026-09-09');
    });

    test('hours and refresh text', () {
      expect(hourText(0), '12 midnight');
      expect(hourText(7), '7 am');
      expect(hourText(12), '12 noon');
      expect(hourText(18), '6 pm');
      expect(refreshText('daily', 8), 'Every day at 8 am');
      expect(refreshText('manual', 8), 'Only when you tap Sync now');
    });
  });

  group('lateness (SQL aa_days_late)', () {
    final now = DateTime.utc(2026, 12, 7, 12);

    test('fine within 36 hours, then whole days, at least 1', () {
      expect(daysLate(_conn(lastSynced: '2026-12-06T01:00:00Z'), now), 0);
      expect(daysLate(_conn(lastSynced: '2026-12-05T23:00:00Z'), now), 1);
      expect(daysLate(_conn(lastSynced: '2026-12-02T12:00:00Z'), now), 5);
    });

    test('never synced counts from when it was made', () {
      expect(daysLate(_conn(created: '2026-12-04T12:00:00Z'), now), 3);
    });

    test('only active or failed connections are late', () {
      expect(daysLate(_conn(status: 'failed'), now), 6);
      for (final s in ['pending', 'paused', 'revoked', 'expired', 'rejected']) {
        expect(daysLate(_conn(status: s), now), 0, reason: s);
      }
    });

    test('refund promise only when the plan gives one', () {
      expect(refundDue(10, 0), isFalse);
      expect(refundDue(2, 3), isFalse);
      expect(refundDue(3, 3), isTrue);
      expect(
        refundPromptText(4),
        'Bank sync has been down 4 days — ask for this month back.',
      );
    });

    test('synced-ago text', () {
      expect(syncedAgo(null, now), 'Never');
      expect(
        syncedAgo(now.subtract(const Duration(seconds: 20)), now),
        'just now',
      );
      expect(
        syncedAgo(now.subtract(const Duration(minutes: 5)), now),
        '5 min ago',
      );
      expect(syncedAgo(now.subtract(const Duration(hours: 2)), now), '2 h ago');
      expect(
        syncedAgo(now.subtract(const Duration(days: 3)), now),
        '3 days ago',
      );
    });
  });

  test('refund and settings errors in plain words', () {
    expect(refundErrorText('REFUND_NOT_DUE'), contains("hasn't been down"));
    expect(refundErrorText('REFUND_ALREADY_ASKED'), contains('already asked'));
    expect(
      settingsErrorText('track-from must be within'),
      contains('two years'),
    );
  });

  test('the AA return deep link', () {
    expect(isBankSyncReturn(Uri.parse('finroot://bank-sync')), isTrue);
    expect(isBankSyncReturn(Uri.parse('finroot://bank-sync?x=1')), isTrue);
    expect(isBankSyncReturn(Uri.parse('finroot://auth-callback')), isFalse);
    expect(isBankSyncReturn(Uri.parse('/bank-sync')), isFalse);
  });
}
