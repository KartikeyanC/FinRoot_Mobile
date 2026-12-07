/// R8 (0.1.51) — Perks (Fold parity #62). The phone's twin of the web's
/// `src/lib/perks.ts`: what a paid plan unlocks, plus offers the Product
/// Owner adds in the console, kept in `site_settings.landing_perks`.
library;

const kPerksKey = 'landing_perks';

class PerkOffer {
  const PerkOffer({
    required this.title,
    this.body = '',
    this.code = '',
    this.url = '',
    this.until = '',
  });

  final String title;
  final String body;
  final String code;

  /// https only; empty otherwise.
  final String url;

  /// "yyyy-mm-dd" or empty.
  final String until;
}

const kPaidFeatures = <(String, String)>[
  ('Every page', 'Investments, net worth, insurance, trips, trackers, import and export.'),
  ('Ask FinRoot', 'Ask about your own money in plain words and get answers with charts.'),
  ('Spaces', 'Share totals with family: net worth, spending and income, never the details.'),
  ('Offers', 'Partner offers for paid members, when there are some.'),
];

String _str(Object? v, int max) {
  if (v is! String) return '';
  final t = v.trim();
  return t.length > max ? t.substring(0, max) : t;
}

List<PerkOffer> normalizePerks(Object? raw) {
  final list = raw is Map ? raw['offers'] : null;
  if (list is! List) return const [];
  final out = <PerkOffer>[];
  for (final o in list.take(20)) {
    if (o is! Map) continue;
    final title = _str(o['title'], 80);
    if (title.isEmpty) continue;
    final url = _str(o['url'], 300);
    final until = _str(o['until'], 10);
    out.add(
      PerkOffer(
        title: title,
        body: _str(o['body'], 400),
        code: _str(o['code'], 40),
        url: url.toLowerCase().startsWith('https://') ? url : '',
        until: RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(until) ? until : '',
      ),
    );
  }
  return out;
}

/// Offers still running on [today] ("yyyy-mm-dd").
List<PerkOffer> liveOffers(List<PerkOffer> offers, String today) => [
  for (final o in offers)
    if (o.until.isEmpty || o.until.compareTo(today) >= 0) o,
];
