import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money_format.dart';
import '../../../core/providers/providers.dart';
import '../../../design/design.dart';
import '../../ask/domain/ask_chat.dart';
import '../../ask/presentation/ask_chart_view.dart';
import '../../billing/presentation/billing_screen.dart';
import '../../plans/domain/plan_limits.dart';
import '../../workspace/application/workspace_providers.dart';
import '../../workspace/domain/membership.dart';
import '../application/spaces_providers.dart';
import '../data/spaces_gateway.dart';
import '../domain/spaces.dart';

/// R8 (0.1.51), Fold parity #48: Spaces (web Spaces.tsx). Family members
/// see each other's money as totals only: net worth, spending and income
/// this month. Each person chooses what their workspace shares.
class SpacesScreen extends ConsumerStatefulWidget {
  const SpacesScreen({super.key});

  static const route = '/spaces';

  @override
  ConsumerState<SpacesScreen> createState() => _SpacesScreenState();
}

String _today() {
  final n = DateTime.now();
  return '${n.year.toString().padLeft(4, '0')}-'
      '${n.month.toString().padLeft(2, '0')}-'
      '${n.day.toString().padLeft(2, '0')}';
}

String _money(double? v) => v == null ? '—' : MoneyFormat.compact(v);

void _say(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

String _failText(Object e) =>
    e is Failure ? e.message : "That didn't work. Try again.";

class _SpacesScreenState extends ConsumerState<SpacesScreen> {
  String? _selected;

  Future<void> _create() async {
    final tenantId = ref.read(currentTenantIdProvider);
    if (tenantId == null) return;
    final name = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _NameSheet(),
    );
    if (name == null || !mounted) return;
    try {
      final id = await ref.read(spacesGatewayProvider).create(tenantId, name);
      ref.invalidate(spacesProvider);
      setState(() => _selected = id);
    } on Object catch (e) {
      if (mounted) _say(context, _failText(e));
    }
  }

  Future<void> _join() async {
    final picked = await showModalBottomSheet<(String, String)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _JoinSheet(),
    );
    if (picked == null || !mounted) return;
    try {
      final id = await ref.read(spacesGatewayProvider).join(picked.$1, picked.$2);
      ref.invalidate(spacesProvider);
      setState(() => _selected = id);
    } on Object catch (e) {
      if (mounted) _say(context, _failText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final spaces = ref.watch(spacesProvider);
    final me = ref.watch(currentUserIdProvider);
    final role = ref.watch(currentMembershipProvider)?.role;
    final limit = ref.watch(spaceLimitProvider).value ?? 0;
    final list = spaces.value ?? const <Space>[];
    final ownedByMe = list.where((s) => s.ownerId == me).length;
    final canMake =
        role == WorkspaceRole.owner && limit != 0 && limitFits(limit, ownedByMe + 1);
    final available = spaces.hasValue;

    Widget body;
    if (spaces.isLoading && !spaces.hasValue) {
      body = const LoadingView();
    } else if (spaces.hasError) {
      body = spaces.error is SpacesMissing
          ? const EmptyView(
              icon: Icons.construction_outlined,
              title: "Spaces aren't switched on yet",
              message: 'They need a server update. Everything else works as before.',
            )
          : ErrorView(
              spaces.error!,
              stackTrace: spaces.stackTrace,
              onRetry: () => ref.invalidate(spacesProvider),
            );
    } else if (list.isEmpty) {
      body = EmptyView(
        icon: Icons.diversity_3_outlined,
        title: 'No Spaces yet',
        message: canMake
            ? 'Make a Space, then send the code to your partner or parents. '
                  'They join with their own account and choose what to share.'
            : limit == 0
            ? 'Making a Space comes with a paid plan. You can still join one '
                  'with a code someone sends you, on any plan.'
            : 'Only a workspace owner can make a Space. You can join one with a code.',
        action: canMake
            ? FilledButton(onPressed: _create, child: const Text('Make a Space'))
            : limit == 0
            ? OutlinedButton(
                onPressed: () => context.push(BillingScreen.route),
                child: const Text('See plans'),
              )
            : null,
      );
    } else {
      final selected = list.firstWhere(
        (s) => s.id == _selected,
        orElse: () => list.first,
      );
      body = RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(spacesProvider);
          ref.invalidate(spaceTotalsProvider(selected.id));
          ref.invalidate(spaceShareProvider(selected.id));
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.screenGutter,
            AppSpacing.sm,
            AppSpacing.screenGutter,
            AppSpacing.huge,
          ),
          children: [
            if (list.length > 1) ...[
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.sm,
                children: [
                  for (final s in list)
                    ChoiceChip(
                      label: Text(s.name),
                      selected: s.id == selected.id,
                      onSelected: (_) => setState(() => _selected = s.id),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
            ],
            _SpaceView(
              key: ValueKey(selected.id),
              space: selected,
              mine: selected.ownerId == me,
              onGone: () => setState(() => _selected = null),
            ),
            if (role == WorkspaceRole.owner && limit > 0 && !canMake)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: Text(
                  'Your plan allows $limit Space${limit == 1 ? '' : 's'}.',
                  style: AppTypography.caption.copyWith(
                    color: context.palette.muted,
                  ),
                ),
              ),
          ],
        ),
      );
    }

    return AppPage(
      title: 'Spaces',
      subtitle: 'Family money, as totals',
      padBody: false,
      actions: [
        if (available)
          IconButton(
            tooltip: 'Join with a code',
            onPressed: _join,
            icon: const Icon(Icons.group_add_outlined),
          ),
        if (available && canMake)
          IconButton(
            tooltip: 'Make a Space',
            onPressed: _create,
            icon: const Icon(Icons.add_rounded),
          ),
      ],
      body: body,
    );
  }
}

class _SpaceView extends ConsumerWidget {
  const _SpaceView({
    super.key,
    required this.space,
    required this.mine,
    required this.onGone,
  });

  final Space space;
  final bool mine;
  final VoidCallback onGone;

  Future<void> _leave(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(mine ? 'Delete this Space?' : 'Leave this Space?'),
        content: Text(
          mine
              ? 'Delete “${space.name}” for everyone in it? Its history goes too.'
              : 'Leave “${space.name}”? Your totals stop showing there.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(mine ? 'Delete' : 'Leave'),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(spacesGatewayProvider).leave(space.id);
      ref.invalidate(spacesProvider);
      onGone();
    } on Object catch (e) {
      if (context.mounted) _say(context, _failText(e));
    }
  }

  Future<void> _remove(
    BuildContext context,
    WidgetRef ref,
    SpaceMemberTotals m,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Remove ${m.name}?'),
        content: Text('${m.name} stops seeing ${space.name}, and their totals go from it.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await ref.read(spacesGatewayProvider).remove(space.id, m.userId);
      ref.invalidate(spaceTotalsProvider(space.id));
    } on Object catch (e) {
      if (context.mounted) _say(context, _failText(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final totals = ref.watch(spaceTotalsProvider(space.id));
    final history = ref.watch(spaceHistoryProvider(space.id)).value ?? const [];
    final today = _today();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.diversity_3_outlined, color: palette.accent),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                space.name,
                style: AppTypography.section.copyWith(color: palette.ink),
              ),
            ),
            if (mine)
              TextButton.icon(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => _InviteSheet(spaceId: space.id),
                ),
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                label: const Text('Invite'),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        totals.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(AppSpacing.xxl),
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, st) => ErrorView(
            e,
            stackTrace: st,
            onRetry: () => ref.invalidate(spaceTotalsProvider(space.id)),
          ),
          data: (members) {
            final worth = sumOf(members, (m) => m.netWorth);
            final spent = sumOf(members, (m) => m.spent);
            final income = sumOf(members, (m) => m.income);
            final spentTrend = [
              for (final h in history)
                if (h.spent != null) AskPoint(monthLabel(h.month), h.spent!),
            ];
            final worthTrend = [
              for (final h in history)
                if (h.netWorth != null) AskPoint(monthLabel(h.month), h.netWorth!),
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppCard(
                  child: Column(
                    children: [
                      _Stat('Net worth together', worth),
                      const Divider(height: AppSpacing.xl),
                      _Stat('Spent this month', spent),
                      const Divider(height: AppSpacing.xl),
                      _Stat('Income this month', income),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final m in members)
                        _MemberRow(
                          member: m,
                          asOf: asOfText(m.netWorthOn, today),
                          onRemove: mine && !m.isMe
                              ? () => _remove(context, ref, m)
                              : null,
                        ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        '“—” means that person doesn\'t share it. Net worth is '
                        'from the last time they opened Net Worth.',
                        style: AppTypography.caption.copyWith(color: palette.muted),
                      ),
                    ],
                  ),
                ),
                if (spentTrend.length > 1) ...[
                  const SizedBox(height: AppSpacing.md),
                  AppCard(
                    child: AskChartView(
                      chart: AskChart(
                        kind: AskChartKind.bar,
                        title: 'Spent together, by month',
                        unit: AskChartUnit.inr,
                        points: spentTrend,
                      ),
                    ),
                  ),
                ],
                if (worthTrend.length > 1) ...[
                  const SizedBox(height: AppSpacing.md),
                  AppCard(
                    child: AskChartView(
                      chart: AskChart(
                        kind: AskChartKind.line,
                        title: 'Net worth together',
                        unit: AskChartUnit.inr,
                        points: worthTrend,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.md),
                _ShareCard(spaceId: space.id),
              ],
            );
          },
        ),
        const SizedBox(height: AppSpacing.md),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => _leave(context, ref),
            icon: const Icon(Icons.logout_outlined, size: 18),
            label: Text(mine ? 'Delete Space' : 'Leave'),
          ),
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.sum);

  final String label;
  final SpaceSum sum;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: AppTypography.caption.copyWith(color: palette.muted)),
              Text(
                '${sum.count} sharing',
                style: AppTypography.micro.copyWith(color: palette.muted),
              ),
            ],
          ),
        ),
        Text(
          _money(sum.total),
          style: AppTypography.title.copyWith(color: palette.ink),
        ),
      ],
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.member, required this.asOf, this.onRemove});

  final SpaceMemberTotals member;
  final String? asOf;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final m = member;
    final small = AppTypography.caption.copyWith(color: palette.muted);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: m.name,
                    style: AppTypography.bodyStrong.copyWith(color: palette.ink),
                    children: [
                      if (m.isMe) TextSpan(text: '  (you)', style: small),
                      if (m.isOwner)
                        TextSpan(
                          text: '  owner',
                          style: small.copyWith(color: palette.accent),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  'Net worth ${_money(m.netWorth)}${asOf == null ? '' : ' ($asOf)'}',
                  style: small,
                ),
                Text(
                  'Spent ${_money(m.spent)} · Income ${_money(m.income)}',
                  style: small,
                ),
              ],
            ),
          ),
          if (onRemove != null)
            IconButton(
              tooltip: 'Remove ${m.name}',
              onPressed: onRemove,
              icon: const Icon(Icons.person_remove_outlined),
            ),
        ],
      ),
    );
  }
}

class _ShareCard extends ConsumerStatefulWidget {
  const _ShareCard({required this.spaceId});

  final String spaceId;

  @override
  ConsumerState<_ShareCard> createState() => _ShareCardState();
}

class _ShareCardState extends ConsumerState<_ShareCard> {
  SpaceShare? _draft;
  bool _saving = false;

  Future<void> _save(SpaceShare draft) async {
    setState(() => _saving = true);
    try {
      await ref.read(spacesGatewayProvider).setShare(widget.spaceId, draft);
      ref.invalidate(spaceShareProvider(widget.spaceId));
      ref.invalidate(spaceTotalsProvider(widget.spaceId));
      if (mounted) {
        setState(() => _draft = null);
        _say(context, 'Saved');
      }
    } on Object catch (e) {
      if (mounted) _say(context, _failText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final saved = ref.watch(spaceShareProvider(widget.spaceId)).value;
    if (saved == null) return const SizedBox.shrink();
    final workspaces = ref.watch(shareableWorkspacesProvider);
    final draft = _draft ?? saved;
    final palette = context.palette;
    void set(SpaceShare s) => setState(() => _draft = s);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'What you share here',
            style: AppTypography.bodyStrong.copyWith(color: palette.ink),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Only these totals leave your workspace. Never a transaction, an '
            'account or a holding.',
            style: AppTypography.caption.copyWith(color: palette.muted),
          ),
          if (workspaces.length > 1) ...[
            const SizedBox(height: AppSpacing.md),
            _WorkspacePicker(
              workspaces: workspaces,
              value: draft.tenantId,
              onChanged: (v) => set(draft.copyWith(tenantId: v)),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Net worth'),
            value: draft.netWorth,
            onChanged: (v) => set(draft.copyWith(netWorth: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Spending this month'),
            value: draft.spending,
            onChanged: (v) => set(draft.copyWith(spending: v)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Income this month'),
            value: draft.income,
            onChanged: (v) => set(draft.copyWith(income: v)),
          ),
          FilledButton(
            onPressed: draft == saved || _saving ? null : () => _save(draft),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

class _WorkspacePicker extends StatelessWidget {
  const _WorkspacePicker({
    required this.workspaces,
    required this.value,
    required this.onChanged,
  });

  final List<Membership> workspaces;
  final String? value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final known = workspaces.any((w) => w.tenantId == value);
    return DropdownButtonFormField<String>(
      initialValue: known ? value : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'From workspace'),
      items: [
        for (final w in workspaces)
          DropdownMenuItem(value: w.tenantId, child: Text(w.name)),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    );
  }
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.screenGutter,
        AppSpacing.lg,
        AppSpacing.screenGutter,
        AppSpacing.lg + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: AppTypography.section.copyWith(color: context.palette.ink),
            ),
            const SizedBox(height: AppSpacing.md),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _NameSheet extends StatefulWidget {
  const _NameSheet();

  @override
  State<_NameSheet> createState() => _NameSheetState();
}

class _NameSheetState extends State<_NameSheet> {
  final _name = TextEditingController(text: 'Family');

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final n = _name.text.trim();
    if (n.isEmpty) return;
    Navigator.pop(context, n);
  }

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: 'Make a Space',
      children: [
        Text(
          'It shares totals from this workspace. You choose which ones after.',
          style: AppTypography.body.copyWith(color: context.palette.muted),
        ),
        const SizedBox(height: AppSpacing.md),
        TextField(
          controller: _name,
          autofocus: true,
          maxLength: 40,
          decoration: const InputDecoration(labelText: 'Name'),
          onSubmitted: (_) => _done(),
        ),
        const SizedBox(height: AppSpacing.sm),
        FilledButton(onPressed: _done, child: const Text('Make it')),
      ],
    );
  }
}

class _JoinSheet extends ConsumerStatefulWidget {
  const _JoinSheet();

  @override
  ConsumerState<_JoinSheet> createState() => _JoinSheetState();
}

class _JoinSheetState extends ConsumerState<_JoinSheet> {
  final _code = TextEditingController();
  String? _tenant;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final workspaces = ref.watch(shareableWorkspacesProvider);
    final current = ref.watch(currentTenantIdProvider);
    final tenant =
        _tenant ??
        (workspaces.any((w) => w.tenantId == current)
            ? current
            : (workspaces.isEmpty ? null : workspaces.first.tenantId));
    final code = cleanCode(_code.text);
    final ok = isCodeShape(code) && tenant != null;

    return _SheetFrame(
      title: 'Join a Space',
      children: [
        TextField(
          controller: _code,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Code',
            hintText: 'ABCD-EFGH',
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.md),
        if (workspaces.isEmpty)
          Text(
            'You need a workspace you own or manage to share from.',
            style: AppTypography.body.copyWith(color: context.palette.muted),
          )
        else if (workspaces.length > 1)
          _WorkspacePicker(
            workspaces: workspaces,
            value: tenant,
            onChanged: (v) => setState(() => _tenant = v),
          ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Nothing is shared until you switch it on.',
          style: AppTypography.caption.copyWith(color: context.palette.muted),
        ),
        const SizedBox(height: AppSpacing.md),
        FilledButton(
          onPressed: ok ? () => Navigator.pop(context, (code, tenant)) : null,
          child: const Text('Join'),
        ),
      ],
    );
  }
}

class _InviteSheet extends ConsumerStatefulWidget {
  const _InviteSheet({required this.spaceId});

  final String spaceId;

  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> {
  ({String code, DateTime? expiresAt})? _invite;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load(fresh: false);
  }

  Future<void> _load({required bool fresh}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await ref
          .read(spacesGatewayProvider)
          .invite(widget.spaceId, fresh: fresh);
      if (mounted) setState(() => _invite = r);
    } on Object catch (e) {
      if (mounted) setState(() => _error = _failText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final inv = _invite;
    final link = inv == null
        ? null
        : inviteLink(ref.watch(appConfigProvider).webAppUrl, inv.code);
    final until = inv?.expiresAt;

    return _SheetFrame(
      title: 'Invite to this Space',
      children: [
        Text(
          'Send this code. The other person joins with their own FinRoot '
          'account and picks what to share.',
          style: AppTypography.body.copyWith(color: palette.muted),
        ),
        const SizedBox(height: AppSpacing.lg),
        if (_busy && inv == null)
          const Center(child: CircularProgressIndicator())
        else if (_error != null)
          Text(
            _error!,
            style: AppTypography.body.copyWith(
              color: Theme.of(context).colorScheme.error,
            ),
          )
        else if (inv != null) ...[
          Center(
            child: SelectableText(
              showCode(inv.code),
              style: AppTypography.display.copyWith(
                color: palette.ink,
                letterSpacing: 4,
              ),
            ),
          ),
          if (until != null)
            Center(
              child: Text(
                'Works until ${until.day}/${until.month}/${until.year}',
                style: AppTypography.caption.copyWith(color: palette.muted),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
          FilledButton.icon(
            onPressed: () => SharePlus.instance.share(
              ShareParams(
                text: 'Join my FinRoot Space with code ${showCode(inv.code)}: $link',
              ),
            ),
            icon: const Icon(Icons.share_outlined),
            label: const Text('Share'),
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: inv.code));
                    if (context.mounted) _say(context, 'Code copied');
                  },
                  icon: const Icon(Icons.copy_outlined, size: 18),
                  label: const Text('Copy code'),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: TextButton(
                  onPressed: _busy ? null : () => _load(fresh: true),
                  child: const Text('New code'),
                ),
              ),
            ],
          ),
          Text(
            'A new code stops the old one working.',
            style: AppTypography.caption.copyWith(color: palette.muted),
          ),
        ],
      ],
    );
  }
}
