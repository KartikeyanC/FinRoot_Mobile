import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../../workspace/application/workspace_providers.dart';
import '../../workspace/domain/membership.dart';
import '../application/bank_sync_providers.dart';
import '../data/bank_sync_gateway.dart';
import '../domain/bank_sync.dart';

/// R9 (0.1.52): Bank sync through an Account Aggregator (Fold parity #1, #4,
/// #10, #11, #12, #66). The person approves each bank in their AA app; the
/// AA sends them back to `finroot://bank-sync`, which opens this screen, and
/// pending connections are checked at once.
class BankSyncScreen extends ConsumerStatefulWidget {
  const BankSyncScreen({super.key});

  static const route = '/bank-sync';

  @override
  ConsumerState<BankSyncScreen> createState() => _BankSyncScreenState();
}

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

String _failText(Object e) => switch (e) {
  AaRefused(:final message) => message,
  Failure(:final message) => message,
  _ => "That didn't work. Try again.",
};

class _BankSyncScreenState extends ConsumerState<BankSyncScreen> {
  late final AppLifecycleListener _life;
  bool _checking = false;
  bool _checkedOnOpen = false;

  @override
  void initState() {
    super.initState();
    // Coming back from the AA app (or the browser) without the deep link.
    _life = AppLifecycleListener(onResume: () => _checkPending(quiet: true));
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  /// Ask aa-connect about every connection still waiting for approval.
  Future<void> _checkPending({bool quiet = false}) async {
    if (_checking) return;
    final list = ref.read(bankConnectionsProvider).value ?? const [];
    final pending = [
      for (final c in list)
        if (c.status == AaStatus.pending) c,
    ];
    if (pending.isEmpty) {
      if (!quiet && mounted) _say(context, 'Nothing is waiting for approval.');
      return;
    }
    _checking = true;
    var changed = false;
    String? problem;
    try {
      for (final c in pending) {
        try {
          final s = await ref.read(bankSyncGatewayProvider).check(c.id);
          if (s != null && s != c.status) changed = true;
        } on Object catch (e) {
          problem = _failText(e);
        }
      }
    } finally {
      _checking = false;
    }
    if (changed) ref.invalidate(bankConnectionsProvider);
    if (!mounted || quiet && problem == null) return;
    _say(
      context,
      problem ??
          (changed
              ? 'Connected. Your first sync has started.'
              : 'Not approved yet. Approve it in your Account Aggregator app, '
                    'then try again.'),
    );
  }

  Future<void> _connect({AaConnection? replaces}) async {
    final tenantId = ref.read(currentTenantIdProvider);
    if (tenantId == null) return;
    final choice = await showModalBottomSheet<_Choice>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SettingsSheet(
        mode: replaces == null ? _SheetMode.connect : _SheetMode.reconnect,
        from: replaces,
      ),
    );
    if (choice == null || !mounted) return;
    try {
      final started = await ref
          .read(bankSyncGatewayProvider)
          .start(
            tenantId: tenantId,
            mobile: choice.mobile!,
            label: choice.label,
            trackFrom: dateWire(choice.trackFrom),
            refresh: choice.refresh,
            refreshHour: choice.hour,
            replacesId: replaces?.id,
          );
      ref.invalidate(bankConnectionsProvider);
      final opened = await launchUrl(
        Uri.parse(started.url),
        mode: LaunchMode.externalApplication,
      );
      if (!mounted) return;
      _say(
        context,
        opened
            ? 'Approve it in your Account Aggregator app, then come back here.'
            : "Couldn't open the approval page. Try again.",
      );
    } on Object catch (e) {
      if (mounted) _say(context, _failText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final available = ref.watch(bankSyncAvailableProvider);
    final role = ref.watch(currentMembershipProvider)?.role;
    final canConnect =
        role == WorkspaceRole.owner || role == WorkspaceRole.admin;
    final connections = ref.watch(bankConnectionsProvider);
    final palette = context.palette;

    // Opened from the deep link (or More): check pending ones once loaded.
    if (!_checkedOnOpen && connections.hasValue) {
      _checkedOnOpen = true;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _checkPending(quiet: true),
      );
    }

    Widget body;
    if (available.isLoading && !available.hasValue) {
      body = const LoadingView();
    } else if (available.value != true) {
      body = const EmptyView(
        icon: Icons.construction_outlined,
        title: "Bank sync isn't switched on yet",
        message: 'It needs a server update. Everything else works as before.',
      );
    } else if (connections.isLoading && !connections.hasValue) {
      body = const LoadingView();
    } else if (connections.hasError) {
      body = ErrorView(
        connections.error!,
        stackTrace: connections.stackTrace,
        onRetry: () => ref.invalidate(bankConnectionsProvider),
      );
    } else {
      final list = connections.value ?? const <AaConnection>[];
      final hasPending = list.any((c) => c.status == AaStatus.pending);
      body = RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(bankConnectionsProvider);
          ref.invalidate(bankSyncQuotaProvider);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenGutter,
            AppSpacing.sm,
            AppSpacing.screenGutter,
            AppSpacing.huge,
          ),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, size: 18, color: palette.muted),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'FinRoot never sees your bank password. You approve each '
                    'bank in your Account Aggregator app, and can stop it any '
                    'time.',
                    style: AppTypography.caption.copyWith(color: palette.muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            if (list.isEmpty)
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'No banks connected',
                      style: AppTypography.section.copyWith(color: palette.ink),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Connect a bank and its spends arrive by themselves, '
                      'daily or when you tap Sync now.',
                      style: AppTypography.body.copyWith(color: palette.muted),
                    ),
                  ],
                ),
              ),
            for (final c in list) ...[
              _ConnectionCard(
                key: ValueKey(c.id),
                connection: c,
                onReconnect: canConnect ? () => _connect(replaces: c) : null,
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            if (hasPending)
              OutlinedButton.icon(
                onPressed: _checkPending,
                icon: const Icon(Icons.verified_outlined, size: 18),
                label: const Text("I've approved it"),
              ),
            const SizedBox(height: AppSpacing.sm),
            if (canConnect)
              FilledButton.icon(
                onPressed: _connect,
                icon: const Icon(Icons.add_link_outlined, size: 18),
                label: const Text('Connect a bank'),
              )
            else
              Text(
                'Only the workspace owner or an admin can connect a bank.',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
          ],
        ),
      );
    }

    return AppPage(
      title: 'Bank sync',
      subtitle: 'Spends from your bank, by themselves',
      padBody: false,
      body: body,
    );
  }
}

class _ConnectionCard extends ConsumerWidget {
  const _ConnectionCard({
    super.key,
    required this.connection,
    required this.onReconnect,
  });

  final AaConnection connection;
  final VoidCallback? onReconnect;

  AaConnection get c => connection;

  Future<void> _sync(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(bankSyncGatewayProvider).refresh(c.id);
      ref.invalidate(bankSyncQuotaProvider);
      if (context.mounted) {
        _say(
          context,
          'Asked your bank for new data. It arrives in a few minutes.',
        );
      }
    } on Object catch (e) {
      ref.invalidate(bankSyncQuotaProvider);
      if (context.mounted) _say(context, _failText(e));
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref) async {
    final choice = await showModalBottomSheet<_Choice>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _SettingsSheet(mode: _SheetMode.edit, from: c),
    );
    if (choice == null || !context.mounted) return;
    try {
      await ref
          .read(bankSyncGatewayProvider)
          .setConnection(
            c.id,
            label: choice.label,
            trackFrom: dateWire(choice.trackFrom),
            refresh: choice.refresh,
            refreshHour: choice.hour,
          );
      ref.invalidate(bankConnectionsProvider);
      if (context.mounted) _say(context, 'Saved.');
    } on Object catch (e) {
      if (context.mounted) _say(context, _failText(e));
    }
  }

  Future<void> _disconnect(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text('Disconnect ${c.label}?'),
        content: const Text(
          'New spends stop arriving from this bank. What already arrived '
          'stays.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Disconnect'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(bankSyncGatewayProvider).disconnect(c.id);
      ref.invalidate(bankConnectionsProvider);
    } on Object catch (e) {
      if (context.mounted) _say(context, _failText(e));
    }
  }

  Future<void> _askRefund(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(bankSyncGatewayProvider).requestRefund(c.id);
      if (context.mounted) {
        _say(context, "Asked. We'll check and refund this month's charge.");
      }
    } on Object catch (e) {
      if (context.mounted) _say(context, _failText(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final finance = context.finance;
    final now = DateTime.now();
    final late = daysLate(c, now);
    final refundDays = ref.watch(syncRefundDaysProvider).value ?? 0;
    final isOwner =
        ref.watch(currentMembershipProvider)?.role == WorkspaceRole.owner;
    final quota = ref.watch(bankSyncQuotaProvider).value;
    final counts = countsText(c.lastCounts);
    final chipColor = c.status == AaStatus.active
        ? finance.success
        : c.status == AaStatus.pending
        ? finance.warning
        : finance.danger;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_balance_outlined, color: palette.accent),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.label,
                      style: AppTypography.bodyStrong.copyWith(
                        color: palette.ink,
                      ),
                    ),
                    if (c.mobileLast4.isNotEmpty)
                      Text(
                        'Mobile ending ${c.mobileLast4}',
                        style: AppTypography.caption.copyWith(
                          color: palette.muted,
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: chipColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  c.status.label,
                  style: AppTypography.micro.copyWith(color: chipColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Last synced: ${syncedAgo(c.lastSyncedAt, now)} · '
            '${refreshText(c.refresh, c.refreshHour)} · from ${c.trackFrom}',
            style: AppTypography.caption.copyWith(color: palette.muted),
          ),
          if (counts != null)
            Text(
              counts,
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
          if (late > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              lateText(late),
              style: AppTypography.caption.copyWith(color: finance.warning),
            ),
          ],
          if (c.lastError != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              c.lastError!,
              style: AppTypography.caption.copyWith(color: finance.danger),
            ),
          ],
          if (c.status == AaStatus.pending) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Waiting for you to approve it in your Account Aggregator app.',
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
          ],
          // #66: only when the plan promises it and it is late long enough.
          if (isOwner && refundDue(late, refundDays)) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              refundPromptText(late),
              style: AppTypography.body.copyWith(color: palette.ink),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => _askRefund(context, ref),
                child: const Text('Ask for this month back'),
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (c.status.canSync)
                FilledButton.tonalIcon(
                  onPressed: quota == null || quota.left
                      ? () => _sync(context, ref)
                      : null,
                  icon: const Icon(Icons.sync_rounded, size: 18),
                  label: const Text('Sync now'),
                ),
              if (c.status.canReconnect && onReconnect != null)
                OutlinedButton.icon(
                  onPressed: onReconnect,
                  icon: const Icon(Icons.link_outlined, size: 18),
                  label: const Text('Reconnect'),
                ),
              if (c.status != AaStatus.revoked)
                TextButton(
                  onPressed: () => _edit(context, ref),
                  child: const Text('Edit'),
                ),
              if (c.status != AaStatus.revoked)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  ),
                  onPressed: () => _disconnect(context, ref),
                  child: const Text('Disconnect'),
                ),
            ],
          ),
          if (c.status.canSync && quota != null)
            Text(
              quota.text,
              style: AppTypography.caption.copyWith(color: palette.muted),
            ),
          if (c.status != AaStatus.pending)
            Theme(
              data: Theme.of(context)
                  .copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text(
                  'Funds, shares and balances',
                  style: AppTypography.label.copyWith(color: palette.ink),
                ),
                children: [_Holdings(connectionId: c.id)],
              ),
            ),
        ],
      ),
    );
  }
}

class _Holdings extends ConsumerWidget {
  const _Holdings({required this.connectionId});

  final String connectionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final holdings = ref.watch(bankHoldingsProvider(connectionId));
    return holdings.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(AppSpacing.md),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Text(
        _failText(e),
        style: AppTypography.caption.copyWith(color: palette.muted),
      ),
      data: (list) => list.isEmpty
          ? Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Text(
                'Nothing shared by this bank yet.',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
            )
          : Column(
              children: [
                for (final h in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                h.name,
                                style: AppTypography.body.copyWith(
                                  color: palette.ink,
                                ),
                              ),
                              Text(
                                [
                                  holdingKindLabel(h.kind),
                                  if (h.units != null)
                                    '${_units(h.units!)} units',
                                ].join(' · '),
                                style: AppTypography.caption.copyWith(
                                  color: palette.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          h.value == null ? '—' : MoneyFormat.money(h.value!),
                          style: AppTypography.bodyStrong.copyWith(
                            color: palette.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}

String _units(double u) =>
    u == u.roundToDouble() ? u.toInt().toString() : u.toStringAsFixed(3);

enum _SheetMode { connect, reconnect, edit }

class _Choice {
  const _Choice({
    required this.mobile,
    required this.label,
    required this.trackFrom,
    required this.refresh,
    required this.hour,
  });

  /// Null when editing (the number can't change; Reconnect to use another).
  final String? mobile;
  final String label;
  final DateTime trackFrom;
  final String refresh;
  final int hour;
}

class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet({required this.mode, this.from});

  final _SheetMode mode;
  final AaConnection? from;

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  final _mobile = TextEditingController();
  late final TextEditingController _label;
  late DateTime _trackFrom;
  late String _refresh;
  late int _hour;
  String? _mobileError;

  bool get _askMobile => widget.mode != _SheetMode.edit;

  @override
  void initState() {
    super.initState();
    final from = widget.from;
    final now = DateTime.now();
    _label = TextEditingController(text: from?.label ?? '');
    final parsed = from == null ? null : DateTime.tryParse(from.trackFrom);
    _trackFrom = parsed != null && trackFromOk(parsed, now)
        ? parsed
        : defaultTrackFrom(now);
    _refresh = from?.refresh ?? 'daily';
    _hour = from?.refreshHour ?? 7;
  }

  @override
  void dispose() {
    _mobile.dispose();
    _label.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _trackFrom,
      firstDate: earliestTrackFrom(now),
      lastDate: istToday(now),
      helpText: 'Track spends from',
    );
    if (picked != null) setState(() => _trackFrom = picked);
  }

  void _done() {
    String? mobile;
    if (_askMobile) {
      final err = mobileError(_mobile.text);
      if (err != null) {
        setState(() => _mobileError = err);
        return;
      }
      mobile = cleanMobile(_mobile.text);
    }
    final label = _label.text.trim();
    Navigator.pop(
      context,
      _Choice(
        mobile: mobile,
        label: label.isEmpty ? 'Bank' : label,
        trackFrom: _trackFrom,
        refresh: _refresh,
        hour: _hour,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final title = switch (widget.mode) {
      _SheetMode.connect => 'Connect a bank',
      _SheetMode.reconnect => 'Reconnect ${widget.from?.label ?? 'bank'}',
      _SheetMode.edit => 'Edit ${widget.from?.label ?? 'bank'}',
    };
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.screenGutter,
        AppSpacing.lg,
        AppSpacing.screenGutter,
        AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                title,
                style: AppTypography.section.copyWith(color: palette.ink),
              ),
              const SizedBox(height: AppSpacing.md),
              if (_askMobile) ...[
                TextField(
                  controller: _mobile,
                  autofocus: true,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9+ ]')),
                    LengthLimitingTextInputFormatter(16),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Mobile number',
                    helperText:
                        'The number this bank account uses. It can be '
                        'different for each bank.',
                    helperMaxLines: 2,
                    errorText: _mobileError,
                  ),
                  onChanged: (_) {
                    if (_mobileError != null) {
                      setState(() => _mobileError = null);
                    }
                  },
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              TextField(
                controller: _label,
                maxLength: 60,
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'HDFC savings',
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Track spends from'),
                subtitle: Text(dateWire(_trackFrom)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _pickDate,
              ),
              const SizedBox(height: AppSpacing.xs),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'daily', label: Text('Every day')),
                  ButtonSegment(
                    value: 'manual',
                    label: Text('Only when I ask'),
                  ),
                ],
                selected: {_refresh},
                onSelectionChanged: (s) => setState(() => _refresh = s.first),
              ),
              if (_refresh == 'daily') ...[
                const SizedBox(height: AppSpacing.sm),
                DropdownButtonFormField<int>(
                  initialValue: _hour,
                  decoration: const InputDecoration(
                    labelText: 'At (India time)',
                  ),
                  items: [
                    for (var h = 0; h < 24; h++)
                      DropdownMenuItem(value: h, child: Text(hourText(h))),
                  ],
                  onChanged: (h) => setState(() => _hour = h ?? _hour),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              if (_askMobile)
                Text(
                  'Next you approve it in your Account Aggregator app. '
                  'FinRoot never sees your bank password.',
                  style: AppTypography.caption.copyWith(color: palette.muted),
                ),
              if (widget.mode == _SheetMode.edit)
                Text(
                  'A later start date only affects future syncs. To use '
                  'another mobile number, reconnect.',
                  style: AppTypography.caption.copyWith(color: palette.muted),
                ),
              const SizedBox(height: AppSpacing.sm),
              FilledButton(
                onPressed: _done,
                child: Text(_askMobile ? 'Continue to approve' : 'Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
