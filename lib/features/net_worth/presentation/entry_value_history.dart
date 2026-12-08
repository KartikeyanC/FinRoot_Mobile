import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../design/design.dart';
import '../../privacy/income_privacy.dart' show kIncomeMask;
import '../../privacy/investment_privacy.dart';
import '../application/net_worth_editor_controller.dart';
import '../application/net_worth_providers.dart';
import '../domain/net_worth_shares.dart';

final _day = DateFormat('d MMM yyyy');

/// How many values show before "Show all".
const _kFirstValues = 12;

/// R6 (Fold parity #42): what a manual item was worth over time — the web's
/// `EntryValueHistory`. Each change of its amount is recorded by the
/// database; a value from before FinRoot ("62 lakh in March 2024") can be
/// added by hand. [writable] false (a viewer) shows it read-only.
class EntryValueHistory extends ConsumerStatefulWidget {
  const EntryValueHistory({
    super.key,
    required this.entryId,
    required this.writable,
  });

  final String entryId;
  final bool writable;

  @override
  ConsumerState<EntryValueHistory> createState() => _EntryValueHistoryState();
}

class _EntryValueHistoryState extends ConsumerState<EntryValueHistory> {
  final _value = TextEditingController();
  bool _adding = false;
  bool _busy = false;
  bool _showAll = false;
  DateTime? _date;
  String? _error;

  DateTime get _today => indiaToday(DateTime.now());

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    FocusScope.of(context).unfocus();
    final today = _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? today,
      firstDate: DateTime(1970),
      lastDate: today,
      helpText: 'Value on',
    );
    if (picked != null && mounted) {
      setState(() {
        _date = picked;
        _error = null;
      });
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (!mounted) return;
      setState(() => _busy = false);
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = f.message;
      });
    }
  }

  Future<void> _add() async {
    FocusScope.of(context).unfocus();
    final problem = pastValueError(_date, _value.text, _today);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final value = Money.tryParse(_value.text)!;
    final asOf = _date!;
    await _run(() async {
      await ref
          .read(netWorthEditorControllerProvider)
          .addPastValue(widget.entryId, value: value, asOf: asOf);
      if (!mounted) return;
      _adding = false;
      _date = null;
      _value.clear();
    });
  }

  void _remove(EntryValue v) => _run(
    () => ref
        .read(netWorthEditorControllerProvider)
        .removeValue(widget.entryId, v.id),
  );

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final finance = context.finance;
    final history = ref.watch(netWorthEntryValuesProvider(widget.entryId));
    final hidden = ref.watch(amountsHiddenProvider);
    String money(Money v) => hidden ? kIncomeMask : v.format();
    final muted = AppTypography.label.copyWith(
      color: palette.muted,
      fontWeight: FontWeight.w500,
    );

    if (history.value?.missing ?? false) {
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.lg),
        child: Text(
          kValuesNeedUpdate,
          key: const Key('nw-values-missing'),
          style: muted,
        ),
      );
    }

    Widget row(({EntryValue value, Money? change}) r) {
      final v = r.value;
      final change = r.change;
      return Padding(
        key: ValueKey('nw-value-${v.id}'),
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          children: [
            Expanded(child: Text(_day.format(v.asOf), style: muted)),
            if (!hidden && change != null && !change.isZero) ...[
              Text(
                '${change.isPositive ? '+' : '−'}${change.abs.format()}',
                style: AppTypography.label.copyWith(
                  color: change.isPositive ? finance.income : finance.expense,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
            Text(
              money(v.value),
              style: AppTypography.bodyStrong.copyWith(
                color: palette.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (widget.writable)
              IconButton(
                tooltip: 'Remove the value on ${_day.format(v.asOf)}',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: palette.muted,
                ),
                onPressed: _busy ? null : () => _remove(v),
              ),
          ],
        ),
      );
    }

    return Column(
      key: const Key('nw-value-history'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(height: AppSpacing.xl, color: palette.line),
        Row(
          children: [
            Icon(Icons.history_rounded, size: 18, color: palette.muted),
            const SizedBox(width: AppSpacing.xs),
            Expanded(
              child: Text(
                'Value over time',
                style: AppTypography.bodyStrong.copyWith(color: palette.ink),
              ),
            ),
            if (widget.writable && !_adding)
              TextButton.icon(
                key: const Key('nw-value-add'),
                onPressed: _busy ? null : () => setState(() => _adding = true),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Add a past value'),
              ),
          ],
        ),
        if (_adding) ..._addRow(),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: Text(
              _error!,
              style: AppTypography.label.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.xs),
        history.when(
          loading: () => Text('Loading…', style: muted),
          error: (e, _) => Text(
            e is Failure ? e.message : 'The history could not be loaded.',
            style: muted,
          ),
          data: (d) {
            if (d.values.isEmpty) {
              return Text(
                'Each change of the amount is kept here.',
                style: muted,
              );
            }
            final rows = valuesWithChanges(d.values);
            final shown = _showAll || rows.length <= _kFirstValues
                ? rows
                : rows.sublist(0, _kFirstValues);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final r in shown) row(r),
                if (shown.length < rows.length)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setState(() => _showAll = true),
                      child: Text('Show all ${rows.length}'),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  List<Widget> _addRow() => [
    const SizedBox(height: AppSpacing.sm),
    Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            key: const Key('nw-value-date'),
            onPressed: _busy ? null : _pickDate,
            icon: const Icon(Icons.event_outlined, size: 18),
            label: Text(_date == null ? 'Pick a date' : _day.format(_date!)),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: TextField(
            key: const Key('nw-value-amount'),
            controller: _value,
            enabled: !_busy,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Value then',
              prefixIcon: Icon(Icons.currency_rupee_outlined, size: 18),
            ),
          ),
        ),
      ],
    ),
    const SizedBox(height: AppSpacing.sm),
    // The theme's buttons are full width: each takes half the row.
    Row(
      children: [
        Expanded(
          child: TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _adding = false;
                    _error = null;
                  }),
            child: const Text('Cancel'),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: FilledButton(
            key: const Key('nw-value-save'),
            onPressed: _busy ? null : _add,
            child: const Text('Add'),
          ),
        ),
      ],
    ),
  ];
}
