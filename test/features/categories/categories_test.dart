import 'package:finroot_mobile/core/error/failure.dart';
import 'package:finroot_mobile/core/providers/providers.dart';
import 'package:finroot_mobile/data/local/kv_cache_store.dart';
import 'package:finroot_mobile/design/design.dart';
import 'package:finroot_mobile/features/budget/application/budget_providers.dart';
import 'package:finroot_mobile/features/budget/data/category_buckets.dart';
import 'package:finroot_mobile/features/budget/data/subcategory_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/budget_buckets.dart';
import 'package:finroot_mobile/features/budget/domain/subcategory_buckets.dart';
import 'package:finroot_mobile/features/categories/application/category_editor.dart';
import 'package:finroot_mobile/features/categories/data/category_settings.dart';
import 'package:finroot_mobile/features/categories/domain/category_lists.dart';
import 'package:finroot_mobile/features/categories/presentation/categories_screen.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_categories.dart';
import 'package:finroot_mobile/features/quick_add/data/custom_subcategories.dart';
import 'package:finroot_mobile/features/quick_add/domain/expense_subcategories.dart';
import 'package:finroot_mobile/features/recurring/application/recurring_providers.dart';
import 'package:finroot_mobile/features/workspace/application/workspace_providers.dart';
import 'package:finroot_mobile/features/workspace/domain/membership.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

/// The server: every setting by key, and each entry's (kind, category).
class _Server {
  _Server(this.settings, this.entries);
  final Map<String, Object?> settings;
  final List<(String, String)> entries;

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
  Future<void> save(
    String tenantId,
    String? userId,
    String key,
    Object value,
  ) async {
    if (server.failOn == key) {
      server.failOn = null;
      throw const NetworkFailure();
    }
    server.settings[key] = value;
  }

  @override
  Future<void> refile(
    String tenantId,
    CategoryKind kind,
    String from,
    String to,
  ) async {
    for (var i = 0; i < server.entries.length; i++) {
      if (server.entries[i] == (kind.name, from)) {
        server.entries[i] = (kind.name, to);
      }
    }
  }
}

Map<String, dynamic>? _json(Object? v) =>
    v == null ? null : Map<String, dynamic>.from(v as Map);

class _Customs implements CustomCategoriesGateway {
  _Customs(this.server);
  final _Server server;
  @override
  Future<Map<String, dynamic>?> load(String tenantId) async =>
      _json(server.settings[customCategoriesSettingKey]);
  @override
  Future<void> save(String t, String? u, Map<String, dynamic> value) async =>
      server.settings[customCategoriesSettingKey] = value;
}

class _Subs implements CustomSubcategoriesGateway {
  _Subs(this.server);
  final _Server server;
  @override
  Future<Map<String, dynamic>?> load(String tenantId) async =>
      _json(server.settings[customSubcategoriesSettingKey]);
  @override
  Future<void> save(String t, String? u, Map<String, dynamic> value) async =>
      server.settings[customSubcategoriesSettingKey] = value;
}

class _Buckets implements CategoryBucketsGateway {
  _Buckets(this.server);
  final _Server server;
  @override
  Future<Map<String, String>> load(String tenantId) async =>
      parseCategoryBuckets(server.settings[categoryBucketsSettingKey]);
  @override
  Future<void> save(String t, String? u, Map<String, String> value) async =>
      server.settings[categoryBucketsSettingKey] = value;
}

class _SubBuckets implements SubcategoryBucketsGateway {
  _SubBuckets(this.server);
  final _Server server;
  @override
  Future<SubcategoryBucketMap> load(String tenantId) async =>
      parseSubcategoryBuckets(server.settings[subcategoryBucketsSettingKey]);
  @override
  Future<void> save(String t, String? u, SubcategoryBucketMap value) async =>
      server.settings[subcategoryBucketsSettingKey] = value;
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

_Server _server() => _Server(
  {
    customCategoriesSettingKey: {
      'income': {
        'active': ['Tuition'],
        'passive': ['Farm'],
      },
      'expense': ['Home people', 'Pets'],
      'later': 'kept',
    },
    customSubcategoriesSettingKey: {
      'Home people': ['Amma'],
      'Travel & Transport': ['Auto'],
    },
    categoryBucketsSettingKey: {'Home people': 'Giving'},
    hiddenCategoriesKey: {
      'income': ['Rental'],
      'expense': ['Entertainment & Leisure'],
    },
  },
  [
    ('expense', 'Home people'),
    ('expense', 'Home people'),
    ('income', 'Home people'),
    ('expense', 'Rent'),
  ],
);

List<Override> _overrides(
  _Server server, {
  WorkspaceRole role = WorkspaceRole.owner,
  bool online = true,
  bool allSent = true,
}) => [
  currentRoleProvider.overrideWithValue(role),
  currentTenantIdProvider.overrideWithValue('t1'),
  currentUserIdProvider.overrideWithValue('u1'),
  isOnlineProvider.overrideWithValue(online),
  kvCacheStoreProvider.overrideWithValue(_Kv()),
  categorySettingsGatewayProvider.overrideWithValue(_Settings(server)),
  customCategoriesGatewayProvider.overrideWithValue(_Customs(server)),
  customSubcategoriesGatewayProvider.overrideWithValue(_Subs(server)),
  categoryBucketsGatewayProvider.overrideWithValue(_Buckets(server)),
  subcategoryBucketsGatewayProvider.overrideWithValue(_SubBuckets(server)),
  sendWaitingEntriesProvider.overrideWithValue(() async => allSent),
  fetchChangedEntriesProvider.overrideWithValue(() async {}),
  recurringItemsProvider.overrideWith((ref) async => const []),
  budgetSpendRowsProvider.overrideWith((ref) async => const []),
];

ProviderContainer _container(
  _Server server, {
  bool online = true,
  bool allSent = true,
}) {
  final c = ProviderContainer(
    overrides: _overrides(server, online: online, allSent: allSent),
  );
  addTearDown(c.dispose);
  return c;
}

Future<void> _pump(
  WidgetTester tester,
  _Server server, {
  WorkspaceRole role = WorkspaceRole.owner,
}) async {
  tester.view.physicalSize = const Size(800, 4000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: _overrides(server, role: role),
      child: MaterialApp(
        theme: AppTheme.light,
        home: const CategoriesScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('lists', () {
    test('names are read and changed without losing the rest', () {
      final stored = _server().settings[customCategoriesSettingKey];
      expect(customNames(stored, CategoryKind.expense), ['Home people', 'Pets']);
      expect(customNames(stored, CategoryKind.income), ['Tuition', 'Farm']);
      expect(customNames(null, CategoryKind.income), isEmpty);

      final renamed = withCategoryRenamed(
        stored,
        CategoryKind.expense,
        'Home people',
        'Family',
      );
      expect(renamed['expense'], ['Family', 'Pets']);
      expect(renamed['later'], 'kept');
      expect(customNames(renamed, CategoryKind.income), ['Tuition', 'Farm']);
      expect(
        withIncomeAdded(null, IncomeSort.passive, 'Solar'),
        {
          'income': {
            'active': <String>[],
            'passive': ['Solar'],
          },
          'expense': <String>[],
        },
      );
    });

    test('a name cannot clash, but its own capitals can change', () {
      String? problem(String n, {String? renaming}) => categoryNameProblem(
        n,
        CategoryKind.expense,
        ['Pets'],
        renaming: renaming,
      );
      expect(problem('  '), isNotNull);
      expect(problem('x' * 41), isNotNull);
      for (final taken in ['rent', 'PETS', 'Housing & Utilities', 'Transfer']) {
        expect(problem(taken), contains('already'), reason: taken);
      }
      expect(problem('PETS', renaming: 'Pets'), isNull);
      expect(problem('Temple'), isNull);
    });

    test('hidden ones leave a picker, never Other or the current pick', () {
      expect(
        visibleCategories(
          ['Rent', 'Pets', 'Other'],
          {'Rent', 'Pets', 'Other'},
          keep: 'Pets',
        ),
        ['Pets', 'Other'],
      );
      final value = withHidden(
        _server().settings[hiddenCategoriesKey],
        CategoryKind.expense,
        'Rent',
        hide: true,
      );
      expect(value, {
        'expense': ['Entertainment & Leisure', 'Rent'],
        'income': ['Rental'],
      });
    });

    test('a hidden built-in subcategory is left out, your own never', () {
      final subs = subOptionsFor(
        'Transport',
        {
          'Travel & Transport': ['Auto'],
        },
        hidden: {
          'Travel & Transport': ['Fuel', 'Auto'],
        },
      );
      expect(subs, contains('Auto'));
      expect(subs, isNot(contains('Fuel')));
    });
  });

  group('rename', () {
    test('moves entries, budget, subcategories and hidden state', () async {
      final server = _server();
      final editor = _container(server).read(categoryEditorProvider);
      await editor.setHidden(CategoryKind.expense, 'Home people', hide: true);
      await editor.renameCategory(
        CategoryKind.expense,
        'Home people',
        ' Family ',
      );

      // Income filed under the same word is a different category.
      expect(server.entries, [
        ('expense', 'Family'),
        ('expense', 'Family'),
        ('income', 'Home people'),
        ('expense', 'Rent'),
      ]);
      expect(server.settings[categoryBucketsSettingKey], {'Family': 'Giving'});
      expect(server.settings[customSubcategoriesSettingKey], {
        'Travel & Transport': ['Auto'],
        'Family': ['Amma'],
      });
      expect(
        hiddenNames(
          server.settings[hiddenCategoriesKey],
          CategoryKind.expense,
        ),
        {'Entertainment & Leisure', 'Family'},
      );
      expect(
        customNames(
          server.settings[customCategoriesSettingKey],
          CategoryKind.expense,
        ),
        ['Family', 'Pets'],
      );
    });

    test('a connection lost half way can be finished by trying again', () async {
      final server = _server()..failOn = customCategoriesSettingKey;
      server.settings[subcategoryBucketsSettingKey] = {
        'Home people': {'Amma': 'Needs'},
        'Food & Dining': {'Snacks': 'Play'},
      };
      final editor = _container(server).read(categoryEditorProvider);
      await editor.setHidden(CategoryKind.expense, 'Home people', hide: true);
      Future<String> rename() =>
          editor.renameCategory(CategoryKind.expense, 'Home people', 'Family');

      await expectLater(rename(), throwsA(isA<NetworkFailure>()));
      expect(
        customNames(
          server.settings[customCategoriesSettingKey],
          CategoryKind.expense,
        ),
        contains('Home people'),
      );

      await rename();
      // The budget a subcategory was given comes along.
      expect(server.settings[subcategoryBucketsSettingKey], {
        'Food & Dining': {'Snacks': 'Play'},
        'Family': {'Amma': 'Needs'},
      });
      expect(
        hiddenNames(
          server.settings[hiddenCategoriesKey],
          CategoryKind.expense,
        ),
        {'Entertainment & Leisure', 'Family'},
      );
      expect(server.entries.where((e) => e.$2 == 'Family'), hasLength(2));
      expect(server.settings[categoryBucketsSettingKey], {'Family': 'Giving'});
      expect(
        customNames(
          server.settings[customCategoriesSettingKey],
          CategoryKind.expense,
        ),
        ['Family', 'Pets'],
      );
    });

    test('waits for entries still on the phone, and for a connection', () async {
      for (final c in [
        _container(_server(), allSent: false),
        _container(_server(), online: false),
      ]) {
        await expectLater(
          c
              .read(categoryEditorProvider)
              .renameCategory(CategoryKind.expense, 'Pets', 'Animals'),
          throwsA(isA<ValidationFailure>()),
        );
      }
    });

    test('refuses a name already in use and touches nothing', () async {
      final server = _server();
      await expectLater(
        _container(server)
            .read(categoryEditorProvider)
            .renameCategory(CategoryKind.expense, 'Home people', 'pets'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(server.entries.first, ('expense', 'Home people'));
    });
  });

  test('deleting keeps past entries and their budget', () async {
    final server = _server();
    await _container(server)
        .read(categoryEditorProvider)
        .deleteCategory(CategoryKind.expense, 'Home people');
    expect(
      customNames(
        server.settings[customCategoriesSettingKey],
        CategoryKind.expense,
      ),
      ['Pets'],
    );
    expect(server.entries.first, ('expense', 'Home people'));
    expect(server.settings[categoryBucketsSettingKey], {
      'Home people': 'Giving',
    });
  });

  test('a subcategory is renamed wherever it is filed', () async {
    final server = _server();
    final editor = _container(server).read(categoryEditorProvider);
    await editor.renameSub('Transport', 'Auto', 'Auto rickshaw');
    expect(
      (server.settings[customSubcategoriesSettingKey]! as Map)[
          'Travel & Transport'],
      ['Auto rickshaw'],
    );
    await expectLater(
      editor.renameSub('Transport', 'Auto rickshaw', 'fuel'),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('a renamed subcategory keeps its budget, under both words', () async {
    final server = _server();
    server.settings[subcategoryBucketsSettingKey] = {
      'Travel & Transport': {'Auto': 'Play'},
    };
    final editor = _container(server).read(categoryEditorProvider);
    await expectLater(
      editor.renameSub('Transport', 'Auto', 'fuel'),
      throwsA(isA<ValidationFailure>()),
    );
    expect(server.settings[subcategoryBucketsSettingKey], {
      'Travel & Transport': {'Auto': 'Play'},
    });
    await editor.renameSub('Transport', 'Auto', 'Auto rickshaw');
    expect(server.settings[subcategoryBucketsSettingKey], {
      'Travel & Transport': {'Auto': 'Play', 'Auto rickshaw': 'Play'},
    });
  });

  testWidgets('rename and hide from the page', (tester) async {
    final server = _server();
    await _pump(tester, server);
    expect(find.text('Counts in Giving · 1 subcategory'), findsOneWidget);

    await tester.tap(find.byKey(const Key('category-Home people')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('category-rename')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Family');
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pumpAndSettle();
    expect(find.text('Family'), findsOneWidget);
    expect(find.text('Amma'), findsOneWidget);

    await tester.tap(find.byKey(const Key('category-shown')));
    await tester.pumpAndSettle();
    expect(find.text('Hidden. Past entries still count'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.text('Hidden · Counts in Giving · 1 subcategory'),
      findsOneWidget,
    );
    expect(find.text('Home people'), findsNothing);
  });

  testWidgets('delete asks first, then returns to the list', (tester) async {
    await _pump(tester, _server());
    await tester.tap(find.byKey(const Key('category-Pets')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('category-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('category-Pets')), findsNothing);
    expect(find.byKey(const Key('category-Home people')), findsOneWidget);
  });

  testWidgets('subcategories: add, rename, delete and hide', (tester) async {
    final server = _server();
    await _pump(tester, server);
    await tester.tap(find.byKey(const Key('category-Transport')));
    await tester.pumpAndSettle();
    // A built-in category has no rename or delete.
    expect(find.byKey(const Key('category-rename')), findsNothing);
    expect(find.text('One list with Travel.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('add-sub')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Parking');
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sub-Parking')), findsOneWidget);

    await tester.tap(find.byTooltip('Change Auto'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Cab');
    await tester.tap(find.widgetWithText(FilledButton, 'Rename'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sub-Cab')), findsOneWidget);

    await tester.tap(find.byTooltip('Change Cab'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sub-Cab')), findsNothing);

    await tester.tap(find.byKey(const Key('sub-shown-Fuel')));
    await tester.pumpAndSettle();
    expect(find.text('Hidden on the phone'), findsOneWidget);
    expect(server.settings[hiddenSubcategoriesKey], {
      'Travel & Transport': ['Fuel'],
    });
  });

  testWidgets('income: the web hidden list shows, and one can be added', (
    tester,
  ) async {
    final server = _server();
    await _pump(tester, server);
    await tester.tap(find.text('Income'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('category-Tuition')), findsOneWidget);
    expect(find.text('Hidden'), findsOneWidget); // Rental

    await tester.tap(find.text('New category'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Solar');
    await tester.tap(find.byKey(const Key('new-category-sort-passive')));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('category-Solar')), findsOneWidget);
    expect(
      ((server.settings[customCategoriesSettingKey]! as Map)['income']
          as Map)['passive'],
      ['Farm', 'Solar'],
    );
  });

  testWidgets('a viewer can look but not change', (tester) async {
    await _pump(tester, _server(), role: WorkspaceRole.viewer);
    expect(find.text('New category'), findsNothing);
    expect(find.textContaining('Only the owner or an admin'), findsOneWidget);
    await tester.tap(find.byKey(const Key('category-Home people')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('category-rename')), findsNothing);
    expect(find.byKey(const Key('add-sub')), findsNothing);
    expect(
      tester.widget<Switch>(find.byKey(const Key('category-shown'))).onChanged,
      isNull,
    );
  });
}
