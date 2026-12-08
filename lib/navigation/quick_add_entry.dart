import 'package:flutter/material.dart';

import '../design/tokens/app_breakpoints.dart';
import '../features/quick_add/domain/quick_add_draft.dart';
import '../features/quick_add/presentation/quick_add_sheet.dart';
import '../features/transactions/domain/transaction.dart';

/// Opens Quick Add the right way for the current window size (M1 audit §11):
/// a bottom sheet on a phone, a centered dialog on a tablet. [kind] pre-selects
/// the Expense / Income / Transfer segment; [editing] switches it to edit mode;
/// [prefill] starts a new entry with values filled in. Completes with true
/// when the user saved; [onSaved] is told the saved transaction's id.
Future<bool?> openQuickAdd(
  BuildContext context, {
  QuickAddKind kind = QuickAddKind.expense,
  TransactionEntity? editing,
  QuickAddPrefill? prefill,
  void Function(String id)? onSaved,
}) {
  final sheet = QuickAddSheet(
    initialKind: kind,
    editing: editing,
    prefill: prefill,
    onSaved: onSaved,
  );
  final expanded = AppBreakpoints.of(context).isExpanded;
  if (expanded) {
    return showDialog<bool>(
      context: context,
      builder: (_) => Dialog(
        clipBehavior: Clip.antiAlias,
        child: SizedBox(width: 460, child: sheet),
      ),
    );
  }
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => sheet,
  );
}
