import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../design/design.dart';
import '../../cards/application/card_settings.dart';
import '../../cards/domain/card_cycle.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/account.dart';
import '../domain/account_closed.dart';

/// "Mark closed" / "Reopen" on an account (R4, #34). Closing leaves the
/// account out of the pickers for new entries; its history stays and its
/// balance still counts (account_closed.dart).
class AccountClosedSection extends ConsumerStatefulWidget {
  const AccountClosedSection({
    super.key,
    required this.account,
    required this.balance,
  });

  final AccountEntity account;

  /// Live balance in rupees.
  final double balance;

  @override
  ConsumerState<AccountClosedSection> createState() =>
      _AccountClosedSectionState();
}

class _AccountClosedSectionState extends ConsumerState<AccountClosedSection> {
  bool _busy = false;

  Future<void> _set(String? day) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await ref
          .read(cardSettingsWriterProvider)
          .setClosed(widget.account.id, day);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            day == null
                ? '${widget.account.name} is open again'
                : '${widget.account.name} marked closed. Its history is kept.',
          ),
        ),
      );
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    final warning = closingWarning(widget.account.type, widget.balance);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Mark ${widget.account.name} closed?'),
        content: Text(
          warning ??
              'It leaves the pickers for new entries. Its transactions stay, '
                  'and you can reopen it any time.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('account-close-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(warning == null ? 'Mark closed' : 'Close anyway'),
          ),
        ],
      ),
    );
    if (ok == true) await _set(localDay(DateTime.now()));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final closedOn = ref.watch(closedAccountsProvider)[widget.account.id];
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? true;
    final isCard = widget.account.type == 'credit';
    return AppCard(
      key: const ValueKey('account-closed'),
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            closedOn != null
                ? 'Closed on ${shortDay(closedOn)} ${closedOn.substring(0, 4)}. '
                      "It's left out of the pickers; its history stays."
                : isCard
                ? 'Card cancelled? Mark it closed: it leaves the pickers and '
                      'the Cards page, and its history stays.'
                : 'Account shut at the bank? Mark it closed: it leaves the '
                      'pickers for new entries, and its history stays.',
            style: AppTypography.body.copyWith(color: palette.muted),
          ),
          if (canWrite) ...[
            const SizedBox(height: AppSpacing.lg),
            Align(
              alignment: Alignment.centerLeft,
              child: closedOn != null
                  ? FilledButton.tonalIcon(
                      key: const ValueKey('account-reopen'),
                      onPressed: _busy ? null : () => _set(null),
                      icon: const Icon(Icons.lock_open_outlined, size: 18),
                      label: const Text('Reopen'),
                    )
                  : OutlinedButton.icon(
                      key: const ValueKey('account-close'),
                      onPressed: _busy ? null : _close,
                      icon: const Icon(Icons.block_outlined, size: 18),
                      label: const Text('Mark closed'),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
