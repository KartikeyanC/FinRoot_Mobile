import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../design/design.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../../privacy/income_privacy.dart' show kIncomeMask;
import '../../privacy/investment_privacy.dart';
import '../application/net_worth_editor_controller.dart';
import '../domain/net_worth.dart';
import '../domain/net_worth_shares.dart';
import 'entry_value_history.dart';

/// Add or edit a manual net-worth item. Editing also shows its value over
/// time (R6). [readOnly] (a viewer) shows the item and its history without
/// changing anything.
Future<void> openNetWorthEntryForm(
  BuildContext context, {
  NetWorthEntry? editing,
  String kind = 'asset',
  bool readOnly = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => readOnly && editing != null
        ? _EntryViewSheet(entry: editing)
        : _EntryFormSheet(editing: editing, initialKind: kind),
  );
}

class _EntryFormSheet extends ConsumerStatefulWidget {
  const _EntryFormSheet({this.editing, required this.initialKind});
  final NetWorthEntry? editing;
  final String initialKind;

  @override
  ConsumerState<_EntryFormSheet> createState() => _EntryFormSheetState();
}

class _EntryFormSheetState extends ConsumerState<_EntryFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _share = TextEditingController(text: '100');
  late String _kind;
  late String _group;
  bool _busy = false;
  Failure? _error;

  bool get _isEditing => widget.editing != null;

  List<({String id, String label})> get _groups =>
      _kind == 'asset' ? kAssetGroups : kLiabilityGroups;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _kind = e?.kind ?? widget.initialKind;
    _group = e?.group ?? _groups.first.id;
    if (e != null) {
      _name.text = e.name;
      _amount.text = e.amount.amount.toString();
      _share.text = shareLabel(e.share);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _share.dispose();
    super.dispose();
  }

  void _setKind(String kind) {
    setState(() {
      _kind = kind;
      _group = _groups.first.id;
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final draft = NetWorthDraft(
      kind: _kind,
      group: _group,
      name: _name.text,
      amount: Money.tryParse(_amount.text)!,
      ownershipPct: parseShare(_share.text),
    );

    setState(() => _busy = true);
    try {
      final c = ref.read(netWorthEditorControllerProvider);
      final saved = _isEditing
          ? await c.update(widget.editing!.id, draft)
          : await c.add(draft);
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            saved == NetWorthSaved.savedAtFullShare
                ? kShareNeedsUpdate
                : _isEditing
                ? 'Item updated'
                : 'Item added',
          ),
        ),
      );
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = f;
      });
    }
  }

  /// "Net worth counts ₹X, your 50% of ₹Y." while the share is a part.
  String? get _shareHint {
    final amount = Money.tryParse(_amount.text);
    final share = parseShare(_share.text);
    if (amount == null || !amount.isPositive || share == null) return null;
    if (share <= Decimal.zero || share >= kFullShare) return null;
    return 'Net worth counts ${countedAmount(amount, share).format()}, '
        'your ${shareLabel(share)}% of ${amount.format()}.';
  }

  @override
  Widget build(BuildContext context) {
    final hint = _shareHint;
    return SheetFrame(
      formKey: _formKey,
      title: _isEditing ? 'Edit item' : 'Add to net worth',
      primaryLabel: _isEditing ? 'Save changes' : 'Add item',
      onPrimary: _submit,
      busy: _busy,
      error: _error?.message,
      children: [
        if (!_isEditing)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'asset', label: Text('Asset')),
                ButtonSegment(value: 'liability', label: Text('Liability')),
              ],
              selected: {_kind},
              onSelectionChanged: _busy ? null : (s) => _setKind(s.first),
            ),
          ),
        LabeledField(
          label: 'Group',
          child: DropdownButtonFormField<String>(
            initialValue: _group,
            isExpanded: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.folder_open_outlined),
            ),
            items: [
              for (final g in _groups)
                DropdownMenuItem(value: g.id, child: Text(g.label)),
            ],
            onChanged: (v) => setState(() => _group = v ?? _group),
          ),
        ),
        LabeledField(
          label: 'Name',
          child: TextFormField(
            controller: _name,
            autofocus: !_isEditing,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              hintText: 'HDFC savings, Car loan…',
              prefixIcon: Icon(Icons.label_outline),
            ),
            validator: NetWorthValidators.name,
          ),
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 3,
              child: LabeledField(
                label: _kind == 'liability' ? 'Amount owed' : 'Value',
                child: TextFormField(
                  key: const Key('nw-amount'),
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    hintText: '0',
                    prefixIcon: Icon(Icons.currency_rupee_outlined),
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: NetWorthValidators.amount,
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              flex: 2,
              child: LabeledField(
                label: 'Your share (%)',
                child: TextFormField(
                  key: const Key('nw-share'),
                  controller: _share,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(hintText: '100'),
                  onChanged: (_) => setState(() {}),
                  validator: NetWorthValidators.share,
                ),
              ),
            ),
          ],
        ),
        if (hint != null)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Text(
              hint,
              style: AppTypography.label.copyWith(
                color: context.palette.muted,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        if (_isEditing)
          EntryValueHistory(entryId: widget.editing!.id, writable: true),
      ],
    );
  }
}

/// A manual item for someone who can only look: its value, your share and
/// its history.
class _EntryViewSheet extends ConsumerWidget {
  const _EntryViewSheet({required this.entry});
  final NetWorthEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final m = amountMask(ref, mask: kIncomeMask);
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: AppTypography.body.copyWith(color: palette.muted),
            ),
          ),
          Text(
            value,
            style: AppTypography.bodyStrong.copyWith(color: palette.ink),
          ),
        ],
      ),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.xl,
        AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            entry.name,
            style: AppTypography.title.copyWith(color: palette.ink),
          ),
          Text(
            groupLabel(entry.group),
            style: AppTypography.body.copyWith(color: palette.muted),
          ),
          const SizedBox(height: AppSpacing.lg),
          line(
            entry.isAsset ? 'Value' : 'Amount owed',
            m(entry.amount.format()),
          ),
          if (entry.partlyOwned) ...[
            line('Your share', '${shareLabel(entry.share)}%'),
            line('Counted in net worth', m(entry.counted.format())),
          ],
          EntryValueHistory(entryId: entry.id, writable: false),
          const SizedBox(height: AppSpacing.lg),
          OutlinedButton(
            onPressed: () => Navigator.of(context).maybePop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }
}
