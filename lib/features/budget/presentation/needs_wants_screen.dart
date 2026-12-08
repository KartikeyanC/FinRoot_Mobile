import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/design.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/bucket_lists.dart';
import '../data/category_buckets.dart';
import '../data/custom_budgets.dart';
import '../data/subcategory_buckets.dart';
import '../domain/budget_buckets.dart';
import '../domain/subcategory_buckets.dart';
import 'add_to_bucket_screen.dart';
import 'bucket_picker_sheet.dart';
import 'custom_budget_dialogs.dart';
import 'needs_wants_guide_screen.dart';

Future<void> openCategoryBuckets(BuildContext context, {String? bucket}) =>
    _push(context, NeedsWantsScreen(bucket: bucket));

Future<void> _push(BuildContext context, Widget screen) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

const _listPadding = EdgeInsets.fromLTRB(
  AppSpacing.screenGutter,
  AppSpacing.xs,
  AppSpacing.screenGutter,
  // Clears the add button.
  AppSpacing.huge * 2,
);

/// Budget → What counts where: pick a jar (Needs, Wants…), see the categories
/// and subcategories in it, and add others. The same choices as the web's
/// Budget page, shared by the whole workspace.
class NeedsWantsScreen extends ConsumerStatefulWidget {
  const NeedsWantsScreen({super.key, this.bucket});

  /// The jar to open on; Needs when null.
  final String? bucket;

  @override
  ConsumerState<NeedsWantsScreen> createState() => _NeedsWantsScreenState();
}

class _NeedsWantsScreenState extends ConsumerState<NeedsWantsScreen> {
  late String _shown = widget.bucket ?? bucketsNeedsFirst().first;

  Future<void> _newBudget() async {
    final name = await showNewBudgetDialog(context, ref);
    if (name != null && mounted) setState(() => _shown = name);
  }

  Future<void> _rename(String from) async {
    final name = await showRenameBudgetDialog(context, ref, from);
    if (name != null && mounted) setState(() => _shown = name);
  }

  @override
  Widget build(BuildContext context) {
    final customs = ref.watch(customBudgetsProvider);
    final buckets = bucketsNeedsFirst(customs);
    // Someone may have deleted the jar being looked at.
    final bucket = buckets.contains(_shown) ? _shown : buckets.first;
    final choices = ref.watch(categoryBucketsProvider).value ?? const {};
    final subChoices = ref.watch(subcategoryBucketsProvider).value ?? const {};
    final lists = ref.watch(bucketListsProvider);
    final canEdit = ref.watch(currentRoleProvider)?.canWrite ?? false;
    final muted = AppTypography.body.copyWith(color: context.palette.muted);
    final names = ref.watch(budgetNamesProvider);
    final label = bucketLabel(bucket, names);

    final sections = [
      for (final s in lists.sections)
        (
          title: s.title,
          items: bucketContents(
            s.names,
            (c) => lists.subs[c] ?? const [],
            bucket,
            choices,
            subChoices,
          ),
        ),
    ].where((s) => s.items.isNotEmpty).toList();

    return AppPage(
      title: 'What counts where',
      padBody: false,
      header: FilterPills<String>(
        options: [
          for (final b in buckets) FilterPill(b, bucketLabel(b, names)),
        ],
        selected: bucket,
        onSelected: (b) => setState(() => _shown = b),
      ),
      floatingActionButton: canEdit
          ? AddFab(
              label: 'Add to $label',
              onPressed: () =>
                  _push(context, AddToBucketScreen(bucket: bucket)),
            )
          : null,
      body: ListView(
        padding: _listPadding,
        children: [
          Text(
            'What counts in $label, and nowhere else. A change applies to past '
            'entries too, and to everyone in this workspace, on the phone and '
            'the web. Spending shows once $label has an amount.'
            '${canEdit ? '' : ' Only the owner or an admin can change this.'}',
            style: muted,
          ),
          const SizedBox(height: AppSpacing.lg),
          ListRow(
            key: const Key('needs-wants-guide'),
            icon: Icons.menu_book_outlined,
            title: 'Need or want?',
            subtitle: 'What people usually put where',
            chevron: true,
            onTap: () => _push(context, const NeedsWantsGuideScreen()),
          ),
          if (canEdit)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Wrap(
                spacing: AppSpacing.sm,
                children: [
                  TextButton.icon(
                    key: const Key('new-budget'),
                    onPressed: _newBudget,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('New budget'),
                  ),
                  if (!customs.contains(bucket)) ...[
                    TextButton(
                      key: const Key('rename-budget'),
                      onPressed: () =>
                          showRenameBuiltInDialog(context, ref, bucket),
                      child: const Text('Rename'),
                    ),
                    if (names.containsKey(bucket))
                      TextButton(
                        key: const Key('reset-budget-name'),
                        onPressed: () => resetBudgetName(context, ref, bucket),
                        child: const Text('Reset name'),
                      ),
                  ],
                  if (customs.contains(bucket)) ...[
                    TextButton(
                      key: const Key('rename-budget'),
                      onPressed: () => _rename(bucket),
                      child: const Text('Rename'),
                    ),
                    TextButton(
                      key: const Key('delete-budget'),
                      onPressed: () => deleteBudget(context, ref, bucket),
                      child: const Text('Delete'),
                    ),
                  ],
                ],
              ),
            ),
          if (sections.isEmpty) ...[
            const SizedBox(height: AppSpacing.xl),
            Text('Nothing counts in $label yet.', style: muted),
          ],
          for (final s in sections) ...[
            SectionTitle(s.title),
            for (final item in s.items)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _ItemRow(
                  item: item,
                  // A category without subcategories has nothing to open.
                  onTap: item.of > 0
                      ? () => _push(
                          context,
                          CategoryBucketScreen(category: item.name),
                        )
                      : canEdit
                      ? () => openBucketPicker(
                          context,
                          category: item.name,
                          current: bucket,
                        )
                      : null,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.onTap});
  final BucketItem item;
  final VoidCallback? onTap;

  String? get _count {
    final (name: _, :whole, :subs, :of) = item;
    if (of == 0) return null;
    if (subs.isEmpty) return 'Only entries with no subcategory';
    if (!whole) return 'Only ${subs.length} of $of subcategories';
    if (subs.length < of) return '${subs.length} of $of subcategories';
    return of == 1 ? 'Its 1 subcategory too' : 'All $of subcategories';
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final count = _count;
    return AppCard(
      key: Key('bucket-for-${item.name}'),
      onTap: onTap,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.lg,
        vertical: AppSpacing.md,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: AppTypography.bodyStrong.copyWith(
                    color: palette.ink,
                    fontSize: 15,
                  ),
                ),
                if (count != null)
                  Text(
                    count,
                    style: AppTypography.label.copyWith(
                      color: palette.muted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                if (item.subs.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.xs),
                    child: Text(
                      item.subs.join(', '),
                      style: AppTypography.body.copyWith(color: palette.ink),
                    ),
                  ),
              ],
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: AppSpacing.xs),
            Icon(Icons.chevron_right_rounded, color: palette.faint),
          ],
        ],
      ),
    );
  }
}

/// One category: the jar it counts in, and the jar of each subcategory.
class CategoryBucketScreen extends ConsumerWidget {
  const CategoryBucketScreen({super.key, required this.category});
  final String category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices = ref.watch(categoryBucketsProvider).value ?? const {};
    final own =
        ref.watch(subcategoryBucketsProvider).value?[subGroupFor(category)] ??
        const <String, String>{};
    final lists = ref.watch(bucketListsProvider);
    final canEdit = ref.watch(currentRoleProvider)?.canWrite ?? false;
    final bucket = bucketForCategory(category, choices);
    final muted = AppTypography.body.copyWith(color: context.palette.muted);
    final group = groupNameForCategory(category);
    final sharedWith = [
      for (final s in lists.sections)
        for (final c in s.names)
          if (c != category &&
              group != null &&
              groupNameForCategory(c) == group)
            c,
    ];

    return AppPage(
      title: category,
      padBody: false,
      body: ListView(
        padding: _listPadding,
        children: [
          ListRow(
            key: const Key('whole-category-bucket'),
            title: 'The whole category',
            subtitle: 'Counts in ${ref.bucketName(bucket)}',
            chevron: canEdit,
            onTap: canEdit
                ? () => openBucketPicker(
                    context,
                    category: category,
                    current: bucket,
                  )
                : null,
          ),
          const SectionTitle('Subcategories'),
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Text(
              'Each one counts with $category until it gets a budget of its '
              'own.'
              '${sharedWith.isEmpty ? '' : ' One list with ${sharedWith.join(', ')}: a budget set here holds there too.'}',
              style: muted,
            ),
          ),
          for (final s in lists.subs[category] ?? const <String>[])
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: ListRow(
                key: Key('sub-bucket-$s'),
                title: s,
                subtitle: own[s] == null
                    ? 'Same as $category'
                    : 'Counts in ${ref.bucketName(own[s]!)}',
                chevron: canEdit,
                onTap: canEdit
                    ? () => openSubBucketPicker(
                        context,
                        category: category,
                        categoryBucket: bucket,
                        sub: s,
                        own: own[s],
                      )
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}
