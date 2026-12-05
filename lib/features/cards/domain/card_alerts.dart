/// R5 (0.1.48), Fold-parity #2, #3, #30: card alerts by e-mail, the app side.
///
/// The person forwards their card issuers' alert and statement mails (a Gmail
/// filter) to a private FinRoot address; email-ingest turns spends into
/// transactions waiting in "To review" and statements into `card_statements`.
/// Shipped switched off: the apps show "Connect card alerts" only when
/// email-ingest's `GET ?ping=1` reports an inbound domain.
///
/// Pure. The web's twin is `src/lib/cardAlerts.ts`; both run
/// `card_alert_vectors.json`, byte-identical in the two apps.
library;

class CardAlertIssuer {
  const CardAlertIssuer(this.name, this.domains);
  final String name;
  final List<String> domains;
}

/// The issuers whose alert and statement mails email-ingest reads.
const kCardAlertIssuers = <CardAlertIssuer>[
  CardAlertIssuer('HDFC Bank', ['hdfcbank.net', 'hdfcbank.com']),
  CardAlertIssuer('ICICI Bank', ['icicibank.com']),
  CardAlertIssuer('SBI Card', ['sbicard.com']),
  CardAlertIssuer('Axis Bank', ['axisbank.com']),
  CardAlertIssuer('Kotak', ['kotak.com', 'kotakbank.com']),
  CardAlertIssuer('American Express', [
    'americanexpress.co.in',
    'americanexpress.com',
    'aexp.com',
  ]),
  CardAlertIssuer('IDFC FIRST', ['idfcfirstbank.com']),
  CardAlertIssuer('IndusInd', ['indusind.com']),
  CardAlertIssuer('Yes Bank', ['yesbank.in']),
  CardAlertIssuer('AU Small Finance', ['aubank.in']),
];

final _domain = RegExp(
  r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+$',
);
final _routeKey = RegExp(r'^[a-z0-9][a-z0-9._-]{5,63}$');

/// email-ingest's ping answer → the inbound domain, or null (feature off).
String? inboundDomainFromPing(Object? data) {
  if (data is! Map) return null;
  final d = data['inbound_domain'];
  if (data['ok'] != true || d is! String) return null;
  final domain = d.trim().toLowerCase();
  return _domain.hasMatch(domain) ? domain : null;
}

/// "fr-3f9c…" + "in.example.app" → "fr-3f9c…@in.example.app"; null if
/// either is malformed.
String? forwardingAddress(String routeKey, String domain) {
  final k = routeKey.trim().toLowerCase();
  final d = domain.trim().toLowerCase();
  return _routeKey.hasMatch(k) && _domain.hasMatch(d) ? '$k@$d' : null;
}

/// The Gmail search for a filter that forwards the chosen issuers' mail:
/// `from:(hdfcbank.net OR hdfcbank.com)`. Issuers in table order, unknown
/// names ignored; none chosen = every issuer.
String gmailFilterQuery([Iterable<String> issuerNames = const []]) {
  final chosen = issuerNames.toSet();
  var list = [
    for (final i in kCardAlertIssuers)
      if (chosen.isEmpty || chosen.contains(i.name)) i,
  ];
  if (list.isEmpty) list = kCardAlertIssuers;
  final domains = <String>{for (final i in list) ...i.domains};
  return 'from:(${domains.join(' OR ')})';
}

/// What `email_route_status()` returns per route.
class EmailRouteStatus {
  const EmailRouteStatus({
    required this.routeId,
    required this.routeKey,
    required this.createdAt,
    this.forwardCode,
    this.forwardCodeAt,
    this.lastMailAt,
  });

  final String routeId;
  final String routeKey;

  /// ISO time as the server sends it (compared as text, like the web).
  final String createdAt;
  final String? forwardCode;
  final String? forwardCodeAt;
  final String? lastMailAt;

  factory EmailRouteStatus.fromRow(Map<String, dynamic> r) => EmailRouteStatus(
    routeId: r['route_id'] as String,
    routeKey: r['route_key'] as String,
    createdAt: (r['created_at'] as String?) ?? '',
    forwardCode: r['forward_code'] as String?,
    forwardCodeAt: r['forward_code_at'] as String?,
    lastMailAt: r['last_mail_at'] as String?,
  );
}

/// Where the person is in setting it up:
///   address  no address yet: make one
///   confirm  address made; add it in Gmail, which mails a code here
///   code     Gmail's code arrived: type it into Gmail, then add the filter
///   working  mail has arrived through the address
enum CardAlertStep { address, confirm, code, working }

CardAlertStep cardAlertStep({
  required bool hasRoute,
  String? forwardCode,
  String? lastMailAt,
}) {
  if (!hasRoute) return CardAlertStep.address;
  if (lastMailAt != null) return CardAlertStep.working;
  return forwardCode != null ? CardAlertStep.code : CardAlertStep.confirm;
}

/// The newest route; ties by id.
EmailRouteStatus? currentRoute(Iterable<EmailRouteStatus> routes) {
  EmailRouteStatus? best;
  for (final r in routes) {
    final b = best;
    if (b == null ||
        r.createdAt.compareTo(b.createdAt) > 0 ||
        (r.createdAt == b.createdAt && r.routeId.compareTo(b.routeId) < 0)) {
      best = r;
    }
  }
  return best;
}

/// A `card_statements` row.
class CardStatement {
  const CardStatement({
    required this.id,
    this.accountId,
    required this.issuer,
    this.cardLast4,
    this.statementDate,
    required this.dueDate,
    required this.totalDue,
    this.minimumDue,
    this.currency = 'INR',
    required this.receivedAt,
    this.seenAt,
  });

  final String id;
  final String? accountId;
  final String issuer;
  final String? cardLast4;

  /// `yyyy-mm-dd`.
  final String? statementDate;
  final String dueDate;
  final double totalDue;
  final double? minimumDue;
  final String currency;

  /// ISO time as the server sends it.
  final String receivedAt;
  final String? seenAt;

  factory CardStatement.fromRow(Map<String, dynamic> r) => CardStatement(
    id: r['id'] as String,
    accountId: r['account_id'] as String?,
    issuer: r['issuer'] as String,
    cardLast4: r['card_last4'] as String?,
    statementDate: r['statement_date'] as String?,
    dueDate: r['due_date'] as String,
    totalDue: _num(r['total_due']) ?? 0,
    minimumDue: _num(r['minimum_due']),
    currency: (r['currency'] as String?) ?? 'INR',
    receivedAt: (r['received_at'] as String?) ?? '',
    seenAt: r['seen_at'] as String?,
  );
}

double? _num(Object? v) => v is num
    ? v.toDouble()
    : v is String
    ? double.tryParse(v)
    : null;

String _cardOf(CardStatement s) =>
    s.accountId ?? (s.cardLast4 != null ? '${s.issuer}|${s.cardLast4}' : s.issuer);

/// The newest statement of each card (by account, else issuer + last four),
/// soonest due first; ties by issuer, then id. Unseen ones are counted.
({List<CardStatement> latest, int unseen}) latestStatements(
  Iterable<CardStatement> rows,
) {
  final byCard = <String, CardStatement>{};
  var unseen = 0;
  for (final s in rows) {
    if (s.seenAt == null) unseen++;
    final k = _cardOf(s);
    final cur = byCard[k];
    if (cur == null ||
        s.receivedAt.compareTo(cur.receivedAt) > 0 ||
        (s.receivedAt == cur.receivedAt && s.id.compareTo(cur.id) > 0)) {
      byCard[k] = s;
    }
  }
  final latest = byCard.values.toList()
    ..sort((a, b) {
      final byDue = a.dueDate.compareTo(b.dueDate);
      if (byDue != 0) return byDue;
      final byIssuer = a.issuer.compareTo(b.issuer);
      return byIssuer != 0 ? byIssuer : a.id.compareTo(b.id);
    });
  return (latest: latest, unseen: unseen);
}

/// "HDFC Bank ••1234" or "HDFC Bank".
String statementCardLabel(String issuer, String? cardLast4) =>
    cardLast4 != null ? '$issuer ••$cardLast4' : issuer;

/// `card_statements` / `email_route_status` aren't in the database yet.
bool isCardMailMissing({String? code, String? message}) {
  if (const {'42P01', 'PGRST205', 'PGRST202', '42883'}.contains(code)) {
    return true;
  }
  final msg = message ?? '';
  return RegExp(
        'card_statements|email_route_status',
        caseSensitive: false,
      ).hasMatch(msg) &&
      RegExp(
        'does not exist|schema cache|could not find',
        caseSensitive: false,
      ).hasMatch(msg);
}
