// The bundled insurer list (assets/data/insurers.json): how to claim with each
// insurer, their helpline and hospital finder, and the claim settlement ratio
// IRDAI published. Shown next to a saved policy. The web bundles the same file
// (src/lib/documents/insurers.json); keep them byte-identical. Pure: the
// asset is loaded by insurersProvider.

import 'policy_text.dart';

/// The share of claims an insurer paid, as IRDAI published it.
class ClaimRatio {
  const ClaimRatio({
    required this.value,
    required this.basis,
    required this.year,
    required this.source,
  });

  factory ClaimRatio.fromJson(Map<String, dynamic> j) => ClaimRatio(
    value: (j['value'] as num).toDouble(),
    basis: j['basis'] as String,
    year: j['year'] as String,
    source: j['source'] as String,
  );

  final double value;

  /// e.g. "number of claims".
  final String basis;

  /// e.g. "FY2024-25".
  final String year;
  final String source;
}

class InsurerInfo {
  const InsurerInfo({
    required this.id,
    required this.name,
    required this.aliases,
    required this.kind,
    this.helpline,
    this.claimEmail,
    this.website,
    this.claimPage,
    this.hospitalSearchUrl,
    this.claimSettlementRatio,
    this.sources = const [],
  });

  factory InsurerInfo.fromJson(Map<String, dynamic> j) => InsurerInfo(
    id: j['id'] as String,
    name: j['name'] as String,
    aliases: (j['aliases'] as List? ?? const []).cast<String>(),
    kind: j['kind'] as String,
    helpline: j['helpline'] as String?,
    claimEmail: j['claimEmail'] as String?,
    website: j['website'] as String?,
    claimPage: j['claimPage'] as String?,
    hospitalSearchUrl: j['hospitalSearchUrl'] as String?,
    claimSettlementRatio: j['claimSettlementRatio'] == null
        ? null
        : ClaimRatio.fromJson(
            j['claimSettlementRatio'] as Map<String, dynamic>,
          ),
    sources: (j['sources'] as List? ?? const []).cast<String>(),
  );

  final String id;
  final String name;
  final List<String> aliases;

  /// life | health | general
  final String kind;
  final String? helpline;
  final String? claimEmail;
  final String? website;
  final String? claimPage;
  final String? hospitalSearchUrl;
  final ClaimRatio? claimSettlementRatio;
  final List<String> sources;

  InsurerAliases get asAliases =>
      InsurerAliases(id: id, name: name, aliases: aliases);
}

/// One way to claim: a title and its steps.
typedef ClaimWay = ({String title, List<String> steps});

/// The whole bundled file.
class InsurerCatalog {
  const InsurerCatalog({
    required this.asOf,
    required this.insurers,
    required this.healthCashless,
    required this.healthReimbursement,
    required this.lifeDeath,
    required this.motor,
  });

  factory InsurerCatalog.fromJson(Map<String, dynamic> j) {
    final steps = j['steps'] as Map<String, dynamic>;
    List<String> s(String k) => (steps[k] as List).cast<String>();
    return InsurerCatalog(
      asOf: j['asOf'] as String,
      insurers: [
        for (final i in (j['insurers'] as List).cast<Map<String, dynamic>>())
          InsurerInfo.fromJson(i),
      ],
      healthCashless: s('healthCashless'),
      healthReimbursement: s('healthReimbursement'),
      lifeDeath: s('lifeDeath'),
      motor: s('motor'),
    );
  }

  static const empty = InsurerCatalog(
    asOf: '',
    insurers: [],
    healthCashless: [],
    healthReimbursement: [],
    lifeDeath: [],
    motor: [],
  );

  /// yyyy-mm-dd the details were checked.
  final String asOf;
  final List<InsurerInfo> insurers;
  final List<String> healthCashless;
  final List<String> healthReimbursement;
  final List<String> lifeDeath;
  final List<String> motor;

  /// The insurers as [readPolicyText] wants them.
  List<InsurerAliases> get aliases => [for (final i in insurers) i.asAliases];

  InsurerInfo? byId(String? id) {
    if (id == null) return null;
    for (final i in insurers) {
      if (i.id == id) return i;
    }
    return null;
  }

  /// The insurer a provider name (or a document's text) refers to, if known.
  InsurerInfo? insurerFor(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    return byId(findInsurer(text, aliases)?.id);
  }

  /// Which claim steps fit a policy of this category.
  List<ClaimWay> stepsFor(String category) => switch (category) {
    'health' => [
      (title: 'Cashless, at a network hospital', steps: healthCashless),
      (title: 'Pay first, claim back', steps: healthReimbursement),
    ],
    'life' => [(title: 'Claiming on a death', steps: lifeDeath)],
    'vehicle' => [(title: 'Claiming for your vehicle', steps: motor)],
    _ => const [],
  };
}
