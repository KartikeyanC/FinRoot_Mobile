// Pure pieces of statement sharing (R7): periods, link text, expiry. The web
// has the same code (src/lib/statements/shareLinks.ts).

import 'share_crypto.dart';

enum PeriodKey {
  thisMonth('this-month', 'This month'),
  lastMonth('last-month', 'Last month'),
  last3Months('last-3-months', 'Last 3 months'),
  thisFy('this-fy', 'This financial year'),
  lastFy('last-fy', 'Last financial year'),
  custom('custom', 'Pick dates');

  const PeriodKey(this.code, this.label);

  /// The web's key.
  final String code;
  final String label;
}

/// yyyy-mm-dd for a UTC day; month and day may overflow as in JS Date.UTC.
String _d(int y, int m0, int day) {
  final dt = DateTime.utc(y, m0 + 1, day);
  return '${'${dt.year}'.padLeft(4, '0')}-'
      '${'${dt.month}'.padLeft(2, '0')}-'
      '${'${dt.day}'.padLeft(2, '0')}';
}

/// [day] as yyyy-mm-dd (its calendar date, whatever its time zone).
String isoDay(DateTime day) =>
    '${'${day.year}'.padLeft(4, '0')}-'
    '${'${day.month}'.padLeft(2, '0')}-'
    '${'${day.day}'.padLeft(2, '0')}';

/// The from/to days for a preset, as of [today] (yyyy-mm-dd). Indian FY:
/// April to March. [PeriodKey.custom] has no range and throws.
({String from, String to}) periodRange(PeriodKey key, String today) {
  final parts = today.split('-').map(int.parse).toList();
  final y = parts[0];
  final mi = parts[1] - 1;
  switch (key) {
    case PeriodKey.thisMonth:
      return (from: _d(y, mi, 1), to: today);
    case PeriodKey.lastMonth:
      return (from: _d(y, mi - 1, 1), to: _d(y, mi, 0));
    case PeriodKey.last3Months:
      return (from: _d(y, mi - 2, 1), to: today);
    case PeriodKey.thisFy:
      final fy = mi >= 3 ? y : y - 1;
      return (from: _d(fy, 3, 1), to: today);
    case PeriodKey.lastFy:
      final fy = (mi >= 3 ? y : y - 1) - 1;
      return (from: _d(fy, 3, 1), to: _d(fy + 1, 2, 31));
    case PeriodKey.custom:
      throw ArgumentError.value(key, 'key', 'a custom period has no preset');
  }
}

const List<int> kExpiryDays = [1, 7, 30];

final _trailingSlashes = RegExp(r'/+$');

/// The site that opens shared links. On the phone it is always the
/// configured web app (the app's own "origin" isn't a public site), like the
/// web's Windows app.
String publicSiteOrigin(bool isDesktop, String origin, [String? configured]) {
  final c = configured?.trim().replaceAll(_trailingSlashes, '');
  if (c != null && c.isNotEmpty) return c;
  return isDesktop || !origin.startsWith('https://')
      ? 'https://finroot.app'
      : origin;
}

/// The link someone opens: the signed URL rides in the #fragment, which
/// browsers never send to a server.
String shareLink(String site, String signedUrl) =>
    '$site/shared-statement#${toBase64Url(signedUrl)}';

/// The signed URL back out of a link's fragment, or null if it isn't one of
/// this app's own: same origin as [supabaseUrl], in the statement-shares
/// bucket. Kept in step with the web's shareLinks.ts.
String? signedUrlFromFragment(String hash, String supabaseUrl) {
  final frag = hash.replaceFirst(RegExp(r'^#'), '').trim();
  if (frag.isEmpty || supabaseUrl.isEmpty) return null;
  try {
    final url = fromBase64Url(frag);
    final base = Uri.parse(supabaseUrl);
    final u = Uri.parse(url);
    if (!u.hasScheme || u.scheme != base.scheme) return null;
    if (u.host != base.host || u.port != base.port) return null;
    return u.path.startsWith('/storage/v1/object/sign/statement-shares/')
        ? url
        : null;
  } on FormatException {
    return null;
  }
}

/// File name for a downloaded statement.
String statementFileName(String accountName, String from, String to) {
  var safe = accountName
      .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
  if (safe.isEmpty) safe = 'Account';
  return 'Statement-$safe-$from-to-$to.pdf';
}
