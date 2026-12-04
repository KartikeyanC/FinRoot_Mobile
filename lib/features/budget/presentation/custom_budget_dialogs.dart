import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../categories/presentation/category_dialogs.dart';
import '../application/custom_budget_editor.dart';
import '../data/custom_budgets.dart';
import '../domain/budget_names.dart';

/// Names a new budget; the saved name, or null when it was left.
Future<String?> showNewBudgetDialog(BuildContext context, WidgetRef ref) {
  final editor = ref.read(customBudgetEditorProvider);
  return showDialog<String>(
    context: context,
    builder: (_) => NameDialog(
      title: 'New budget',
      action: 'Add',
      helper:
          'It joins Needs, Wants and the rest, here and on the web. Set its '
          'amount on the Budget page to see its spending.',
      onSave: editor.add,
    ),
  );
}

/// Renames one of the workspace's own budgets; the new name, or null.
Future<String?> showRenameBudgetDialog(
  BuildContext context,
  WidgetRef ref,
  String name,
) {
  final editor = ref.read(customBudgetEditorProvider);
  return showDialog<String>(
    context: context,
    builder: (_) => NameDialog(
      title: 'Rename budget',
      action: 'Save',
      initial: name,
      helper:
          'Its categories and saved amounts, past months too, move to the new '
          'name.',
      onSave: (to) => editor.rename(name, to),
    ),
  );
}

/// Renames a built-in budget (Needs, Wants…): only the name shown changes.
/// The name now shown, or null when it was left.
Future<String?> showRenameBuiltInDialog(
  BuildContext context,
  WidgetRef ref,
  String bucket,
) {
  final editor = ref.read(customBudgetEditorProvider);
  final shown = budgetLabel(bucket, ref.read(budgetNamesProvider));
  return showDialog<String>(
    context: context,
    builder: (_) => NameDialog(
      title: 'Rename $shown',
      action: 'Save',
      initial: shown,
      helper:
          'Only the name changes, here and on the web. What counts in it and '
          'its amounts stay as they are. Type '
          '${bucket == 'Play' ? 'Wants' : bucket} to go back to the usual name.',
      onSave: (to) => editor.renameBuiltIn(bucket, to),
    ),
  );
}

/// Puts a built-in budget's usual name back.
Future<void> resetBudgetName(
  BuildContext context,
  WidgetRef ref,
  String bucket,
) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final name = await ref
        .read(customBudgetEditorProvider)
        .renameBuiltIn(bucket, null);
    messenger.showSnackBar(SnackBar(content: Text('Called “$name” again')));
  } on Failure catch (f) {
    messenger.showSnackBar(SnackBar(content: Text(f.message)));
  }
}

/// Asks, then deletes one of the workspace's own budgets.
Future<void> deleteBudget(
  BuildContext context,
  WidgetRef ref,
  String name,
) async {
  final editor = ref.read(customBudgetEditorProvider);
  final messenger = ScaffoldMessenger.of(context);
  final ok = await confirmDelete(
    context,
    title: 'Delete $name?',
    body:
        'Its categories go back to their usual budget (Needs for ones you '
        'made), and the amounts saved for $name, past months too, are deleted. '
        'This cannot be undone. Your transactions are not touched.',
  );
  if (!ok) return;
  try {
    await editor.delete(name);
    messenger.showSnackBar(SnackBar(content: Text('Deleted “$name”')));
  } on Failure catch (f) {
    messenger.showSnackBar(SnackBar(content: Text(f.message)));
  }
}
