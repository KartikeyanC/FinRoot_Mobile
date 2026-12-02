import 'investment.dart';

/// Which demat account a holding sits in. The web files every holding under a
/// broker (`investments.broker`, web `BROKERS`); that name is the account.
/// Two accounts with the same broker therefore read as one.
const kOtherAccount = 'Other / Direct Holding';

String accountOf(InvestmentRecord r) {
  final b = r.broker?.trim() ?? '';
  return b.isEmpty ? kOtherAccount : b;
}

/// "Other" for holdings with no broker, so it fits a legend.
String accountLabel(String account) =>
    account == kOtherAccount ? 'Other' : account;

/// The accounts in [records], by name, with Other last. The order never
/// depends on the amounts, so an account keeps its colour.
List<String> accountsIn(Iterable<InvestmentRecord> records) {
  final out = {for (final r in records) accountOf(r)}.toList();
  return out..sort((a, b) {
    if (a == b) return 0;
    if (a == kOtherAccount) return 1;
    if (b == kOtherAccount) return -1;
    return a.toLowerCase().compareTo(b.toLowerCase());
  });
}

/// [values] as whole percentages that always add up to 100 (the largest
/// remainders round up), or all zero when there is nothing to share.
List<int> wholeShares(List<double> values) {
  final v = [for (final x in values) x > 0 ? x : 0.0];
  final total = v.fold<double>(0, (a, b) => a + b);
  if (total <= 0) return List.filled(v.length, 0);
  final raw = [for (final x in v) x / total * 100];
  final out = [for (final x in raw) x.floor()];
  final order = List.generate(v.length, (i) => i)
    ..sort((a, b) => (raw[b] - out[b]).compareTo(raw[a] - out[a]));
  var left = 100 - out.fold<int>(0, (a, b) => a + b);
  for (final i in order) {
    if (left-- <= 0) break;
    out[i]++;
  }
  return out;
}
