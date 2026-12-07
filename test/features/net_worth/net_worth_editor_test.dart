import 'package:decimal/decimal.dart';
import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/core/money/money.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/domain/constants.dart';
import 'package:finroot_mobile/features/menus/application/menu_providers.dart';
import 'package:finroot_mobile/features/net_worth/application/net_worth_editor_controller.dart';
import 'package:finroot_mobile/features/net_worth/data/net_worth_gateway.dart';
import 'package:finroot_mobile/features/net_worth/data/net_worth_values_gateway.dart';
import 'package:finroot_mobile/features/net_worth/domain/net_worth.dart';
import 'package:finroot_mobile/features/net_worth/domain/net_worth_shares.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeGateway implements NetWorthGateway {
  final List<String> calls = [];

  @override
  Future<List<NetWorthEntry>> listEntries(String t) async => const [];

  /// What the database "did" with a share (R6).
  NetWorthSaved result = NetWorthSaved.saved;

  @override
  Future<NetWorthSaved> addEntry(String t, NetWorthDraft d) async {
    calls.add('add:${d.kind}:${d.group}:${d.amount.amount}:${d.share}');
    return result;
  }

  @override
  Future<NetWorthSaved> updateEntry(
    String t,
    String id,
    NetWorthDraft d,
  ) async {
    calls.add('update:$id:${d.share}');
    return result;
  }

  @override
  Future<void> deleteEntry(String t, String id) async => calls.add('del:$id');

  @override
  Future<List<NetWorthPoint>> history(String t) async => const [];

  @override
  Future<void> recordSnapshot(
    String t, {
    required double assets,
    required double liabilities,
  }) async => calls.add('snap:$assets:$liabilities');
}

class _FakeValues implements NetWorthValuesGateway {
  final List<String> calls = [];

  @override
  Future<List<EntryValue>> list(String t, String entryId) async => const [];

  @override
  Future<void> add(
    String t,
    String entryId, {
    required Money value,
    required DateTime asOf,
  }) async => calls.add('add:$t:$entryId:${value.amount}:${isoDate(asOf)}');

  @override
  Future<void> remove(String t, String id) async => calls.add('remove:$t:$id');
}

ProviderContainer _container(
  _FakeGateway g, {
  WorkspaceRole role = WorkspaceRole.owner,
  bool online = true,
  MenuStatus menu = MenuStatus.available,
  _FakeValues? values,
}) {
  final c = ProviderContainer(
    overrides: [
      currentTenantIdProvider.overrideWithValue('t1'),
      currentRoleProvider.overrideWithValue(role),
      isOnlineProvider.overrideWithValue(online),
      netWorthGatewayProvider.overrideWithValue(g),
      netWorthValuesGatewayProvider.overrideWithValue(values ?? _FakeValues()),
      menuStatusProvider(FeatureMenu.netWorth).overrideWithValue(menu),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

void main() {
  final draft = NetWorthDraft(
    kind: 'liability',
    group: 'home_loan',
    name: 'Flat EMI',
    amount: Money.parse('3500000'),
  );

  test('add sends the entry', () async {
    final g = _FakeGateway();
    await _container(g).read(netWorthEditorControllerProvider).add(draft);
    expect(g.calls.single, 'add:liability:home_loan:3500000:100');
  });

  test('R6: a share is sent, and a dropped one is reported', () async {
    final g = _FakeGateway()..result = NetWorthSaved.savedAtFullShare;
    final half = NetWorthDraft(
      kind: 'asset',
      group: 'other_asset',
      name: 'Flat',
      amount: Money.parse('8000000'),
      ownershipPct: Decimal.fromInt(50),
    );
    final saved = await _container(g)
        .read(netWorthEditorControllerProvider)
        .update('e1', half);
    expect(g.calls.single, 'update:e1:50');
    expect(saved, NetWorthSaved.savedAtFullShare);
  });

  test('R6: past values go through the history, same checks', () async {
    final values = _FakeValues();
    final c = _container(_FakeGateway(), values: values);
    final editor = c.read(netWorthEditorControllerProvider);
    await editor.addPastValue(
      'e1',
      value: Money.parse('6200000'),
      asOf: DateTime(2024, 3, 31),
    );
    await editor.removeValue('e1', 'v9');
    expect(values.calls, ['add:t1:e1:6200000:2024-03-31', 'remove:t1:v9']);

    final viewer = _FakeValues();
    await expectLater(
      _container(_FakeGateway(), role: WorkspaceRole.viewer, values: viewer)
          .read(netWorthEditorControllerProvider)
          .addPastValue('e1', value: Money.parse('1'), asOf: DateTime(2024)),
      throwsA(isA<PermissionFailure>()),
    );
    expect(viewer.calls, isEmpty);
  });

  test('locked net-worth menu refuses the write', () async {
    final g = _FakeGateway();
    await expectLater(
      _container(
        g,
        menu: MenuStatus.locked,
      ).read(netWorthEditorControllerProvider).add(draft),
      throwsA(isA<PermissionFailure>()),
    );
    expect(g.calls, isEmpty);
  });

  test('offline / viewer refused', () async {
    await expectLater(
      _container(
        _FakeGateway(),
        online: false,
      ).read(netWorthEditorControllerProvider).add(draft),
      throwsA(isA<NetworkFailure>()),
    );
    await expectLater(
      _container(
        _FakeGateway(),
        role: WorkspaceRole.viewer,
      ).read(netWorthEditorControllerProvider).add(draft),
      throwsA(isA<PermissionFailure>()),
    );
  });
}
