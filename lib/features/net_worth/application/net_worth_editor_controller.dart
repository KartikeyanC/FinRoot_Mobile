import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../core/providers/providers.dart';
import '../../../domain/constants.dart';
import '../../menus/application/menu_providers.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/net_worth_gateway.dart';
import '../data/net_worth_values_gateway.dart';
import '../domain/net_worth.dart';
import 'net_worth_providers.dart';

/// Add / edit / delete a manual net-worth line, and its past values (R6).
/// Online-only; menu-gated (`net-worth` — ADR-0002).
class NetWorthEditorController {
  NetWorthEditorController(this._ref);

  final Ref _ref;

  /// [NetWorthSaved.savedAtFullShare] when the database could not keep the
  /// ownership share yet.
  Future<NetWorthSaved> add(NetWorthDraft draft) =>
      _write((t) => _ref.read(netWorthGatewayProvider).addEntry(t, draft));

  Future<NetWorthSaved> update(String id, NetWorthDraft draft) async {
    final saved = await _write(
      (t) => _ref.read(netWorthGatewayProvider).updateEntry(t, id, draft),
    );
    // A new amount is recorded in the item's history by the database.
    _ref.invalidate(netWorthEntryValuesProvider(id));
    return saved;
  }

  Future<void> delete(String id) =>
      _write((t) => _ref.read(netWorthGatewayProvider).deleteEntry(t, id));

  /// "Add a past value": what the item was worth on [asOf].
  Future<void> addPastValue(
    String entryId, {
    required Money value,
    required DateTime asOf,
  }) async {
    await _write(
      (t) => _ref
          .read(netWorthValuesGatewayProvider)
          .add(t, entryId, value: value, asOf: asOf),
      entries: false,
    );
    _ref.invalidate(netWorthEntryValuesProvider(entryId));
  }

  Future<void> removeValue(String entryId, String valueId) async {
    await _write(
      (t) => _ref.read(netWorthValuesGatewayProvider).remove(t, valueId),
      entries: false,
    );
    _ref.invalidate(netWorthEntryValuesProvider(entryId));
  }

  Future<T> _write<T>(
    Future<T> Function(String tenantId) action, {
    bool entries = true,
  }) async {
    final tenantId = _ref.read(currentTenantIdProvider);
    if (tenantId == null) throw AuthFailure.sessionExpired();
    final role = _ref.read(currentRoleProvider);
    if (role != null && !role.canWrite) {
      throw const PermissionFailure(
        message: 'Your role in this workspace is view-only.',
      );
    }
    if (_ref.read(menuStatusProvider(FeatureMenu.netWorth)) ==
        MenuStatus.locked) {
      throw const PermissionFailure(
        message: 'Net worth isn\'t available in this workspace.',
      );
    }
    if (!_ref.read(isOnlineProvider)) throw const NetworkFailure();
    final result = await action(tenantId);
    if (entries) _ref.invalidate(netWorthEntriesProvider);
    return result;
  }
}

final netWorthEditorControllerProvider = Provider<NetWorthEditorController>(
  (ref) => NetWorthEditorController(ref),
  name: 'netWorthEditorController',
);
