/// An account's bank details — account number, IFSC, SWIFT, UPI — kept for
/// the whole workspace in `tenant_settings` under [accountDetailsSettingKey]
/// as `{accountId: {accountNumber?, ifsc?, swift?, upi?}}` (R1 spec §4), the
/// same row the web reads and writes.
const accountDetailsSettingKey = 'account_details';

final _ifsc = RegExp(r'^[A-Z]{4}0[A-Z0-9]{6}$');
final _swift = RegExp(r'^[A-Z]{6}[A-Z0-9]{2}([A-Z0-9]{3})?$');

class BankDetails {
  const BankDetails({
    this.accountNumber = '',
    this.ifsc = '',
    this.swift = '',
    this.upi = '',
  });

  /// Trimmed; IFSC and SWIFT upper-cased.
  factory BankDetails.of({
    String accountNumber = '',
    String ifsc = '',
    String swift = '',
    String upi = '',
  }) => BankDetails(
    accountNumber: accountNumber.trim(),
    ifsc: ifsc.trim().toUpperCase(),
    swift: swift.trim().toUpperCase(),
    upi: upi.trim(),
  );

  factory BankDetails.fromJson(Object? raw) {
    if (raw is! Map) return const BankDetails();
    String s(String k) => raw[k] is String ? (raw[k] as String) : '';
    return BankDetails.of(
      accountNumber: s('accountNumber'),
      ifsc: s('ifsc'),
      swift: s('swift'),
      upi: s('upi'),
    );
  }

  final String accountNumber;
  final String ifsc;
  final String swift;
  final String upi;

  bool get isEmpty =>
      accountNumber.isEmpty && ifsc.isEmpty && swift.isEmpty && upi.isEmpty;

  /// Only the fields that have a value.
  Map<String, String> toJson() => {
    if (accountNumber.isNotEmpty) 'accountNumber': accountNumber,
    if (ifsc.isNotEmpty) 'ifsc': ifsc,
    if (swift.isNotEmpty) 'swift': swift,
    if (upi.isNotEmpty) 'upi': upi,
  };

  @override
  bool operator ==(Object other) =>
      other is BankDetails &&
      other.accountNumber == accountNumber &&
      other.ifsc == ifsc &&
      other.swift == swift &&
      other.upi == upi;

  @override
  int get hashCode => Object.hash(accountNumber, ifsc, swift, upi);
}

/// The stored JSON as `{accountId: BankDetails}`; empty entries are dropped.
Map<String, BankDetails> parseAccountDetails(Object? raw) {
  if (raw is! Map) return const {};
  final out = <String, BankDetails>{};
  raw.forEach((key, value) {
    if (key is! String) return;
    final d = BankDetails.fromJson(value);
    if (!d.isEmpty) out[key] = d;
  });
  return out;
}

/// The JSON to store: [all] with [accountId] set to [details], or removed
/// when [details] is empty.
Map<String, Object> withAccountDetails(
  Map<String, BankDetails> all,
  String accountId,
  BankDetails details,
) {
  final next = {...all};
  if (details.isEmpty) {
    next.remove(accountId);
  } else {
    next[accountId] = details;
  }
  return {for (final e in next.entries) e.key: e.value.toJson()};
}

abstract final class BankDetailsValidators {
  /// Optional; when given, `^[A-Z]{4}0[A-Z0-9]{6}$` after upper-casing.
  static String? ifsc(String? v) {
    final t = (v ?? '').trim().toUpperCase();
    if (t.isEmpty || _ifsc.hasMatch(t)) return null;
    return 'An IFSC is 11 characters, like HDFC0001234';
  }

  /// Optional; when given, 8 or 11 characters, like HDFCINBBXXX.
  static String? swift(String? v) {
    final t = (v ?? '').trim().toUpperCase();
    if (t.isEmpty || _swift.hasMatch(t)) return null;
    return 'A SWIFT code is 8 or 11 characters, like HDFCINBB';
  }
}

/// The block Copy and Share send, one line per known value:
///
/// ```
/// {holder or account name}
/// {bank} · {branch}
/// A/c {accountNumber}
/// IFSC {ifsc}
/// SWIFT {swift}
/// UPI {upi}
/// ```
String bankDetailsText({
  required String accountName,
  String? holder,
  String? bank,
  String? branch,
  required BankDetails details,
}) {
  String t(String? s) => (s ?? '').trim();
  final who = t(holder).isNotEmpty ? t(holder) : t(accountName);
  final where = [t(bank), t(branch)].where((s) => s.isNotEmpty).join(' · ');
  return [
    if (who.isNotEmpty) who,
    if (where.isNotEmpty) where,
    if (details.accountNumber.isNotEmpty) 'A/c ${details.accountNumber}',
    if (details.ifsc.isNotEmpty) 'IFSC ${details.ifsc}',
    if (details.swift.isNotEmpty) 'SWIFT ${details.swift}',
    if (details.upi.isNotEmpty) 'UPI ${details.upi}',
  ].join('\n');
}
