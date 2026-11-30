/// Dividend credits in bank alerts.
///
/// Companies pay dividends through NACH (the ACH credit system), so the alert
/// names the payer after the NACH / ACH marker:
///
///   "Your A/c No: XXXXXXXXX316789 has been Credited with Rs.73.80 on
///    30/11/2026 under NACH-ECS-POWER FINANCE CORPO - TMB"
///
/// is a dividend from Power Finance Corporation into a Tamilnad Mercantile
/// Bank account ending 6789. Pure functions over the alert text.
library;

RegExp _re(String p) => RegExp(p, caseSensitive: false);

final _achMarker = _re(r'\b(?:N?ACH|ECS)\b');
// What sits between the marker and the payer: "-ECS-", " CR-", " C- ", "-DIV-".
final _achLead = _re(r'^[\s:/-]*(?:N?ACH|ECS|CR|C|CREDIT|DIV|DIVIDEND)\b');
// Where the payer's name stops: the bank's " - TMB" sign-off, punctuation, a
// number, the next part of the sentence, or a dividend label ("ITC LTD-INT DIV").
final _achNameEnd = _re(
  r'\s+-|-\s|[;,()]|\.(?:\s|$)|\s+\d|'
  r'\s+(?:on|ref|refno|utr|for|towards|avl|bal|info|dated|dt|is|has|was|via|'
  r'by|in|to|a/c|ac)\b|'
  r'[\s-]+(?:div(?:idend)?|int(?:erim)?|final|fin|spl|special)\b',
);

final _dividendWord = _re(r'\bdiv(?:idend)?s?\b|\bdivd\b');
final _companyWord = _re(
  r'\b(?:ltd|limited|corp\w*|company|industries|inc|plc|bank|enterprises?)\b',
);

/// Who paid a NACH / ACH credit ("Power Finance Corporation"), or null when
/// the alert names no such payer.
String? achPayerIn(String text) {
  final m = _achMarker.firstMatch(text);
  if (m == null) return null;
  var rest = text.substring(m.end);
  for (
    var lead = _achLead.firstMatch(rest);
    lead != null;
    lead = _achLead.firstMatch(rest)
  ) {
    rest = rest.substring(lead.end);
  }
  // The leading space lets a stop word at the very start end the name there.
  rest = ' ${rest.replaceFirst(RegExp(r'^[\s:/-]+'), '')}';
  final end = _achNameEnd.firstMatch(rest)?.start ?? rest.length;
  var name = rest.substring(1, end < 1 ? 1 : end).trim();
  if (name.length > 40) name = name.substring(0, 40).trim();
  if (RegExp('[A-Za-z]').allMatches(name).length < 3) return null;
  return tidyCompany(name);
}

/// True when a credit alert is a dividend: it says so, or its NACH payer is a
/// company ("… LTD", "… CORPORATION").
bool looksLikeDividend(String text, {String? payer}) =>
    _dividendWord.hasMatch(text) ||
    (payer != null && _companyWord.hasMatch(payer));

const _smallWords = {'of', 'and', 'the', 'for'};
// Four-letter words that are words, not initials ("HDFC BANK" → "HDFC Bank").
const _shortWords = {
  'BANK', 'FUND', 'GOLD', 'TECH', 'CHEM', 'ZINC', 'MILL', 'STAR', //
};

/// "POWER FINANCE CORPO" → "Power Finance Corporation"; keeps initials as
/// they are ("ITC LIMITED" → "ITC Limited", "NHPC LTD" → "NHPC Ltd").
String tidyCompany(String raw) {
  final words = raw.trim().split(RegExp(r'\s+'));
  final out = <String>[];
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final bare = w.toLowerCase().replaceAll('.', '');
    if (RegExp(r'^corp(?:o|n|oration)?$').hasMatch(bare)) {
      out.add('Corporation');
    } else if (bare == 'ltd' || bare == 'pvt' || bare == 'co') {
      out.add(bare[0].toUpperCase() + bare.substring(1));
    } else if (!RegExp(r'^[A-Z]+$').hasMatch(w)) {
      out.add(w); // mixed case, "&", "L&T": as printed
    } else if (i > 0 && _smallWords.contains(bare)) {
      out.add(bare);
    } else {
      final vowels = RegExp('[AEIOU]').allMatches(w).length;
      final initials =
          w.length <= 3 ||
          vowels == 0 ||
          (w.length == 4 && vowels <= 1 && !_shortWords.contains(w));
      out.add(initials ? w : w[0] + w.substring(1).toLowerCase());
    }
  }
  return out.join(' ');
}

/// What a dividend is saved as: "Power Finance Corporation · Tamilnad
/// Mercantile Bank …6789". The web's `smsDescription` writes the same text.
String dividendNote({String? company, String? bank, String? accountLast4}) {
  final account = [?bank, if (accountLast4 != null) '…$accountLast4'].join(' ');
  return [?company, if (account.isNotEmpty) account].join(' · ');
}
