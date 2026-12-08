import 'package:flutter/material.dart';

import '../../../core/money/money.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../domain/card_cycle.dart';

/// What the account form holds for a credit card (R4, #32): its limit,
/// statement day and bill due day. Saved as the workspace settings
/// `card_details` and `card_due_days`, the same ones the web edits.
class CardFieldsDraft {
  CardFieldsDraft({CardDetails? details, CardDue? due})
    : savedDetails = details,
      savedDue = due,
      statementDay = details?.statementDay,
      dueDay = due?.day,
      dueLead = due?.lead ?? '3d',
      limit = TextEditingController(
        text: details?.limit == null ? '' : _plain(details!.limit!),
      );

  final CardDetails? savedDetails;
  final CardDue? savedDue;
  final TextEditingController limit;
  int? statementDay;
  int? dueDay;
  String dueLead;

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  double? get limitValue {
    final n = Money.tryParse(limit.text)?.amount.toDouble();
    return n == null || n <= 0 ? null : n;
  }

  CardDetails? get details {
    final d = CardDetails(limit: limitValue, statementDay: statementDay);
    return d.isEmpty ? null : d;
  }

  CardDue? get due => dueDay == null ? null : CardDue(day: dueDay!, lead: dueLead);

  bool get detailsChanged => details != savedDetails;
  bool get dueChanged => due != savedDue;

  void dispose() => limit.dispose();
}

/// The three card fields in the account form.
class CardFormFields extends StatelessWidget {
  const CardFormFields({
    super.key,
    required this.draft,
    required this.onChanged,
    this.enabled = true,
  });

  final CardFieldsDraft draft;
  final VoidCallback onChanged;
  final bool enabled;

  static final _days = [for (var d = 1; d <= 31; d++) d];

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LabeledField(
          label: 'Credit limit (optional)',
          child: TextFormField(
            key: const ValueKey('card-limit'),
            controller: draft.limit,
            enabled: enabled,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
              hintText: 'e.g. 100000',
              prefixIcon: Icon(Icons.currency_rupee_outlined),
            ),
            validator: (v) {
              final t = (v ?? '').trim();
              if (t.isEmpty) return null;
              final n = Money.tryParse(t);
              if (n == null || n.isNegative) return 'Enter an amount';
              return null;
            },
          ),
        ),
        LabeledField(
          label: 'Statement day',
          child: DropdownButtonFormField<int?>(
            key: const ValueKey('card-statement-day'),
            initialValue: draft.statementDay,
            isExpanded: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.receipt_long_outlined),
              helperText:
                  'The day the bank makes the statement. It splits the '
                  "card's spending into cycles.",
              helperMaxLines: 2,
            ),
            items: [
              const DropdownMenuItem<int?>(child: Text('Not set')),
              for (final d in _days)
                DropdownMenuItem<int?>(value: d, child: Text('$d of every month')),
            ],
            onChanged: enabled
                ? (v) {
                    draft.statementDay = v;
                    onChanged();
                  }
                : null,
          ),
        ),
        LabeledField(
          label: 'Payment due day',
          child: DropdownButtonFormField<int?>(
            key: const ValueKey('card-due-day'),
            initialValue: draft.dueDay,
            isExpanded: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.event_outlined),
              helperText:
                  "A day past the month's end (31 in a 30-day month) falls "
                  'on its last day.',
              helperMaxLines: 2,
            ),
            items: [
              const DropdownMenuItem<int?>(child: Text('No reminder')),
              for (final d in _days)
                DropdownMenuItem<int?>(value: d, child: Text('$d of every month')),
            ],
            onChanged: enabled
                ? (v) {
                    draft.dueDay = v;
                    onChanged();
                  }
                : null,
          ),
        ),
        if (draft.dueDay != null)
          LabeledField(
            label: 'Remind me',
            child: DropdownButtonFormField<String>(
              key: const ValueKey('card-due-lead'),
              initialValue: draft.dueLead,
              isExpanded: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.notifications_none_rounded),
              ),
              items: const [
                DropdownMenuItem(value: '3d', child: Text('3 days before')),
                DropdownMenuItem(value: '1d', child: Text('1 day before')),
                DropdownMenuItem(value: 'exact', child: Text('On the due day')),
              ],
              onChanged: enabled
                  ? (v) {
                      draft.dueLead = v ?? draft.dueLead;
                      onChanged();
                    }
                  : null,
            ),
          ),
      ],
    );
  }
}
