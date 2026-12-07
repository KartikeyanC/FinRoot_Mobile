// Turns what was read from a policy document into the Insurance form's
// fields, and into what is stored in insurance.extracted. Pure; the web has
// the same mapping (src/lib/documents/policyForm.ts).

import 'policy_text.dart';

/// The form fields a read fills; null means "not found, leave as it is".
class PolicyFormPatch {
  const PolicyFormPatch({
    this.category,
    this.policyName,
    this.provider,
    this.policyNumber,
    this.sumInsured,
    this.premium,
    this.payStructure,
    this.paymentFrequency,
    this.dueDate,
  });

  /// health | life | vehicle | other (the Insurance form's category ids).
  final String? category;
  final String? policyName;
  final String? provider;
  final String? policyNumber;
  final double? sumInsured;
  final double? premium;

  /// "1-Pay" | "Regular-Pay"
  final String? payStructure;

  /// "Monthly" | "Quarterly" | "Half-Yearly" | "Annual" | "One-Time"
  final String? paymentFrequency;

  /// yyyy-mm-dd
  final String? dueDate;
}

const Map<PolicyFrequency, String> _freq = {
  PolicyFrequency.monthly: 'Monthly',
  PolicyFrequency.quarterly: 'Quarterly',
  PolicyFrequency.halfYearly: 'Half-Yearly',
  PolicyFrequency.yearly: 'Annual',
  PolicyFrequency.single: 'One-Time',
};

/// The form fields the read fills. Only what was found; the person checks the
/// rest. The due date is the next premium date, else (cover that renews) the
/// expiry date; a life policy's maturity is not a due date. [today] is
/// yyyy-mm-dd.
PolicyFormPatch policyReadToForm(PolicyRead r, String today) {
  final provider = r.insurer;
  final category = r.category;
  final name =
      r.productName ??
      (provider != null && category != null
          ? '$provider ${category == PolicyCategory.vehicle ? 'motor' : category.code} cover'
          : null);
  final renewal = category == PolicyCategory.life ? null : r.endDate;
  String? due;
  for (final d in [r.nextDueDate, renewal]) {
    if (d != null && d.isNotEmpty && d.compareTo(today) >= 0) {
      due = d;
      break;
    }
  }
  due ??= r.nextDueDate ?? renewal;
  final f = r.frequency;
  return PolicyFormPatch(
    category: category?.code,
    provider: provider != null && provider.isNotEmpty ? provider : null,
    policyName: name != null && name.isNotEmpty ? name : null,
    policyNumber: r.policyNumber != null && r.policyNumber!.isNotEmpty
        ? r.policyNumber
        : null,
    sumInsured: r.sumInsured != null && r.sumInsured != 0 ? r.sumInsured : null,
    premium: r.premium != null && r.premium != 0 ? r.premium : null,
    paymentFrequency: f == null ? null : _freq[f],
    payStructure: f == null
        ? null
        : (f == PolicyFrequency.single ? '1-Pay' : 'Regular-Pay'),
    dueDate: due != null && due.isNotEmpty ? due : null,
  );
}

/// What insurance.extracted holds.
class PolicyExtracted {
  const PolicyExtracted({
    required this.source,
    required this.readAt,
    required this.insurerId,
    required this.holder,
    required this.nominee,
    required this.startDate,
    required this.endDate,
    required this.terms,
  });

  factory PolicyExtracted.fromJson(Map<String, dynamic> j) => PolicyExtracted(
    source: (j['source'] as String?) ?? 'device',
    readAt: (j['read_at'] as String?) ?? '',
    insurerId: j['insurer_id'] as String?,
    holder: j['holder'] as String?,
    nominee: j['nominee'] as String?,
    startDate: j['start_date'] as String?,
    endDate: j['end_date'] as String?,
    terms: [
      for (final t in (j['terms'] as List? ?? const []))
        if (t is Map)
          PolicyTerm(
            key: '${t['key'] ?? ''}',
            label: '${t['label'] ?? ''}',
            value: '${t['value'] ?? ''}',
          ),
    ],
  );

  /// "device" (read on the phone or in the browser) or "gemini".
  final String source;

  /// An ISO timestamp.
  final String readAt;
  final String? insurerId;
  final String? holder;
  final String? nominee;
  final String? startDate;
  final String? endDate;
  final List<PolicyTerm> terms;

  Map<String, Object?> toJson() => {
    'source': source,
    'read_at': readAt,
    'insurer_id': insurerId,
    'holder': holder,
    'nominee': nominee,
    'start_date': startDate,
    'end_date': endDate,
    'terms': [for (final t in terms) t.toJson()],
  };
}

PolicyExtracted extractedFrom(PolicyRead r, String source, String readAt) =>
    PolicyExtracted(
      source: source,
      readAt: readAt,
      insurerId: r.insurerId,
      holder: r.holder,
      nominee: r.nominee,
      startDate: r.startDate,
      endDate: r.endDate,
      terms: r.terms,
    );
