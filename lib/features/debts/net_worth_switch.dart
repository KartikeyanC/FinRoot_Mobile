import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/error/failure.dart';
import '../../design/design.dart';
import 'debt_editor.dart';
import 'debts.dart';

/// R6 (Fold parity #43): "Count in net worth" on a loan's card — the web
/// DebtLedger's switch. Off, the loan stays in Debts (EMIs, reminders) but
/// Net worth, Home and Freedom leave what is left on it out. Saved at once;
/// a viewer sees it but can't change it.
class CountInNetWorthSwitch extends ConsumerStatefulWidget {
  const CountInNetWorthSwitch({
    super.key,
    required this.debt,
    required this.canWrite,
  });

  final Debt debt;
  final bool canWrite;

  @override
  ConsumerState<CountInNetWorthSwitch> createState() =>
      _CountInNetWorthSwitchState();
}

class _CountInNetWorthSwitchState extends ConsumerState<CountInNetWorthSwitch> {
  /// The new value while it saves, so the switch moves at once.
  bool? _saving;

  Future<void> _set(bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = on);
    try {
      await ref
          .read(debtEditorProvider)
          .setCountInNetWorth(widget.debt, on: on);
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.message)));
    } finally {
      if (mounted) setState(() => _saving = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final on = _saving ?? widget.debt.countInNetWorth;
    return MergeSemantics(
      child: Row(
        children: [
          Icon(
            on ? Icons.balance_outlined : Icons.visibility_off_outlined,
            size: 18,
            color: palette.muted,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Count in net worth',
                  style: AppTypography.bodyStrong.copyWith(color: palette.ink),
                ),
                if (!on)
                  Text(
                    'Left out of net worth',
                    style: AppTypography.label.copyWith(
                      color: palette.muted,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
              ],
            ),
          ),
          Switch(
            key: ValueKey('debt-count-${widget.debt.id}'),
            value: on,
            onChanged: widget.canWrite && _saving == null ? _set : null,
          ),
        ],
      ),
    );
  }
}
