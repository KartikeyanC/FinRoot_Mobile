import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/providers/providers.dart';
import '../../../design/design.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/recurring_providers.dart';
import '../data/pay_window_gateway.dart';
import '../domain/pay_window.dart';

/// Settings → Recurring payments: how many days before its due date a
/// recurring item's Mark paid / Mark received opens. One rule for the whole
/// workspace (phone and web), so only an owner or admin may change it — the
/// same rule `tenant_settings` enforces on the server.
class RecurringPayWindowRow extends ConsumerWidget {
  const RecurringPayWindowRow({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final window =
        ref.watch(recurringPayWindowProvider).value ??
        RecurringPayWindow.defaults;
    final canEdit = ref.watch(currentRoleProvider)?.canWrite ?? false;
    return ListRow(
      key: const Key('pay-window-row'),
      icon: Icons.event_available_outlined,
      title: 'Mark paid opens',
      subtitle: canEdit
          ? window.label
          : '${window.label} · only the owner or an admin can change this',
      chevron: canEdit,
      onTap: canEdit
          ? () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (_) => _PayWindowSheet(current: window),
            )
          : null,
    );
  }
}

class _PayWindowSheet extends ConsumerStatefulWidget {
  const _PayWindowSheet({required this.current});
  final RecurringPayWindow current;

  @override
  ConsumerState<_PayWindowSheet> createState() => _PayWindowSheetState();
}

class _PayWindowSheetState extends ConsumerState<_PayWindowSheet> {
  bool _busy = false;
  Failure? _error;

  Future<void> _pick(RecurringPayWindow next) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final tenantId = ref.read(currentTenantIdProvider);
    if (tenantId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(payWindowGatewayProvider)
          .save(tenantId, ref.read(currentUserProvider)?.id, next);
      ref.invalidate(recurringPayWindowProvider);
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text('Mark paid opens: ${next.label}')),
      );
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = f;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final current = widget.current;
    final choices = [
      for (final n in {...RecurringPayWindow.dayChoices, current.daysBefore}.toList()
        ..sort())
        RecurringPayWindow(daysBefore: n),
      RecurringPayWindow(enabled: false, daysBefore: current.daysBefore),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.sm,
        AppSpacing.xl,
        AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Mark paid opens',
            style: AppTypography.title.copyWith(color: context.palette.ink),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Once you mark a bill paid it moves on to next month. Mark paid '
            'for that next one opens only this many days before it is due, so '
            'it can’t be paid a month early by mistake. Overdue items can '
            'always be marked. Shared with everyone in this workspace.',
            style: tt.bodyMedium?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final c in choices)
                  ListTile(
                    key: Key('pay-window-${c.enabled ? c.daysBefore : 'any'}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(c.label),
                    trailing: c == current
                        ? Icon(
                            Icons.check_rounded,
                            color: context.finance.brandText,
                          )
                        : null,
                    enabled: !_busy,
                    onTap: c == current ? navigatorPop : () => _pick(c),
                  ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _error!.message,
              style: tt.bodySmall?.copyWith(color: context.finance.danger),
            ),
          ],
        ],
      ),
    );
  }

  void navigatorPop() => Navigator.of(context).pop();
}
