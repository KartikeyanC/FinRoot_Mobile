import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../design/design.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../../budget/data/category_buckets.dart';
import '../../budget/domain/budget_buckets.dart';
import '../../budget/domain/subcategory_buckets.dart';
import '../../budget/presentation/bucket_picker_sheet.dart';
import '../../quick_add/data/custom_categories.dart';
import '../../quick_add/data/custom_subcategories.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/category_editor.dart';
import '../data/category_settings.dart';
import '../domain/category_lists.dart';
import 'category_dialogs.dart';

/// One category: whether it shows in the pickers, the budget it counts in, its
/// subcategories, and (for the workspace's own) rename and delete.
class CategoryDetailScreen extends ConsumerStatefulWidget {
  const CategoryDetailScreen({
    super.key,
    required this.kind,
    required this.name,
  });
  final CategoryKind kind;
  final String name;

  @override
  ConsumerState<CategoryDetailScreen> createState() =>
      _CategoryDetailScreenState();
}

class _CategoryDetailScreenState extends ConsumerState<CategoryDetailScreen> {
  late String _name = widget.name;

  /// One change at a time: each rewrites a whole setting, so two at once could
  /// lose one of them.
  bool _busy = false;

  CategoryEditor get _editor => ref.read(categoryEditorProvider);

  Future<bool> _run(Future<void> Function() change) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await change();
      return true;
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.message)));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _rename() async {
    final from = _name;
    final to = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (_) => NameDialog(
        title: 'Rename category',
        action: 'Rename',
        initial: from,
        helper: widget.kind == CategoryKind.expense
            ? 'Past entries and recurring items filed under "$from" change '
                  'too, for everyone. Its budget and subcategories stay.'
            : 'Past entries and recurring items filed under "$from" change '
                  'too, for everyone.',
        onSave: (v) => _editor.renameCategory(widget.kind, from, v),
      ),
    );
    if (to != null && mounted) setState(() => _name = to);
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    final ok = await confirmDelete(
      context,
      title: 'Delete "$_name"?',
      body:
          'It leaves the lists for everyone in this workspace. Past entries '
          'keep it, and your totals do not change.',
    );
    if (!ok || !mounted) return;
    if (await _run(() => _editor.deleteCategory(widget.kind, _name))) {
      navigator.pop();
    }
  }

  Future<void> _addSub(String group) => showDialog<String>(
    context: context,
    builder: (_) => NameDialog(
      title: 'New subcategory',
      action: 'Add',
      helper: 'Under $_name. Shared with your workspace.',
      onSave: (v) =>
          ref.read(customSubcategoriesProvider.notifier).add(group, v),
    ),
  );

  Future<void> _subMenu(String action, String sub) async {
    if (action == 'rename') {
      await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (_) => NameDialog(
          title: 'Rename subcategory',
          action: 'Rename',
          initial: sub,
          helper: 'Past entries keep "$sub" in their note.',
          onSave: (v) => _editor.renameSub(_name, sub, v),
        ),
      );
      return;
    }
    final ok = await confirmDelete(
      context,
      title: 'Delete "$sub"?',
      body:
          'It leaves the list for everyone in this workspace. Past entries '
          'keep it.',
    );
    if (!ok || !mounted) return;
    await _run(
      () => ref.read(customSubcategoriesProvider.notifier).remove({
        _name,
        ?groupNameForCategory(_name),
      }, sub),
    );
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final muted = AppTypography.body.copyWith(color: context.palette.muted);
    final canEdit = ref.watch(currentRoleProvider)?.canWrite ?? false;
    final own = kind == CategoryKind.expense
        ? ref.watch(customExpenseCategoriesProvider).value ?? const <String>[]
        : ref.watch(customIncomeCategoriesProvider);
    final isOwn = own.contains(_name);
    final hidden = ref.watch(hiddenCategoriesProvider(kind)).contains(_name);
    final bucket = bucketForCategory(
      _name,
      ref.watch(categoryBucketsProvider).value ?? const {},
    );

    final group = kind == CategoryKind.expense
        ? groupNameForCategory(_name)
        : null;
    final store = ref.watch(customSubcategoriesProvider).value ?? const {};
    final ownSubs = group == null
        ? const <String>[]
        : customSubsFor(_name, store);
    final ownLower = {for (final s in ownSubs) s.toLowerCase()};
    final builtInSubs = [
      for (final s in builtInSubsFor(_name))
        if (!ownLower.contains(s.toLowerCase())) s,
    ];
    final hiddenSubs =
        ref.watch(hiddenSubcategoriesProvider)[group] ?? const <String>[];
    // Transport and Travel share one list on the web, so here too.
    final sharedWith = [
      if (group != null)
        for (final c in kind.builtIn)
          if (c != _name && groupNameForCategory(c) == group) c,
    ];

    return AppPage(
      title: _name,
      padBody: false,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          AppSpacing.xs,
          AppSpacing.screenGutter,
          AppSpacing.huge,
        ),
        children: [
          if (_name == kOtherCategory)
            Text(
              'Entries with no category go here, so it always shows.',
              style: muted,
            )
          else
            ListRow(
              title: 'Show when adding an entry',
              subtitle: hidden
                  ? 'Hidden. Past entries still count'
                  : kind == CategoryKind.expense
                  ? 'Shown in Quick Log, + and Scan & pay'
                  : 'Shown in the + form',
              trailing: Semantics(
                label: 'Show $_name when adding an entry',
                child: Switch(
                  key: const Key('category-shown'),
                  value: !hidden,
                  onChanged: canEdit && !_busy
                      ? (on) => _run(
                          () => _editor.setHidden(kind, _name, hide: !on),
                        )
                      : null,
                ),
              ),
            ),
          if (kind == CategoryKind.expense) ...[
            const SizedBox(height: AppSpacing.sm),
            ListRow(
              key: const Key('category-bucket'),
              title: 'Budget',
              subtitle: 'Counts in ${bucketLabel(bucket)}',
              chevron: canEdit,
              onTap: canEdit && !_busy
                  ? () => openBucketPicker(
                      context,
                      category: _name,
                      current: bucket,
                    )
                  : null,
            ),
          ],
          if (isOwn && canEdit) ...[
            const SizedBox(height: AppSpacing.sm),
            ListRow(
              key: const Key('category-rename'),
              icon: Icons.edit_outlined,
              title: 'Rename',
              onTap: _busy ? null : _rename,
            ),
            const SizedBox(height: AppSpacing.sm),
            ListRow(
              key: const Key('category-delete'),
              icon: Icons.delete_outline_rounded,
              title: 'Delete',
              onTap: _busy ? null : _delete,
            ),
          ],
          if (!isOwn && _name != kOtherCategory) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'A built-in category can be hidden, but not renamed or deleted.',
              style: muted,
            ),
          ],
          if (group != null) ...[
            const SectionTitle('Subcategories'),
            if (sharedWith.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: Text(
                  'One list with ${sharedWith.join(' and ')}.',
                  style: muted,
                ),
              ),
            for (final s in ownSubs)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: ListRow(
                  key: Key('sub-$s'),
                  title: s,
                  subtitle: 'Added in this workspace',
                  trailing: canEdit && !_busy
                      ? RowMenu(
                          tooltip: 'Change $s',
                          onSelected: (a) => _subMenu(a, s),
                          items: const [
                            PopupMenuItem(
                              value: 'rename',
                              child: Text('Rename'),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text('Delete'),
                            ),
                          ],
                        )
                      : null,
                ),
              ),
            for (final s in builtInSubs)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: ListRow(
                  title: s,
                  subtitle: hiddenSubs.contains(s)
                      ? 'Hidden on the phone'
                      : null,
                  trailing: Semantics(
                    label: 'Show $s',
                    child: Switch(
                      key: Key('sub-shown-$s'),
                      value: !hiddenSubs.contains(s),
                      onChanged: canEdit && !_busy
                          ? (on) => _run(
                              () => _editor.setSubHidden(group, s, hide: !on),
                            )
                          : null,
                    ),
                  ),
                ),
              ),
            if (canEdit)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const Key('add-sub'),
                  onPressed: _busy ? null : () => _addSub(group),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add subcategory'),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
