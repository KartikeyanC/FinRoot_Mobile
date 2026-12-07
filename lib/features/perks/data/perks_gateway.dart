import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/providers.dart';
import '../../plans/domain/plan_limits.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/perks.dart';

/// Perks (R8): offers from `site_settings.landing_perks`, the plan in force
/// from `tenant_subscription_status`, and its limits from `plan_limit()`.
class PerksData {
  const PerksData({
    required this.planName,
    required this.paid,
    required this.offers,
    required this.limits,
  });

  final String? planName;
  final bool paid;
  final List<PerkOffer> offers;

  /// Empty before the R8 migration (plan_limit() missing).
  final Map<PlanLimitKey, int> limits;
}

final perksProvider = FutureProvider<PerksData>((ref) async {
  final client = ref.watch(supabaseClientProvider);
  final tenantId = ref.watch(currentTenantIdProvider);

  var offers = const <PerkOffer>[];
  try {
    final row = await client
        .from('site_settings')
        .select('value')
        .eq('key', kPerksKey)
        .maybeSingle();
    offers = normalizePerks(row?['value']);
  } on Object {
    // No row, or offline: no offers.
  }

  String? planName;
  var paid = false;
  final limits = <PlanLimitKey, int>{};
  if (tenantId != null) {
    try {
      final s = await client.rpc<dynamic>(
        'tenant_subscription_status',
        params: {'p_tenant_id': tenantId},
      );
      final r = s is List && s.isNotEmpty ? s.first : s;
      if (r is Map) {
        final status = '${r['status'] ?? ''}'.toLowerCase();
        if (status == 'active' || status == 'trialing') {
          planName = r['plan_name'] as String?;
        }
      }
    } on Object {
      // Unknown plan: shown as "your plan".
    }
    try {
      for (final k in PlanLimitKey.values) {
        final v = await client.rpc<dynamic>(
          'plan_limit',
          params: {'p_tenant_id': tenantId, 'p_key': k.wire},
        );
        limits[k] = limitFromWire(v);
      }
    } on Object {
      limits.clear(); // before the R8 migration
    }
    if (planName != null) {
      try {
        final p = await client
            .from('plans')
            .select('price_cents')
            .eq('name', planName)
            .maybeSingle();
        paid = ((p?['price_cents'] as num?) ?? 0) > 0;
      } on Object {
        paid = limits.values.any((v) => v != 0);
      }
    }
  }
  return PerksData(planName: planName, paid: paid, offers: offers, limits: limits);
}, name: 'perks');
