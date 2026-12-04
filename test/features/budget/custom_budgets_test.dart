import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/data/local/kv_cache_store.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/budget/application/budget_providers.dart';
import 'package:finroot_mobile/features/budget/application/custom_budget_editor.dart';
import 'package:finroot_mobile/features/budget/data/budgets_repository.dart';
import 'package:finroot_mobile/features/budget/data/category_buckets.dart';
import 'package:finroot_mobile/features/budget/data/custom_budgets.dart';
import 'package:finroot_mobile/features/budget/data/subcategory_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/budget_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/custom_budgets.dart';
import 'package:finroot_mobile/features/budget/domain/subcategory_buckets.dart';
import 'package:finroot_mobile/features/budget/presentation/needs_wants_screen.dart';
import 'package:finroot_mobile/features/categories/application/category_editor.dart';
import 'package:finroot_mobile/features/categories/data/category_settings.dart';
import 'package:finroot_mobile/features/categories/domain/category_lists.dart';
import 'package:finroot_mobile/features/categories/presentation/category_dialogs.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_categories.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_subcategories.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

/// The server: the settings by key, and the budget each saved amount is for.
class _Server {
  final settings = <String, Object?>{
    customBudgetsSettingKey: ['Responsibility'],
    categoryBucketsSettingKey: {'Family': 'Responsibility', 'Other': 'Play'},
    subcategoryBucketsSettingKey: {
      'Food & Dining': {'Snacks': 'Responsibility'},
    },
  };
  final amounts = <String, String>{'a1': 'Responsibility', 'a2': 'Needs'};

  /// Every write, in order.
  final log = <String>[];

  /// Saving this key fails once, as a dropped connection would.
  String? failOn;
}

class _Settings implements CategorySettingsGateway {
  _Settings(this.server);
  final _Server server;
  @override
  Future<Object?> load(String tenantId, String key) async =>
      server.settings[key];
  @override
  Future<void> save(String t, String? u, String key, Object value) async {
    if (server.failOn == key) {
      server.failOn = null;
      throw const NetworkFailure();
    }
    server.settings[key] = value;
    server.log.add(key);
  }

  @override
  Future<void> refile(String t, CategoryKind k, String from, String to) async {}
}

class _Buckets implements CategoryBucketsGateway {
  _Buckets(this.server);
  final _Server server;
  @override
  Future<Map<String, String>> load(String tenantId) async =>
      storedCategoryBuckets(server.settings[categoryBucketsSettingKey]);
  @override
  Future<void> save(String t, String? u, Map<String, String> value) async =>
      server.settings[categoryBucketsSettingKey] = value;
}

class _SubBuckets implements SubcategoryBucketsGateway {
  _SubBuckets(this.server);
  final _Server server;
  @override
  Future<SubcategoryBucketMap> load(String tenantId) async =>
      storedSubcategoryBuckets(server.settings[subcategoryBucketsSettingKey]);
  @override
  Future<void> save(String t, String? u, SubcategoryBucketMap value) async =>
      server.settings[subcategoryBucketsSettingKey] = value;
}

class _Amounts implements BudgetAmountsGateway {
  _Amounts(this.server);
  final _Server server;
  @override
  Future<bool> any(String tenantId, String bucket) async =>
      server.amounts.containsValue(bucket);
  @override
  Future<void> rename(String tenantId, String from, String to) async {
    server.amounts.updateAll((_, b) => b == from ? to : b);
    server.log.add('amounts');
  }

  @override
  Future<List<String>> deleteAll(String tenantId, String bucket) async {
    final gone = [
      for (final e in server.amounts.entries)
        if (e.value == bucket) e.key,
    ];
    gone.forEach(server.amounts.remove);
    server.log.add('amounts');
    return gone;
  }
}

class _Cache implements BudgetsRepository {
  final removed = <String>[];
  @override
  Future<void> removeFromCache(String id) async => removed.add(id);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Kv implements KvCacheStore {
  final _rows = <String, String>{};
  @override
  Future<String?> read(String scope, String key) async => _rows['$scope/$key'];
  @override
  Future<void> write(String scope, String key, String value) async =>
      _rows['$scope/$key'] = value;
  @override
  Future<void> delete(String scope, String key) async =>
      _rows.remove('$scope/$key');
}

class _Custom extends CustomExpenseCategories {
  @override
  Future<List<String>> build() async => ['Family'];
  @override
  Future<String> add(String raw) async => raw.trim();
}

class _CustomSubs extends CustomSubcategories {
  @override
  Future<Map<String, List<String>>> build() async => const {};
}

List<Override> _overrides(
  _Server server, {
  bool online = true,
  WorkspaceRole role = WorkspaceRole.owner,
  _Cache? cache,
}) => [
  currentRoleProvider.overrideWithValue(role),
  currentTenantIdProvider.overrideWithValue('t1'),
  currentUserIdProvider.overrideWithValue('u1'),
  isOnlineProvider.overrideWithValue(online),
  kvCacheStoreProvider.overrideWithValue(_Kv()),
  categorySettingsGatewayProvider.overrideWithValue(_Settings(server)),
  categoryBucketsGatewayProvider.overrideWithValue(_Buckets(server)),
  subcategoryBucketsGatewayProvider.overrideWithValue(_SubBuckets(server)),
  budgetAmountsGatewayProvider.overrideWithValue(_Amounts(server)),
  budgetsRepositoryProvider.overrideWithValue(cache ?? _Cache()),
  fetchChangedEntriesProvider.overrideWithValue(() async {}),
  budgetSpendRowsProvider.overrideWith((ref) async => const []),
  customExpenseCategoriesProvider.overrideWith(_Custom.new),
  customSubcategoriesProvider.overrideWith(_CustomSubs.new),
];

Future<void> _pump(
  WidgetTester tester,
  _Server server,
  Widget home, {
  WorkspaceRole role = WorkspaceRole.owner,
}) async {
  tester.view.physicalSize = const Size(800, 5000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(server, role: role),
      child: MaterialApp(theme: AppTheme.light, home: home),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _name(WidgetTester tester, String name, String action) async {
  await tester.enterText(find.byType(TextField).last, name);
  await _tap(tester, find.widgetWithText(FilledButton, action).last);
}

void main() {
  // The web's customBudgets.test.ts holds the same cases.
  group('the workspace\'s own budgets', () {
    test('are read defensively: no built-in names, no repeats', () {
      expect(
        parseCustomBudgets([
          ' Responsibility ', 'responsibility', 'needs', 'Wants', //
          'Wants (Play)', '', 4, null, 'Pets',
        ]),
        ['Responsibility', 'Pets'],
      );
      for (final bad in [
        null,
        'x',
        4,
        {'a': 1},
      ]) {
        expect(parseCustomBudgets(bad), isEmpty);
      }
    });

    test('need a name of their own', () {
      expect(budgetNameProblem('Parents', ['Responsibility']), isNull);
      expect(budgetNameProblem('  ', []), contains('Type a name'));
      expect(budgetNameProblem('x' * 41, []), contains('40 letters'));
      for (final n in ['agri', 'Wants', 'RESPONSIBILITY ']) {
        expect(
          budgetNameProblem(n, ['Responsibility']),
          contains('already a budget'),
        );
      }
    });

    test('come after the built-in ones', () {
      expect(bucketsNeedsFirst(['Responsibility']), [
        'Needs', 'Play', 'Financial Freedom', 'Education', //
        'Long-Term Savings', 'Giving', 'Agri', 'Responsibility',
      ]);
    });

    test('can be chosen once in the list', () {
      const own = ['Responsibility'];
      const choices = {'Family': 'Responsibility'};
      const subs = {
        'Food & Dining': {'Snacks': 'Responsibility'},
      };
      expect(parseCategoryBuckets(choices), isEmpty);
      expect(parseCategoryBuckets(choices, own), choices);
      expect(parseSubcategoryBuckets(subs), isEmpty);
      expect(parseSubcategoryBuckets(subs, own), subs);
    });

    test('take their categories along, and give them back', () {
      const choices = {
        'Family': 'Responsibility',
        'Rent': 'Responsibility',
        'Other': 'Play',
      };
      expect(moveCategoryChoices(choices, 'Responsibility', 'Duty'), {
        'Family': 'Duty',
        'Rent': 'Duty',
        'Other': 'Play',
      });
      final after = moveCategoryChoices(choices, 'Responsibility', null);
      expect(after, {'Other': 'Play'});
      expect(bucketForCategory('Family', after), 'Needs');
      const subs = {
        'Food': {'Snacks': 'Responsibility', 'Tea': 'Play'},
        'Farm': {'Seeds': 'Responsibility'},
      };
      expect(moveSubcategoryChoices(subs, 'Responsibility', null), {
        'Food': {'Tea': 'Play'},
      });
    });
  });

  group('the editor', () {
    ProviderContainer container(
      _Server server, {
      bool online = true,
      _Cache? cache,
    }) {
      final c = ProviderContainer(
        overrides: _overrides(server, online: online, cache: cache),
      );
      addTearDown(c.dispose);
      return c;
    }

    test('what counts in one is kept, and shown', () async {
      final c = container(_Server());
      expect(
        (await c.read(categoryBucketsProvider.future))['Family'],
        'Responsibility',
      );
    });

    test('moving another category does not lose them', () async {
      final server = _Server();
      final c = container(server);
      await c.read(categoryBucketsProvider.notifier).setBucket('Rent', 'Play');
      expect(server.settings[categoryBucketsSettingKey], {
        'Family': 'Responsibility',
        'Other': 'Play',
        'Rent': 'Play',
      });
      expect(
        c.read(categoryBucketsProvider).value!['Family'],
        'Responsibility',
      );
    });

    test('renames with categories and amounts, the list last', () async {
      final server = _Server();
      final c = container(server);
      await c.read(customBudgetEditorProvider).rename('Responsibility', 'Duty');
      expect(server.log, [
        customBudgetsSettingKey,
        categoryBucketsSettingKey,
        subcategoryBucketsSettingKey,
        'amounts',
        customBudgetsSettingKey,
      ]);
      expect(server.settings[customBudgetsSettingKey], ['Duty']);
      expect(server.amounts, {'a1': 'Duty', 'a2': 'Needs'});
      expect(c.read(customBudgetsProvider), ['Duty']);
      expect(c.read(categoryBucketsProvider).value!['Family'], 'Duty');
    });

    test('finishes a rename that lost its connection', () async {
      final server = _Server()..failOn = subcategoryBucketsSettingKey;
      final c = container(server);
      final editor = c.read(customBudgetEditorProvider);
      await expectLater(
        editor.rename('Responsibility', 'Duty'),
        throwsA(isA<NetworkFailure>()),
      );
      // Half way, both are in the list, so nothing counted in either is lost.
      expect(c.read(customBudgetsProvider), ['Responsibility', 'Duty']);
      await editor.rename('Responsibility', 'Duty');
      expect(server.settings[customBudgetsSettingKey], ['Duty']);
      expect(server.settings[subcategoryBucketsSettingKey], {
        'Food & Dining': {'Snacks': 'Duty'},
      });
    });

    test('does not rename onto amounts left under that name', () async {
      final server = _Server()..amounts['old'] = 'Duty';
      final c = container(server);
      await expectLater(
        c.read(customBudgetEditorProvider).rename('Responsibility', 'Duty'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(server.log, isEmpty);
    });

    test(
      'deletes it, its amounts here too, and gives categories back',
      () async {
        final server = _Server();
        final cache = _Cache();
        final c = container(server, cache: cache);
        await c.read(customBudgetEditorProvider).delete('Responsibility');
        expect(server.settings[customBudgetsSettingKey], isEmpty);
        expect(server.settings[categoryBucketsSettingKey], {'Other': 'Play'});
        expect(server.settings[subcategoryBucketsSettingKey], isEmpty);
        expect(server.amounts, {'a2': 'Needs'});
        expect(cache.removed, ['a1']);
      },
    );

    test('needs a connection', () async {
      final server = _Server();
      await expectLater(
        container(
          server,
          online: false,
        ).read(customBudgetEditorProvider).add('Parents'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(server.log, isEmpty);
    });
  });

  testWidgets('What counts where adds one and opens it', (tester) async {
    final server = _Server();
    await _pump(tester, server, const NeedsWantsScreen());
    expect(find.byKey(const Key('delete-budget')), findsNothing);
    await _tap(tester, find.byKey(const Key('new-budget')));
    await _name(tester, 'giving', 'Add');
    expect(find.textContaining('already a budget'), findsOneWidget);
    await _name(tester, 'Parents', 'Add');
    expect(server.settings[customBudgetsSettingKey], [
      'Responsibility',
      'Parents',
    ]);
    expect(find.text('Add to Parents'), findsOneWidget);
    expect(find.byKey(const Key('delete-budget')), findsOneWidget);
  });

  testWidgets('it is deleted from there after asking', (tester) async {
    final server = _Server();
    await _pump(
      tester,
      server,
      const NeedsWantsScreen(bucket: 'Responsibility'),
    );
    expect(find.byKey(const Key('bucket-for-Family')), findsOneWidget);
    await _tap(tester, find.byKey(const Key('delete-budget')));
    expect(server.log, isEmpty);
    await _tap(tester, find.widgetWithText(FilledButton, 'Delete'));
    expect(server.settings[customBudgetsSettingKey], isEmpty);
    // Back on Needs, where Family now counts.
    expect(find.text('Add to Needs'), findsOneWidget);
    expect(find.byKey(const Key('bucket-for-Family')), findsOneWidget);
  });

  testWidgets('a viewer is not offered it', (tester) async {
    await _pump(
      tester,
      _Server(),
      const NeedsWantsScreen(bucket: 'Responsibility'),
      role: WorkspaceRole.viewer,
    );
    expect(find.byKey(const Key('new-budget')), findsNothing);
    expect(find.byKey(const Key('delete-budget')), findsNothing);
  });

  testWidgets('Needs can be renamed: only its name changes, and back', (
    tester,
  ) async {
    final server = _Server();
    await _pump(tester, server, const NeedsWantsScreen());
    expect(find.byKey(const Key('reset-budget-name')), findsNothing);
    await _tap(tester, find.byKey(const Key('rename-budget')));
    await _name(tester, 'Responsibility', 'Save');
    expect(find.textContaining('already a budget'), findsOneWidget);
    await _name(tester, 'Food', 'Save');
    expect(server.settings[budgetNamesSettingKey], {'Needs': 'Food'});
    // Nothing else was written: the amounts and choices keep "Needs".
    expect(server.log, [budgetNamesSettingKey]);
    expect(server.amounts['a2'], 'Needs');
    expect(find.text('Add to Food'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('reset-budget-name')));
    expect(server.settings[budgetNamesSettingKey], isEmpty);
    expect(find.text('Add to Needs'), findsOneWidget);
  });

  testWidgets('a new category can count in a budget made on the spot', (
    tester,
  ) async {
    final server = _Server();
    await _pump(tester, server, const Scaffold(body: NewCategoryDialog()));
    await tester.enterText(find.byType(TextField), 'School fees');
    expect(
      find.byKey(const Key('new-category-bucket-Responsibility')),
      findsOneWidget,
    );
    await _tap(tester, find.byKey(const Key('new-category-new-budget')));
    await _name(tester, 'Parents', 'Add');
    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(const Key('new-category-bucket-Parents')),
          )
          .selected,
      isTrue,
    );
    await _tap(tester, find.widgetWithText(FilledButton, 'Add'));
    expect(
      server.settings[categoryBucketsSettingKey],
      containsPair('School fees', 'Parents'),
    );
  });
}
