import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../design/design.dart';
import '../../../domain/constants.dart';
import '../../budget/data/category_buckets.dart';
import '../../budget/data/custom_budgets.dart';
import '../../budget/domain/budget_buckets.dart';
import '../../budget/presentation/custom_budget_dialogs.dart';
import '../../quick_add/data/custom_categories.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/category_editor.dart';
import '../domain/category_lists.dart';

/// Name a new category: an expense with the budget jar it counts in, or an
/// income with whether it is active or passive. Saved for the whole workspace
/// (the web dashboard uses it too); pops with the saved name. Shared by Quick
/// Log and Settings → Categories.
class NewCategoryDialog extends ConsumerStatefulWidget {
  const NewCategoryDialog({
    super.key,
    this.kind = CategoryKind.expense,
    this.bucket,
  });
  final CategoryKind kind;

  /// The budget jar picked to start with; null: the first one.
  final String? bucket;

  @override
  ConsumerState<NewCategoryDialog> createState() => _NewCategoryDialogState();
}

class _NewCategoryDialogState extends ConsumerState<NewCategoryDialog> {
  final _name = TextEditingController();
  late String _bucket = widget.bucket ?? kBudgetBuckets.first;
  IncomeSort _sort = IncomeSort.active;
  String? _error;
  bool _busy = false;

  bool get _isExpense => widget.kind == CategoryKind.expense;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = _isExpense
          ? await ref
                .read(customExpenseCategoriesProvider.notifier)
                .add(_name.text)
          : await ref.read(categoryEditorProvider).addIncome(_sort, _name.text);
      if (_isExpense) await _saveBucket(saved, messenger);
      if (mounted) Navigator.of(context).pop(saved);
    } on Failure catch (f) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = f.message;
        });
      }
    }
  }

  Future<void> _newBudget() async {
    final name = await showNewBudgetDialog(context, ref);
    if (name != null && mounted) setState(() => _bucket = name);
  }

  Future<void> _saveBucket(
    String saved,
    ScaffoldMessengerState? messenger,
  ) async {
    final choices = ref.read(categoryBucketsProvider).value ?? const {};
    if (bucketForCategory(saved, choices) == _bucket) return;
    try {
      await ref
          .read(categoryBucketsProvider.notifier)
          .setBucket(saved, _bucket);
    } on Failure {
      // The category itself is saved, so this is not a reason to stop.
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            '"$saved" was added, but it counts in '
            '${bucketForCategory(saved, choices)} for now. Change it in Budget.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Only an owner or admin may save workspace settings, this one included.
    final canChoose = ref.watch(currentRoleProvider)?.canWrite ?? false;
    // Loaded now, so [_saveBucket] can compare with it.
    if (canChoose && _isExpense) ref.watch(categoryBucketsProvider);
    return AlertDialog(
      title: Text(_isExpense ? 'New category' : 'New income category'),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _name,
            autofocus: true,
            textCapitalization: TextCapitalization.words,
            maxLength: 40,
            onSubmitted: (_) => _busy ? null : _add(),
            decoration: InputDecoration(
              labelText: 'Name',
              hintText: _isExpense
                  ? 'e.g. Petrol, Pets, Gifts'
                  : 'e.g. Tuition, Farm sales',
              errorText: _error,
              errorMaxLines: 3,
            ),
          ),
          if (canChoose) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _isExpense ? 'Counts in' : 'Kind of income',
              style: AppTypography.label.copyWith(color: context.palette.muted),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                if (_isExpense) ...[
                  for (final b in [
                    ...kBudgetBuckets,
                    ...ref.watch(customBudgetsProvider),
                  ])
                    ChoiceChip(
                      key: Key('new-category-bucket-$b'),
                      label: Text(ref.bucketName(b)),
                      selected: _bucket == b,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _bucket = b),
                    ),
                  ActionChip(
                    key: const Key('new-category-new-budget'),
                    avatar: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('New budget'),
                    onPressed: _busy ? null : _newBudget,
                  ),
                ] else
                  for (final s in IncomeSort.values)
                    ChoiceChip(
                      key: Key('new-category-sort-${s.name}'),
                      label: Text(s.label),
                      selected: _sort == s,
                      onSelected: _busy
                          ? null
                          : (_) => setState(() => _sort = s),
                    ),
              ],
            ),
            if (!_isExpense)
              Text(
                _sort.hint,
                style: AppTypography.label.copyWith(
                  color: context.palette.muted,
                ),
              ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _add,
          child: Text(_busy ? 'Adding…' : 'Add'),
        ),
      ],
    );
  }
}

/// Asks for one name and runs [onSave] with it; stays open with the reason
/// when that fails. Pops with the trimmed name.
class NameDialog extends StatefulWidget {
  const NameDialog({
    super.key,
    required this.title,
    required this.action,
    required this.onSave,
    this.initial = '',
    this.helper,
  });

  final String title;
  final String action;
  final String initial;
  final String? helper;
  final Future<void> Function(String name) onSave;

  @override
  State<NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<NameDialog> {
  late final _name = TextEditingController(text: widget.initial);
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(_name.text);
      if (mounted) Navigator.of(context).pop(_name.text.trim());
    } on Failure catch (f) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = f.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // A rename is several saves; leaving half way would hide the outcome.
      canPop: !_busy,
      child: AlertDialog(
        title: Text(widget.title),
        scrollable: true,
        content: TextField(
          controller: _name,
          autofocus: true,
          enabled: !_busy,
          maxLength: 40,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (_) => _busy ? null : _save(),
          decoration: InputDecoration(
            labelText: 'Name',
            helperText: widget.helper,
            helperMaxLines: 5,
            errorText: _error,
            errorMaxLines: 4,
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: _busy ? null : _save,
            child: Text(_busy ? 'Saving…' : widget.action),
          ),
        ],
      ),
    );
  }
}

/// True when the person confirms a delete.
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String body,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: AppButtonStyles.destructive,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    ) ??
    false;
