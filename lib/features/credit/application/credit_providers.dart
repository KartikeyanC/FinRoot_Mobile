import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../categories/data/category_settings.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/credit_gateway.dart';
import '../domain/credit_report.dart';
import '../domain/credit_store.dart';

/// R10 (0.1.53): the saved credit report (workspace setting `credit_report`),
/// read through the same `tenant_settings` cache as the other workspace
/// settings. Null when none was saved.
final creditReportProvider = Provider<CreditReportSetting?>(
  (ref) => parseCreditReport(
    ref.watch(categorySettingProvider(creditReportSettingKey)).value,
  ),
  name: 'creditReport',
);

/// "Get my score" is switched on: credit-bureau answers its ping with ok and
/// ready. Pinged only when signed in and online, with a 10 s timeout, as bank
/// sync does.
final creditBureauAvailableProvider = FutureProvider<bool>((ref) async {
  if (!ref.watch(isSignedInProvider) || !ref.watch(isOnlineProvider)) {
    return false;
  }
  return ref.watch(creditGatewayProvider).available();
}, name: 'creditBureauAvailable');

/// Checks used this month against the plan.
final creditQuotaProvider = FutureProvider<CreditQuota?>((ref) async {
  final tenantId = ref.watch(currentTenantIdProvider);
  if (tenantId == null) return null;
  return ref.watch(creditGatewayProvider).quota(tenantId);
}, name: 'creditQuota');

class CreditWriter {
  CreditWriter(this._ref, {DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;
  final Ref _ref;
  final DateTime Function() _clock;

  /// Saves [read] as the latest report ("upload" or "partner"); its score
  /// joins the history. Reads the row fresh first, so a report saved
  /// meanwhile on the web keeps its history point.
  Future<void> save(CreditReportRead read, String source) async {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    if (!_ref.read(isOnlineProvider)) throw const NetworkFailure();
    final gateway = _ref.read(categorySettingsGatewayProvider);
    final current = await gateway.load(tenantId, creditReportSettingKey);
    final next = withReport(
      parseCreditReport(current),
      read,
      source,
      // To the millisecond, as the web's toISOString writes it.
      DateTime.fromMillisecondsSinceEpoch(
        _clock().millisecondsSinceEpoch,
        isUtc: true,
      ).toIso8601String(),
    );
    await gateway.save(
      tenantId,
      _ref.read(currentUserIdProvider),
      creditReportSettingKey,
      next.toJson(),
    );
    _ref.invalidate(categorySettingProvider(creditReportSettingKey));
  }
}

final creditWriterProvider = Provider<CreditWriter>(
  CreditWriter.new,
  name: 'creditWriter',
);
