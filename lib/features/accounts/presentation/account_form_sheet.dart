import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../cards/application/card_settings.dart';
import '../../cards/presentation/card_form_fields.dart';
import '../application/account_editor_controller.dart';
import '../application/account_settings.dart';
import '../domain/account.dart';
import '../domain/account_draft.dart';
import 'wealth_kit.dart';

/// Opens the create / edit account sheet.
/// [type] starts a new account as that type ('credit' from the Cards
/// screen); ignored when [editing].
Future<void> openAccountForm(
  BuildContext context, {
  AccountEntity? editing,
  String? type,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _AccountFormSheet(editing: editing, type: type),
  );
}

class _AccountFormSheet extends ConsumerStatefulWidget {
  const _AccountFormSheet({this.editing, this.type});
  final AccountEntity? editing;
  final String? type;

  @override
  ConsumerState<_AccountFormSheet> createState() => _AccountFormSheetState();
}

class _AccountFormSheetState extends ConsumerState<_AccountFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _opening = TextEditingController();

  /// "Warn me below" (workspace setting `low_balance_alerts`), rupees.
  final _warnBelow = TextEditingController();
  double? _savedWarnBelow;

  /// A credit card's limit, statement day and due day (R4, #32).
  late final CardFieldsDraft _card;

  late String _type;
  DateTime? _openingDate;
  bool _dateTouched = false;
  bool _busy = false;
  Failure? _error;

  bool get _isEditing => widget.editing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    _type = e?.type ?? widget.type ?? 'bank';
    _card = CardFieldsDraft(
      details: e == null ? null : ref.read(cardDetailsProvider)[e.id],
      due: e == null ? null : ref.read(cardDuesProvider)[e.id],
    );
    if (e != null) {
      _name.text = e.name;
      if (e.openingBalance != null) {
        _opening.text = e.openingBalance!.amount.toString();
      }
      _loadOpeningDate(e.id);
      _savedWarnBelow = ref.read(lowBalanceAlertsProvider)[e.id];
      if (_savedWarnBelow != null) _warnBelow.text = _plain(_savedWarnBelow!);
    } else {
      final now = DateTime.now();
      _openingDate = DateTime(now.year, now.month, now.day);
    }
  }

  Future<void> _loadOpeningDate(String id) async {
    try {
      final d = await ref.read(accountEditorControllerProvider).openingDate(id);
      if (!mounted || _dateTouched || d == null) return;
      setState(() => _openingDate = d);
    } on Object {
      // Best effort: the picker stays empty and an edit leaves the date alone.
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    _warnBelow.dispose();
    _card.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final draft = AccountDraft(
      name: _name.text,
      type: _type,
      openingBalance: Money.tryParse(_opening.text),
      openingDate: _openingDate,
    );

    setState(() => _busy = true);
    try {
      final controller = ref.read(accountEditorControllerProvider);
      final String? id;
      if (_isEditing) {
        id = widget.editing!.id;
        await controller.update(id, draft);
      } else {
        id = await controller.create(draft);
      }
      // The account is saved; a failed threshold write is said, not fatal.
      var warnFailed = false;
      final warn = _type == 'credit' ? null : _warnBelowValue();
      if (id != null && warn != _savedWarnBelow) {
        try {
          await ref.read(accountSettingsWriterProvider).setLowBalance(id, warn);
        } on Failure {
          warnFailed = true;
        }
      }
      final cardFailed = id != null && !await _saveCard(id);
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            warnFailed
                ? 'Account saved, but "Warn me below" could not be saved.'
                : cardFailed
                ? "Account saved, but the card's limit or dates could not be "
                      'saved.'
                : (_isEditing ? 'Account updated' : 'Account added'),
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

  /// Saves the card settings that changed; a card turned into another type
  /// loses them. False when a write failed (the account itself is saved).
  Future<bool> _saveCard(String id) async {
    final writer = ref.read(cardSettingsWriterProvider);
    final isCard = _type == 'credit';
    try {
      final details = isCard ? _card.details : null;
      if (details != _card.savedDetails) {
        await writer.setCardDetails(id, details);
      }
      final due = isCard ? _card.due : null;
      if (due != _card.savedDue) await writer.setCardDue(id, due);
      return true;
    } on Failure {
      return false;
    }
  }

  /// The typed threshold; null for empty or 0 (no alert).
  double? _warnBelowValue() {
    final n = Money.tryParse(_warnBelow.text)?.amount.toDouble();
    return n == null || n <= 0 ? null : n;
  }

  static String _plain(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  Widget build(BuildContext context) {
    return SheetFrame(
      formKey: _formKey,
      title: _isEditing ? 'Edit account' : 'Add account',
      primaryLabel: _isEditing ? 'Save changes' : 'Add account',
      onPrimary: _submit,
      busy: _busy,
      error: _error?.message,
      children: [
        LabeledField(
          label: 'Account name',
          child: TextFormField(
            controller: _name,
            autofocus: !_isEditing,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              hintText: 'Account name',
              prefixIcon: Icon(Icons.account_balance_outlined),
            ),
            validator: AccountValidators.name,
          ),
        ),
        LabeledField(
          label: 'Type',
          child: DropdownButtonFormField<String>(
            initialValue: _type,
            isExpanded: true,
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.category_outlined),
            ),
            items: [
              for (final type in kAccountTypes)
                DropdownMenuItem(
                  value: type,
                  child: Text(accountTypeLabel(type)),
                ),
            ],
            onChanged: (v) => setState(() => _type = v ?? _type),
          ),
        ),
        LabeledField(
          label: 'Opening balance (optional)',
          child: TextFormField(
            controller: _opening,
            keyboardType: const TextInputType.numberWithOptions(
              decimal: true,
              signed: true,
            ),
            decoration: const InputDecoration(
              hintText: '0',
              prefixIcon: Icon(Icons.currency_rupee_outlined),
            ),
            validator: AccountValidators.openingBalance,
          ),
        ),
        if (_type != 'credit')
          LabeledField(
            label: 'Warn me below (optional)',
            child: TextFormField(
              key: const ValueKey('account-warn-below'),
              controller: _warnBelow,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                hintText: 'e.g. 5000',
                prefixIcon: Icon(Icons.currency_rupee_outlined),
                helperText:
                    'An alert when the balance drops under this. Leave '
                    'empty for none.',
                helperMaxLines: 2,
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
        if (_type == 'credit')
          CardFormFields(
            draft: _card,
            enabled: !_busy,
            onChanged: () => setState(() {}),
          ),
        DatePickField(
          key: const ValueKey('account-opening-date'),
          label: 'Opening date',
          value: _openingDate,
          firstDate: DateTime(1970),
          lastDate: DateTime.now(),
          helper: 'The day the opening balance is as of.',
          enabled: !_busy,
          onChanged: (d) => setState(() {
            _dateTouched = true;
            _openingDate = d;
          }),
        ),
      ],
    );
  }
}
