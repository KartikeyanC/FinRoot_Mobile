// Turns a read EPF passbook or NPS statement into the PF investment form's
// fields (asset "pf"; fields.pf_kind says which). Pure; the web has the same
// mapping (src/lib/retirement/retirementFields.ts).

import '../../documents/domain/doc_text.dart';
import 'epf_passbook.dart';
import 'nps_statement.dart';

/// fields.pf_kind values and their labels, as the web shows them.
const List<({String value, String label})> kPfKinds = [
  (value: 'epf', label: 'EPF (employer provident fund)'),
  (value: 'nps', label: 'NPS (National Pension System)'),
  (value: 'ppf', label: 'PPF (Public Provident Fund)'),
  (value: 'vpf', label: 'VPF (voluntary provident fund)'),
  (value: 'other', label: 'Other'),
];

/// `String(Math.round(n * 100) / 100)`, as the web stores the figures.
String _money(double n) => jsNumberText(round2(n));

/// Form fields from an EPF passbook. Employee and employer shares are
/// balances, interest included.
Map<String, String> epfFields(EpfRead r) {
  final out = <String, String>{
    'pf_kind': 'epf',
    'employee': _money(r.employee),
    'employer': _money(r.employer),
    'balance': _money(r.balance),
  };
  if (r.pension != 0) out['pension'] = _money(r.pension);
  final uan = r.uan;
  if (uan != null && uan.isNotEmpty) out['uan'] = uan;
  final memberId = r.memberId;
  if (memberId != null && memberId.isNotEmpty) out['member_id'] = memberId;
  final asOf = r.asOf;
  if (asOf != null && asOf.isNotEmpty) out['as_of'] = asOf;
  final est = r.establishment;
  if (est != null && est.isNotEmpty) {
    out['name'] = 'EPF - $est';
  } else if (uan != null && uan.isNotEmpty) {
    out['name'] =
        'EPF - UAN ${uan.substring(uan.length < 4 ? 0 : uan.length - 4)}';
  }
  return out;
}

/// Form fields from an NPS statement. What you paid in goes in "employee";
/// NPS doesn't split out an employer share.
Map<String, String> npsFields(NpsRead r) {
  final out = <String, String>{'pf_kind': 'nps', 'employer': '0'};
  final c = r.contribution;
  if (c != null) {
    final net = c - (r.withdrawal ?? 0);
    out['employee'] = _money(net < 0 ? 0 : net);
  }
  if (r.value != null) out['balance'] = _money(r.value!);
  if (r.tier1 != null) out['tier1'] = _money(r.tier1!);
  if (r.tier2 != null) out['tier2'] = _money(r.tier2!);
  if (r.xirr != null) out['xirr'] = jsNumberText(r.xirr!);
  final pran = r.pran;
  if (pran != null && pran.isNotEmpty) {
    out['pran'] = pran;
    out['name'] =
        'NPS - PRAN ${pran.substring(pran.length < 4 ? 0 : pran.length - 4)}';
  }
  final asOf = r.asOf;
  if (asOf != null && asOf.isNotEmpty) out['as_of'] = asOf;
  return out;
}

/// True when the read found a balance worth filling in.
bool epfUseful(EpfRead r) => r.source != EpfSource.none && r.balance > 0;
bool npsUseful(NpsRead r) => (r.value ?? 0) > 0;
