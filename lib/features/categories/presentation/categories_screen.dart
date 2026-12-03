import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/design.dart';
import '../../budget/data/category_buckets.dart';
import '../../budget/domain/budget_buckets.dart';
import '../../quick_add/data/custom_categories.dart';
import '../../quick_add/data/custom_subcategories.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../workspace/application/workspace_providers.dart';
import '../data/category_settings.dart';
import '../domain/category_lists.dart';
import 'category_detail_screen.dart';
import 'category_dialogs.dart';

Future<void> openCategories(BuildContext context) => Navigator.of(context).push(
  MaterialPageRoute<void>(builder: (_) => const CategoriesScreen()),
);

/// Settings → Categories: every expense and income category in one place, to
/// add, rename, hide or delete, with their subcategories one tap in. The lists
/// are the workspace's, shared with the web.
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  CategoryKind _kind = CategoryKind.expense;

  @override
  Widget build(BuildContext context) {
    final canEdit = ref.watch(currentRoleProvider)?.canWrite ?? false;
    final own = _kind == CategoryKind.expense
        ? ref.watch(customExpenseCategoriesProvider).value ?? const <String>[]
        : ref.watch(customIncomeCategoriesProvider);
    final builtIn = [
      for (final c in _kind.builtIn)
        if (!own.contains(c)) c,
    ];

    return AppPage(
      title: 'Categories',
      padBody: false,
      floatingActionButton: canEdit
          ? AddFab(
              label: 'New category',
              onPressed: () => showDialog<String>(
                context: context,
                builder: (_) => NewCategoryDialog(kind: _kind),
              ),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          AppSpacing.xs,
          AppSpacing.screenGutter,
          // Clear of the button.
          AppSpacing.huge * 2,
        ),
        children: [
          FilterPills<CategoryKind>(
            options: [
              for (final k in CategoryKind.values) FilterPill(k, k.label),
            ],
            selected: _kind,
            onSelected: (k) => setState(() => _kind = k),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Tap a category to ${canEdit ? 'change' : 'see'} it. These lists '
            'are shared by everyone in this workspace.'
            '${canEdit ? '' : ' Only the owner or an admin can change them.'}',
            style: AppTypography.body.copyWith(color: context.palette.muted),
          ),
          if (own.isNotEmpty) ...[
            const SectionTitle('Your categories'),
            for (final c in own) _CategoryRow(_kind, c),
          ],
          const SectionTitle('Built in'),
          for (final c in builtIn) _CategoryRow(_kind, c),
        ],
      ),
    );
  }
}

class _CategoryRow extends ConsumerWidget {
  const _CategoryRow(this.kind, this.name);
  final CategoryKind kind;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden =
        name != kOtherCategory &&
        ref.watch(hiddenCategoriesProvider(kind)).contains(name);
    final facts = [
      if (hidden) 'Hidden',
      if (kind == CategoryKind.expense) ...[
        'Counts in ${bucketForCategory(name, ref.watch(categoryBucketsProvider).value ?? const {})}',
        ...switch (subOptionsFor(
          name,
          ref.watch(customSubcategoriesProvider).value ?? const {},
          hidden: ref.watch(hiddenSubcategoriesProvider),
        ).length) {
          0 => const <String>[],
          1 => const ['1 subcategory'],
          final n => ['$n subcategories'],
        },
      ],
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: ListRow(
        key: Key('category-$name'),
        title: name,
        subtitle: facts.isEmpty ? null : facts.join(' · '),
        chevron: true,
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CategoryDetailScreen(kind: kind, name: name),
          ),
        ),
      ),
    );
  }
}
