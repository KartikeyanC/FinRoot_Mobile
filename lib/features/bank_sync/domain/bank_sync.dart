/// R9 (0.1.52) — Bank sync through an Account Aggregator (Fold parity #1, #4,
/// #10, #11, #12, #66). The phone's side of the `aa-connect` edge function and
/// migration 20261207160000_aa_bank_sync. The server decides everything; the
/// rules here only shape what is shown and catch typos before a round trip.
library;

/// `aa_connections.status`.
enum AaStatus {
  pending('Waiting for approval'),
  active('Connected'),
  paused('Paused'),
  revoked('Disconnected'),
  expired('Expired'),
  rejected('Not approved'),
  failed('Sync failed');

  const AaStatus(this.label);
  final String label;

  static AaStatus fromWire(Object? v) => AaStatus.values.firstWhere(
    (s) => s.name == v,
    orElse: () => AaStatus.failed,
  );

  /// "Sync now" is allowed (SQL `SYNCABLE`: active or failed).
  bool get canSync => this == active || this == failed;

  /// Needs a new approval (#12): Reconnect replaces it.
  bool get canReconnect =>
      this == paused ||
      this == expired ||
      this == revoked ||
      this == rejected ||
      this == failed;

  /// Shown as a problem (red/amber chip).
  bool get isProblem => this != active && this != pending;
}

/// `aa_connections.last_counts` (the webhook writes camelCase; the migration
/// comment says snake_case, so both are read).
class AaCounts {
  const AaCounts({
    this.inserted = 0,
    this.duplicate = 0,
    this.rejected = 0,
    this.skippedBeforeTrackFrom = 0,
    this.holdings = 0,
  });

  final int inserted;
  final int duplicate;
  final int rejected;
  final int skippedBeforeTrackFrom;
  final int holdings;

  static AaCounts? fromJson(Object? j) {
    if (j is! Map) return null;
    int n(String a, [String? b]) => _int(j[a] ?? (b == null ? null : j[b]));
    return AaCounts(
      inserted: n('inserted'),
      duplicate: n('duplicate'),
      rejected: n('rejected'),
      skippedBeforeTrackFrom: n(
        'skippedBeforeTrackFrom',
        'skipped_before_track_from',
      ),
      holdings: n('holdings'),
    );
  }
}

int _int(Object? v) => switch (v) {
  final int i => i,
  final num n => n.floor(),
  final String s => int.tryParse(s) ?? 0,
  _ => 0,
};

double? _num(Object? v) => switch (v) {
  null => null,
  final num n => n.toDouble(),
  final String s when s.isNotEmpty => double.tryParse(s),
  _ => null,
};

DateTime? _time(Object? v) => v is String ? DateTime.tryParse(v) : null;

/// One `aa_connections` row.
class AaConnection {
  const AaConnection({
    required this.id,
    required this.tenantId,
    required this.userId,
    required this.mobileLast4,
    required this.label,
    required this.status,
    required this.trackFrom,
    required this.refresh,
    required this.refreshHour,
    required this.createdAt,
    this.lastSyncedAt,
    this.lastError,
    this.lastCounts,
  });

  final String id;
  final String tenantId;
  final String userId;
  final String mobileLast4;
  final String label;
  final AaStatus status;

  /// "YYYY-MM-DD".
  final String trackFrom;

  /// `daily` or `manual`.
  final String refresh;

  /// IST hour of the daily sync, 0–23.
  final int refreshHour;
  final DateTime createdAt;
  final DateTime? lastSyncedAt;
  final String? lastError;
  final AaCounts? lastCounts;

  bool get daily => refresh != 'manual';

  factory AaConnection.fromJson(Map<String, dynamic> j) => AaConnection(
    id: '${j['id']}',
    tenantId: '${j['tenant_id']}',
    userId: '${j['user_id']}',
    mobileLast4: '${j['mobile_last4'] ?? ''}',
    label: '${j['label'] ?? 'Bank'}',
    status: AaStatus.fromWire(j['status']),
    trackFrom: '${j['track_from'] ?? ''}',
    refresh: j['refresh'] == 'manual' ? 'manual' : 'daily',
    refreshHour: _int(j['refresh_hour'] ?? 7).clamp(0, 23),
    createdAt: _time(j['created_at']) ?? DateTime.now(),
    lastSyncedAt: _time(j['last_synced_at']),
    lastError:
        j['last_error'] is String && (j['last_error'] as String).isNotEmpty
        ? j['last_error'] as String
        : null,
    lastCounts: AaCounts.fromJson(j['last_counts']),
  );
}

/// One `aa_holdings` row.
class AaHolding {
  const AaHolding({
    required this.connectionId,
    required this.kind,
    required this.name,
    this.isin,
    this.units,
    this.value,
  });

  final String connectionId;
  final String kind;
  final String name;
  final String? isin;
  final double? units;
  final double? value;

  factory AaHolding.fromJson(Map<String, dynamic> j) => AaHolding(
    connectionId: '${j['connection_id']}',
    kind: '${j['kind'] ?? 'other'}',
    name: '${j['name'] ?? ''}',
    isin: j['isin'] is String ? j['isin'] as String : null,
    units: _num(j['units']),
    value: _num(j['value']),
  );
}

String holdingKindLabel(String kind) => switch (kind) {
  'mutual_fund' => 'Mutual fund',
  'equity' => 'Shares',
  'deposit' => 'Deposit',
  _ => 'Other',
};

/// `aa_refresh_quota()` or a `refresh` reply: manual syncs today.
class AaQuota {
  const AaQuota(this.used, this.cap);
  final int used;

  /// -1: no limit; 0: not on this plan.
  final int cap;

  bool get left => cap < 0 || used < cap;

  String get text => cap < 0
      ? 'Sync now as often as you like'
      : cap == 0
      ? "Sync now isn't on this plan. It still syncs once a day."
      : '$used of $cap syncs today';

  static AaQuota? fromJson(Object? data) {
    final r = data is List && data.isNotEmpty ? data.first : data;
    if (r is! Map || r['cap'] == null) return null;
    return AaQuota(_int(r['used']), _int(r['cap']));
  }
}

/// The ping answer: both vendor keys and the migration are in place.
bool isBankSyncLive(Object? data) =>
    data is Map && data['ok'] == true && data['ready'] == true;

/// A `start` reply.
({String id, String url})? parseStart(Object? data) {
  if (data is! Map) return null;
  final id = data['connection_id'];
  final url = data['url'];
  if (id is! String || url is! String || !url.startsWith('https://')) {
    return null;
  }
  return (id: id, url: url);
}

/// A `check` reply.
AaStatus? parseStatus(Object? data) => data is Map && data['status'] is String
    ? AaStatus.fromWire(data['status'])
    : null;

// ---- the person's choices ---------------------------------------------------

/// The server's rule (`cleanMobile`): 10 digits starting 6–9, an optional
/// +91 in front. Returns the 10 digits, or null.
String? cleanMobile(String raw) {
  final digits = raw.replaceAll(RegExp(r'\D'), '');
  final ten = digits.length == 12 && digits.startsWith('91')
      ? digits.substring(2)
      : digits;
  return RegExp(r'^[6-9][0-9]{9}$').hasMatch(ten) ? ten : null;
}

String? mobileError(String raw) => raw.trim().isEmpty
    ? 'Enter the mobile number this bank account uses.'
    : cleanMobile(raw) == null
    ? 'Enter a 10-digit Indian mobile number.'
    : null;

/// Today in India (the server counts dates in IST).
DateTime istToday(DateTime now) {
  final ist = now.toUtc().add(const Duration(minutes: 330));
  return DateTime(ist.year, ist.month, ist.day);
}

/// The earliest track-from date allowed: two years (730 days) back.
DateTime earliestTrackFrom(DateTime now) => _daysBefore(istToday(now), 730);

/// The default: 90 days back.
DateTime defaultTrackFrom(DateTime now) => _daysBefore(istToday(now), 90);

DateTime _daysBefore(DateTime d, int n) => DateTime(d.year, d.month, d.day - n);

String dateWire(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

bool trackFromOk(DateTime d, DateTime now) {
  final day = DateTime(d.year, d.month, d.day);
  return !day.isAfter(istToday(now)) && !day.isBefore(earliestTrackFrom(now));
}

/// "7 am", "12 noon", "12 midnight", "6 pm".
String hourText(int h) => h == 0
    ? '12 midnight'
    : h == 12
    ? '12 noon'
    : h < 12
    ? '$h am'
    : '${h - 12} pm';

String refreshText(String refresh, int hour) => refresh == 'manual'
    ? 'Only when you tap Sync now'
    : 'Every day at ${hourText(hour)}';

/// "Never", "just now", "5 min ago", "2 h ago", "3 days ago".
String syncedAgo(DateTime? at, DateTime now) {
  if (at == null) return 'Never';
  final d = now.difference(at);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} min ago';
  if (d.inHours < 24) return '${d.inHours} h ago';
  final days = d.inDays;
  return days == 1 ? '1 day ago' : '$days days ago';
}

/// Days a connection's sync is late: SQL `aa_days_late()`. Late = active or
/// failed with nothing synced for more than 36 hours (since it was made, if
/// it never synced); at least 1 once late.
int daysLate(AaConnection c, DateTime now) {
  if (c.status != AaStatus.active && c.status != AaStatus.failed) return 0;
  final since = now.difference(c.lastSyncedAt ?? c.createdAt);
  if (since <= const Duration(hours: 36)) return 0;
  final days = since.inSeconds ~/ 86400;
  return days < 1 ? 1 : days;
}

String lateText(int days) =>
    'Nothing has arrived for $days day${days == 1 ? '' : 's'}.';

/// #66: the plan promises a refund ([refundDays] > 0) and this connection has
/// been late at least that long.
bool refundDue(int late, int refundDays) =>
    refundDays > 0 && late >= refundDays;

String refundPromptText(int days) =>
    'Bank sync has been down $days day${days == 1 ? '' : 's'} — ask for this '
    'month back.';

/// What the last sync brought in, or null when there is nothing to say.
String? countsText(AaCounts? c) {
  if (c == null) return null;
  final parts = <String>[
    '${c.inserted} new',
    if (c.duplicate > 0) '${c.duplicate} already here',
    if (c.skippedBeforeTrackFrom > 0)
      '${c.skippedBeforeTrackFrom} before your start date',
    if (c.rejected > 0) "${c.rejected} couldn't be read",
  ];
  return 'Last sync: ${parts.join(', ')}.';
}

/// An `aa_request_sync_refund()` error in plain words.
String refundErrorText(String message) {
  if (message.contains('REFUND_NOT_DUE')) {
    return "Sync hasn't been down long enough to ask for a refund yet.";
  }
  if (message.contains('REFUND_ALREADY_ASKED')) {
    return 'You already asked this month. We will look into it.';
  }
  if (message.contains('only the workspace owner')) {
    return 'Only the workspace owner can ask for a refund.';
  }
  return "That didn't go through. Try again in a moment.";
}

/// An `aa_set_connection()` error in plain words.
String settingsErrorText(String message) {
  if (message.contains('track-from')) {
    return 'Choose a start date within the last two years.';
  }
  if (message.contains('not allowed')) {
    return 'Only the person who connected it or an admin can change it.';
  }
  return "That didn't save. Try again in a moment.";
}

/// `finroot://bank-sync` — where the AA sends the person back (aa-connect
/// `APP_RETURN_URL`), with or without a query.
bool isBankSyncReturn(Uri uri) =>
    uri.scheme == 'finroot' && uri.host == 'bank-sync';
