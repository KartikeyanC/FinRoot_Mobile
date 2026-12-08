import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../core/widgets/date_time_field.dart';
import '../../../design/design.dart';
import '../../../domain/constants.dart';
import '../../accounts/application/account_editor_controller.dart';
import '../../accounts/application/accounts_providers.dart';
import '../../accounts/domain/account.dart';
import '../../accounts/domain/account_closed.dart';
import '../../accounts/domain/account_draft.dart';
import '../../budget/data/category_buckets.dart';
import '../../budget/data/custom_budgets.dart';
import '../../budget/data/subcategory_buckets.dart';
import '../../budget/domain/budget_buckets.dart';
import '../../budget/domain/subcategory_buckets.dart';
import '../../budget/presentation/bucket_picker_sheet.dart';
import '../../cards/application/card_settings.dart';
import '../../categories/data/category_settings.dart';
import '../../categories/domain/category_lists.dart';
import '../../merchants/application/merchant_providers.dart';
import '../../merchants/domain/merchant_engine.dart';
import '../../merchants/domain/phone_categories.dart';
import '../../merchants/presentation/learn_rule_prompt.dart';
import '../../split/presentation/split_with_friends_screen.dart';
import '../../transactions/domain/transaction.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/quick_add_controller.dart';
import '../data/custom_categories.dart';
import '../data/custom_subcategories.dart';
import '../domain/atm_withdrawal.dart';
import '../domain/expense_subcategories.dart';
import '../domain/quick_add_draft.dart';
import 'widgets/amount_input_field.dart';

/// Quick Add (brief §7) — amount-first Expense / Income / Transfer capture, and
/// (M8) the edit form for an existing transaction.
///
/// Save writes locally only (cache + outbox in one transaction, M5). The sheet
/// closes immediately; a new row shows on Home / the ledger with its "Pending"
/// marker and syncs when it can.
class QuickAddSheet extends ConsumerStatefulWidget {
  const QuickAddSheet({
    super.key,
    this.initialKind = QuickAddKind.expense,
    this.editing,
    this.prefill,
    this.initialAtm = false,
    this.onSaved,
  });

  final QuickAddKind initialKind;

  /// Told the saved transaction's id (R10: a bill paid through BBPS is
  /// linked to the entry that records it).
  final void Function(String id)? onSaved;

  /// Open on ATM: a transfer from a bank account into Cash. Ignored when
  /// [editing].
  final bool initialAtm;

  /// Starting values for a new entry (a detected payment). Ignored when
  /// [editing].
  final QuickAddPrefill? prefill;

  /// When set, the sheet edits this transaction instead of creating one. The
  /// kind is then fixed (expense/income/transfer have different shapes).
  final TransactionEntity? editing;

  bool get isEditing => editing != null;

  @override
  ConsumerState<QuickAddSheet> createState() => _QuickAddSheetState();
}

class _QuickAddSheetState extends ConsumerState<QuickAddSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();

  late QuickAddKind _kind;

  /// The ATM segment: a transfer whose To is a Cash account (see
  /// atm_withdrawal.dart). [_kind] is then [QuickAddKind.transfer].
  bool _atm = false;

  /// The accounts the form last offered, for [_submit].
  List<AccountEntity> _offered = const [];
  String? _category;

  /// Needs, Wants…: narrows the pickers to what counts there. Null shows all.
  String? _bucket;

  /// Optional subcategory chip (expense); saved as `Sub · note` in the
  /// description, like the web.
  String? _sub;
  final _subKey = GlobalKey();
  String? _paymentMode;
  String? _accountId;
  String? _fromAccountId;
  String? _toAccountId;
  late DateTime _occurredAt;

  bool _busy = false;
  Failure? _error;

  /// The person chose the category themselves (or it came with the entry):
  /// a suggestion never overwrites it.
  bool _picked = false;

  /// What the merchant engine proposes for the note, if anything.
  Suggestion? _suggestion;

  /// The category (and sub) on screen came from [_suggestion].
  bool _suggestedFill = false;

  @override
  void initState() {
    super.initState();
    final e = widget.editing;
    if (e != null) {
      _kind = QuickAddKind.values.byName(e.type.name);
      _amount.text = e.amount.amount.toString();
      final split = _kind == QuickAddKind.expense
          ? splitDescription(
              e.description,
              // Already loaded, usually; if not, [_rehydrateSub] follows up.
              subOptionsFor(
                e.category,
                ref.read(customSubcategoriesProvider).value ?? const {},
              ),
            )
          : (sub: null, note: e.description ?? '');
      _sub = split.sub;
      _note.text = split.note;
      _occurredAt = e.occurredAt.toLocal();
      _paymentMode = e.paymentMode;
      _category = _kind == QuickAddKind.transfer ? null : e.category;
      _picked = true;
      if (_kind == QuickAddKind.transfer) {
        _fromAccountId = e.accountId;
        _toAccountId = e.transferToAccountId;
      } else {
        _accountId = e.accountId;
      }
    } else {
      _kind = widget.initialKind;
      if (widget.initialAtm) {
        _kind = QuickAddKind.transfer;
        _atm = true;
      }
      _occurredAt = DateTime.now();
      final p = widget.prefill;
      if (p != null) {
        _amount.text = p.amount?.amount.toString() ?? '';
        _note.text = p.note ?? '';
        _paymentMode = p.paymentMode;
        _occurredAt = p.occurredAt ?? _occurredAt;
        _toAccountId = p.toAccountId;
        _category = p.category;
        _picked = p.category != null;
      }
      if (_atm && _note.text.isEmpty) _note.text = kAtmNote;
    }
    _note.addListener(_onNoteChanged);
    // A detected payment opens with a note already: suggest at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _onNoteChanged();
    });
  }

  /// The text the merchant engine reads: the payee a detected payment came
  /// with while its note is untouched, else the note.
  String get _describedAs {
    final p = widget.prefill;
    if (!widget.isEditing &&
        p?.payee != null &&
        _note.text == (p!.note ?? '')) {
      return p.payee!;
    }
    return _note.text;
  }

  Suggestion? _suggest() {
    if (_kind == QuickAddKind.transfer) return null;
    final text = _describedAs;
    if (text.trim().isEmpty) return null;
    return suggest(
      description: text,
      type: _kind.txnType,
      amount: Money.tryParse(_amount.text)?.amount.toDouble(),
      date: isoDay(_occurredAt),
      rules: ref.read(merchantRulesProvider),
      history: ref.read(merchantHistoryProvider),
    );
  }

  /// Fills an empty category from the suggestion (never one the person
  /// chose), and clears a filled one the note no longer matches.
  void _onNoteChanged() {
    final s = _suggest();
    final changed =
        s?.category != _suggestion?.category ||
        s?.subcategory != _suggestion?.subcategory ||
        s?.payee != _suggestion?.payee;
    _suggestion = s;
    // Always redraw: the "Used before" chips follow the note too.
    if (_picked) {
      setState(() {});
      return;
    }
    if (s == null) {
      if (_suggestedFill) {
        setState(() {
          _category = null;
          _sub = null;
          _suggestedFill = false;
        });
      } else {
        setState(() {});
      }
      return;
    }
    final category = phoneCategoryFor(_kind.txnType, s.category, [
      ..._kind.categories,
      ..._customCategories(),
    ]);
    final sub =
        _kind == QuickAddKind.expense &&
            s.subcategory != null &&
            subOptionsFor(
              category,
              ref.read(customSubcategoriesProvider).value ?? const {},
            ).contains(s.subcategory)
        ? s.subcategory
        : null;
    if (_suggestedFill && _category == category && _sub == sub && !changed) {
      setState(() {});
      return;
    }
    setState(() {
      _category = category;
      _sub = sub;
      _suggestedFill = true;
    });
  }

  List<String> _customCategories() => _kind == QuickAddKind.expense
      ? ref.read(customExpenseCategoriesProvider).value ?? const []
      : ref.read(customIncomeCategoriesProvider);

  /// The person's own choice: no suggestion touches it from now on.
  void _choose(String? category, {String? sub, bool keepSub = false}) {
    setState(() {
      if (!keepSub && category != _category) _sub = null;
      if (sub != null) _sub = sub;
      _category = category;
      _picked = true;
      _suggestedFill = false;
    });
  }

  @override
  void dispose() {
    _note.removeListener(_onNoteChanged);
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _selectKind(QuickAddKind kind, {bool atm = false}) {
    if (kind == _kind && atm == _atm) return;
    setState(() {
      if (atm != _atm) {
        // ATM starts from its own defaults, and its note goes when leaving.
        _fromAccountId = null;
        _toAccountId = null;
        if (atm && _note.text.trim().isEmpty) _note.text = kAtmNote;
        if (!atm && _note.text == kAtmNote) _note.clear();
      }
      _atm = atm;
      _kind = kind;
      _category = null;
      _sub = null;
      _error = null;
      _picked = false;
      _suggestedFill = false;
      _suggestion = null;
    });
    _onNoteChanged();
  }

  /// Custom subs finished loading while editing: a leading `Sub · ` that names
  /// one of the person's own subs becomes the chip (only if the note is still
  /// the stored text, so nothing the person typed is touched).
  void _rehydrateSub(Map<String, List<String>> store) {
    final e = widget.editing;
    if (e == null || _kind != QuickAddKind.expense || _sub != null) return;
    if (_note.text != (e.description ?? '').trim()) return;
    final split = splitDescription(
      e.description,
      subOptionsFor(e.category, store),
    );
    if (split.sub == null) return;
    setState(() {
      _sub = split.sub;
      _note.text = split.note;
    });
  }

  Future<void> _addSub(String group) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _AddSubDialog(group: group),
    );
    if (name == null || !mounted) return;
    setState(() => _sub = name);
    // Added while looking at one budget, so that is where it counts.
    final category = _category, bucket = _bucket;
    if (category == null ||
        bucket == null ||
        bucketForCategory(
              category,
              ref.read(categoryBucketsProvider).value ?? const {},
            ) ==
            bucket) {
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await ref
          .read(subcategoryBucketsProvider.notifier)
          .setBucket(category, name, bucket);
    } on Failure catch (f) {
      messenger?.showSnackBar(SnackBar(content: Text(f.message)));
    }
  }

  Future<void> _removeSub(String category, String sub) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove subcategory?'),
        content: Text(
          '"$sub" is removed from your list for everyone in this workspace. '
          'Past transactions keep it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: AppButtonStyles.destructive,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(customSubcategoriesProvider.notifier).remove({
        category,
        ?groupNameForCategory(category),
      }, sub);
      if (mounted && _sub == sub) setState(() => _sub = null);
    } on Failure catch (f) {
      messenger.showSnackBar(SnackBar(content: Text(f.message)));
    }
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    setState(() => _error = null);
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.maybeOf(context);

    setState(() => _busy = true);
    // What to ask once saved: computed before the sheet closes.
    final e = widget.editing;
    final category = _category;
    final learn =
        category == null ||
            (e != null &&
                e.category == category &&
                _sub ==
                    splitDescription(
                      e.description,
                      subOptionsFor(
                        e.category,
                        ref.read(customSubcategoriesProvider).value ?? const {},
                      ),
                    ).sub)
        // An edit that kept its category teaches nothing new.
        ? null
        : learnOfferFor(
            description: _describedAs,
            type: _kind.txnType,
            phoneCategory: category,
            sub: _kind == QuickAddKind.expense ? _sub : null,
            suggestion: _suggestion ?? _suggest(),
            canWrite: ref.read(currentRoleProvider)?.canWrite ?? true,
            history: ref.read(merchantHistoryProvider),
          );
    final writer = ref.read(merchantRulesWriterProvider);
    try {
      var fromId = _fromAccountId, toId = _toAccountId;
      if (_atm) {
        final ids = _atmIds(_offered);
        fromId = ids.fromId;
        toId = ids.toId;
      }
      var cashAdded = false;
      if (_kind == QuickAddKind.transfer &&
          (fromId == kNewCashId || toId == kNewCashId)) {
        // "Cash · added when you save": add the account, then use it.
        final cashId = await ref
            .read(accountEditorControllerProvider)
            .create(const AccountDraft(name: kCashAccountName, type: 'cash'));
        if (cashId == null) throw const UnexpectedFailure();
        if (fromId == kNewCashId) fromId = cashId;
        if (toId == kNewCashId) toId = cashId;
        // A retry after a failed save must not add a second Cash account.
        _fromAccountId = fromId;
        _toAccountId = toId;
        cashAdded = true;
      }
      final amount = Money.tryParse(_amount.text)!;
      final note = _kind == QuickAddKind.expense
          ? composeDescription(_sub, _note.text)
          : _note.text;
      final id = await ref
          .read(quickAddControllerProvider)
          .submit(
            kind: _kind,
            amount: amount,
            occurredAt: _occurredAt,
            category: _category,
            note: note,
            paymentMode: _paymentMode,
            accountId: _accountId,
            fromAccountId: fromId,
            toAccountId: toId,
            editingId: widget.editing?.id,
          );
      widget.onSaved?.call(id);
      navigator.pop(true);
      final saved =
          (widget.isEditing
              ? 'Changes saved'
              : '${_atm ? 'ATM withdrawal' : _kind.label} saved') +
          (cashAdded ? '. Cash account added' : '');
      // A new expense can be split with friends: your share replaces it.
      final split =
          router != null && !widget.isEditing && _kind == QuickAddKind.expense
          ? SnackBarAction(
              label: 'Split',
              onPressed: () => router.push(
                SplitWithFriendsScreen.route,
                extra: SplitPrefill(
                  amount: amount,
                  category: _category,
                  note: note,
                  occurredAt: _occurredAt,
                  accountId: _accountId,
                  paymentMode: _paymentMode,
                  editingId: id,
                ),
              ),
            )
          : null;
      if (learn != null) {
        showLearnSnackBar(
          messenger,
          writer,
          learn,
          lead: '$saved.',
          action: split,
        );
      } else {
        messenger.showSnackBar(SnackBar(content: Text(saved), action: split));
      }
    } on Failure catch (failure) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = failure;
      });
    }
  }

  /// The ATM form's accounts: what the person picked, else the defaults.
  ({String? fromId, String toId}) _atmIds(List<AccountEntity> accounts) {
    final d = atmDefaults(accounts);
    return (fromId: _fromAccountId ?? d.fromId, toId: _toAccountId ?? d.toId);
  }

  @override
  Widget build(BuildContext context) {
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? true;
    // A closed account (R4, #34) is offered only when this entry already
    // uses it.
    final accounts = openForPicking(
      ref.watch(workspaceAccountsProvider).value ?? const <AccountEntity>[],
      (a) => a.id,
      ref.watch(closedAccountsProvider),
      keep: [widget.editing?.accountId, widget.editing?.transferToAccountId],
    );
    _offered = accounts;
    final atmSources = _atm ? atmSourcesOf(accounts) : const <AccountEntity>[];
    final atmIds = _atmIds(accounts);
    // Nothing to save until there are accounts to move money between.
    final newCash = offersNewCash(accounts);
    final blocked = _atm
        ? atmSources.isEmpty
        : _kind == QuickAddKind.transfer &&
              accounts.length + (newCash ? 1 : 0) < 2;
    final palette = context.palette;
    ref.listen(customSubcategoriesProvider, (_, next) {
      final store = next.value;
      if (store != null) _rehydrateSub(store);
    });
    final subStore = _kind == QuickAddKind.expense
        ? ref.watch(customSubcategoriesProvider).value ??
              const <String, List<String>>{}
        : const <String, List<String>>{};
    // Kept alive while the form is open, so suggestions have them.
    ref
      ..watch(merchantRulesProvider)
      ..listen(merchantRulesProvider, (_, _) => _onNoteChanged());
    final history = ref.watch(merchantHistoryProvider);
    final described = _describedAs;
    final topPicks = _kind == QuickAddKind.transfer || described.trim().isEmpty
        ? const <({String category, String? sub})>[]
        : [
            for (final p in topCategoriesFor(cleanPayee(described).payee, [
              for (final h in history)
                if (h.type == _kind.txnType) h,
            ]))
              (
                category: phoneCategoryFor(_kind.txnType, p.category, [
                  ..._kind.categories,
                  ..._customCategories(),
                ]),
                sub: p.subcategory,
              ),
          ];

    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.xl,
        right: AppSpacing.xl,
        top: AppSpacing.xs,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.isEditing
                ? 'Edit ${_kind.label.toLowerCase()}'
                : _atm
                ? 'ATM withdrawal'
                : 'Add ${_kind.label.toLowerCase()}',
            style: AppTypography.title.copyWith(color: palette.ink),
          ),
          const SizedBox(height: AppSpacing.md),
          if (!canWrite)
            _ViewOnlyNote()
          else ...[
            if (!widget.isEditing) ...[
              _KindSwitch(
                kind: _kind,
                atm: _atm,
                onChanged: _busy ? null : _selectKind,
              ),
              const SizedBox(height: AppSpacing.xl),
            ],
            Flexible(
              child: SingleChildScrollView(
                child: Form(
                  key: _formKey,
                  child: _atm
                      ? _AtmForm(
                          amount: _amount,
                          note: _note,
                          sources: atmSources,
                          cash: cashAccountsOf(accounts),
                          fromId: atmIds.fromId,
                          toId: atmIds.toId,
                          occurredAt: _occurredAt,
                          onFrom: (v) => setState(() => _fromAccountId = v),
                          onTo: (v) => setState(() => _toAccountId = v),
                          onOccurredAt: (v) => setState(() => _occurredAt = v),
                        )
                      : _kind == QuickAddKind.transfer
                      ? _TransferForm(
                          amount: _amount,
                          note: _note,
                          accounts: accounts,
                          offerNewCash: newCash,
                          fromId: _fromAccountId,
                          toId: _toAccountId,
                          occurredAt: _occurredAt,
                          onFrom: (v) => setState(() => _fromAccountId = v),
                          onTo: (v) => setState(() => _toAccountId = v),
                          onOccurredAt: (v) => setState(() => _occurredAt = v),
                        )
                      : _EntryForm(
                          kind: _kind,
                          amount: _amount,
                          note: _note,
                          category: _category,
                          customCategories: _kind == QuickAddKind.expense
                              ? ref
                                        .watch(customExpenseCategoriesProvider)
                                        .value ??
                                    const []
                              : ref.watch(customIncomeCategoriesProvider),
                          hidden: ref.watch(
                            hiddenCategoriesProvider(
                              _kind == QuickAddKind.expense
                                  ? CategoryKind.expense
                                  : CategoryKind.income,
                            ),
                          ),
                          paymentMode: _paymentMode,
                          accountId: _accountId,
                          accounts: accounts,
                          occurredAt: _occurredAt,
                          bucket: _bucket,
                          onBucket: (v) => setState(() => _bucket = v),
                          subStore: subStore,
                          sub: _sub,
                          onSub: (v) => setState(() {
                            _sub = v;
                            _picked = true;
                            _suggestedFill = false;
                          }),
                          onAddSub: _addSub,
                          onRemoveSub: _removeSub,
                          onCategory: _choose,
                          suggestedFrom: _suggestedFill
                              ? _suggestion?.payee
                              : null,
                          topPicks: topPicks,
                          onTopPick: (p) =>
                              _choose(p.category, sub: p.sub, keepSub: true),
                          subKey: _subKey,
                          onPaymentMode: (v) =>
                              setState(() => _paymentMode = v),
                          onAccount: (v) => setState(() => _accountId = v),
                          onOccurredAt: (v) => setState(() => _occurredAt = v),
                        ),
                ),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              _ErrorNote(_error!.message),
            ],
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              onPressed: _busy || blocked ? null : _submit,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      widget.isEditing
                          ? 'Save changes'
                          : _atm
                          ? 'Save withdrawal'
                          : 'Save ${_kind.label.toLowerCase()}',
                    ),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              onPressed: _busy ? null : () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ],
      ),
    );
  }
}

/// Values to open a new Quick Add entry with.
class QuickAddPrefill {
  const QuickAddPrefill({
    this.amount,
    this.note,
    this.paymentMode,
    this.occurredAt,
    this.category,
    this.payee,
    this.toAccountId,
  });

  final Money? amount;
  final String? note;

  /// Who was paid, as the notice named them ("Swiggy", "srisai@okaxis"): the
  /// merchant engine reads this while the note is left as it came.
  final String? payee;

  /// One of kPaymentModes.
  final String? paymentMode;
  final DateTime? occurredAt;

  /// A category of the entry's kind ("Dividend" for a dividend credit).
  final String? category;

  /// Where a transfer goes: the card, for Record a payment on the Cards
  /// screen.
  final String? toAccountId;
}

// ---------------------------------------------------------------------------

class _EntryForm extends ConsumerWidget {
  const _EntryForm({
    required this.kind,
    required this.amount,
    required this.note,
    required this.category,
    required this.customCategories,
    required this.hidden,
    required this.paymentMode,
    required this.accountId,
    required this.accounts,
    required this.occurredAt,
    required this.bucket,
    required this.onBucket,
    required this.subStore,
    required this.subKey,
    required this.sub,
    required this.onSub,
    required this.onAddSub,
    required this.onRemoveSub,
    required this.onCategory,
    required this.onPaymentMode,
    required this.onAccount,
    required this.onOccurredAt,
    this.suggestedFrom,
    this.topPicks = const [],
    this.onTopPick,
  });

  /// "Suggested from Swiggy": the category was filled in for this payee.
  final String? suggestedFrom;

  /// The categories most used before for this payee (top 3).
  final List<({String category, String? sub})> topPicks;
  final ValueChanged<({String category, String? sub})>? onTopPick;

  final QuickAddKind kind;
  final TextEditingController amount;
  final TextEditingController note;
  final String? category;

  /// The workspace's own categories (set on the web or from Quick Log).
  final List<String> customCategories;

  /// Names switched off in Settings → Categories.
  final Set<String> hidden;
  final String? paymentMode;
  final String? accountId;
  final List<AccountEntity> accounts;
  final DateTime occurredAt;

  /// The budget the pickers are narrowed to, if any (expense only).
  final String? bucket;
  final ValueChanged<String?> onBucket;
  final Map<String, List<String>> subStore;
  final GlobalKey subKey;
  final String? sub;
  final ValueChanged<String?> onSub;
  final ValueChanged<String> onAddSub;
  final void Function(String category, String sub) onRemoveSub;
  final ValueChanged<String?> onCategory;
  final ValueChanged<String?> onPaymentMode;
  final ValueChanged<String?> onAccount;
  final ValueChanged<DateTime> onOccurredAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isExpense = kind == QuickAddKind.expense;
    final visible = visibleCategories(
      [...kind.categories, ...customCategories],
      hidden,
      keep: category,
    );
    final choices = isExpense
        ? ref.watch(categoryBucketsProvider).value ?? const <String, String>{}
        : const <String, String>{};
    final subChoices = isExpense
        ? ref.watch(subcategoryBucketsProvider).value ??
              const <String, Map<String, String>>{}
        : const <String, Map<String, String>>{};
    final customBudgets = ref.watch(customBudgetsProvider);
    final hiddenSubs = ref.watch(hiddenSubcategoriesProvider);
    // The categories with anything in a budget, and their subcategories there.
    Map<String, List<String>> inBucket(String b) => {
      for (final i in bucketContents(
        {
          ...visible,
          ...webCategoriesIn(b, visible, hidden, choices, subChoices),
        },
        (c) => subOptionsFor(c, subStore, hidden: hiddenSubs),
        b,
        choices,
        subChoices,
      ))
        i.name: i.subs,
    };
    final counted = isExpense && bucket != null ? inBucket(bucket!) : null;
    // An empty budget narrows nothing: its first category has to be picked.
    final isEmpty = counted?.isEmpty ?? false;
    final only = isEmpty ? null : counted;
    final countsIn = isExpense && category != null
        ? bucketForSub(category!, sub, choices, subChoices)
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AmountInputField(
          controller: amount,
          validator: QuickAddValidators.amount,
        ),
        const SizedBox(height: AppSpacing.xxl),
        if (isExpense) ...[
          const _Label('Budget (narrows the lists below)'),
          FilterPills<String?>(
            key: const Key('entry-budget-filter'),
            options: [
              const FilterPill(null, 'All'),
              for (final b in offeredBuckets(
                customBudgets,
                (b) => b == bucket || inBucket(b).isNotEmpty,
              ))
                FilterPill(b, ref.bucketName(b)),
            ],
            selected: bucket,
            onSelected: onBucket,
          ),
          if (isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.sm),
              child: Text(
                'Nothing counts in ${ref.bucketName(bucket!)} yet. Pick a '
                'category, then tap Change to count it there.',
                style: AppTypography.label.copyWith(
                  color: context.palette.muted,
                ),
              ),
            ),
          const SizedBox(height: AppSpacing.lg),
        ],
        if (topPicks.isNotEmpty && onTopPick != null) ...[
          const _Label('Used before'),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final p in topPicks)
                ActionChip(
                  key: ValueKey('top-pick-${p.category}-${p.sub ?? ''}'),
                  avatar: const Icon(Icons.history_rounded, size: 16),
                  label: Text(categoryLabel(p.category, p.sub)),
                  onPressed: () => onTopPick!(p),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
        ],
        const _Label('Category'),
        FormField<String>(
          initialValue: category,
          validator: (v) =>
              QuickAddValidators.category(category, required: true),
          builder: (field) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PillWrap(
                options: [
                  for (final c in {
                    if (only == null) ...visible else ...only.keys,
                    // An edited row keeps a category this list doesn't know
                    // (e.g. one since removed on the web) instead of breaking
                    // the picker.
                    ?category,
                  })
                    c,
                ],
                selected: category,
                onSelected: (v) {
                  // Close the keyboard so the subcategory chips that appear
                  // below are in view.
                  FocusScope.of(context).unfocus();
                  onCategory(v);
                  field.didChange(v);
                  // Bring the subcategory chips (new below the category) into
                  // view, even at large text sizes.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    final c = subKey.currentContext;
                    if (c != null && c.mounted) {
                      Scrollable.ensureVisible(
                        c,
                        alignment: 0.15,
                        duration: const Duration(milliseconds: 200),
                      );
                    }
                  });
                },
              ),
              if (field.hasError)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: Text(
                    field.errorText!,
                    style: AppTypography.label.copyWith(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              if (suggestedFrom != null && category != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 4),
                  child: Text(
                    'Suggested from $suggestedFrom',
                    key: const Key('entry-suggested-from'),
                    style: AppTypography.label.copyWith(
                      color: context.palette.muted,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (kind == QuickAddKind.expense &&
            category != null &&
            groupNameForCategory(category!) != null)
          _SubcategorySection(
            key: subKey,
            category: category!,
            store: subStore,
            only: only?[category],
            selected: sub,
            onSelected: (v) => onSub(v == sub ? null : v),
            onAdd: () => onAddSub(groupNameForCategory(category!)!),
            onRemove: (s) => onRemoveSub(category!, s),
          ),
        if (countsIn != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    countsIn != bucket && (only?[category]?.isNotEmpty ?? false)
                        ? 'Counts in ${ref.bucketName(countsIn)}. Pick a '
                              'subcategory to count it in '
                              '${ref.bucketName(bucket!)}.'
                        : 'Counts in ${ref.bucketName(countsIn)}',
                    style: AppTypography.label.copyWith(
                      color: context.palette.muted,
                    ),
                  ),
                ),
                // For every expense filed the same way, like Budget → What
                // counts where; the sheet it opens says what is being moved.
                TextButton(
                  key: const Key('entry-change-budget'),
                  onPressed: () => sub == null
                      ? openBucketPicker(
                          context,
                          category: category!,
                          current: countsIn,
                        )
                      : openSubBucketPicker(
                          context,
                          category: category!,
                          categoryBucket: bucketForCategory(category, choices),
                          sub: sub!,
                          own: subChoices[subGroupFor(category!)]?[sub],
                        ),
                  child: const Text('Change'),
                ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.lg),
        const _Label('Payment mode (optional)'),
        _PillWrap(
          options: kPaymentModes,
          selected: paymentMode,
          // Tapping the chosen mode again clears it ("Not set").
          onSelected: (v) => onPaymentMode(v == paymentMode ? null : v),
        ),
        if (accounts.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          const _Label('Account (optional)'),
          DropdownButtonFormField<String>(
            initialValue: accounts.any((a) => a.id == accountId)
                ? accountId
                : null,
            isExpanded: true,
            style: _valueStyle(context),
            decoration: _fieldDecoration(Icons.account_balance_outlined),
            items: [
              const DropdownMenuItem<String>(child: Text('Not set')),
              for (final a in accounts)
                DropdownMenuItem(
                  value: a.id,
                  child: Text(
                    '${a.name} · ${a.typeLabel}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: onAccount,
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        DateTimeField(
          value: occurredAt,
          onChanged: onOccurredAt,
          lastDate: DateTime.now(),
        ),
        const SizedBox(height: AppSpacing.lg),
        _NoteField(controller: note),
      ],
    );
  }
}

class _TransferForm extends StatelessWidget {
  const _TransferForm({
    required this.amount,
    required this.note,
    required this.accounts,
    required this.offerNewCash,
    required this.fromId,
    required this.toId,
    required this.occurredAt,
    required this.onFrom,
    required this.onTo,
    required this.onOccurredAt,
  });

  final TextEditingController amount;
  final TextEditingController note;
  final List<AccountEntity> accounts;

  /// No Cash account yet: offer "Cash · added when you save" on both sides.
  final bool offerNewCash;
  final String? fromId;
  final String? toId;
  final DateTime occurredAt;
  final ValueChanged<String?> onFrom;
  final ValueChanged<String?> onTo;
  final ValueChanged<DateTime> onOccurredAt;

  @override
  Widget build(BuildContext context) {
    if (accounts.length + (offerNewCash ? 1 : 0) < 2) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Text(
          'A transfer moves money between two of your accounts. This '
          'workspace has ${accounts.length == 1 ? 'only one account' : 'no accounts'} '
          'synced yet — add one with the Accounts screen first.',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
    }

    DropdownMenuItem<String> item(AccountEntity a) => DropdownMenuItem(
      value: a.id,
      child: Text(
        '${a.name} · ${a.typeLabel}',
        overflow: TextOverflow.ellipsis,
      ),
    );

    final items = [
      ...accounts.map(item),
      if (offerNewCash)
        const DropdownMenuItem(value: kNewCashId, child: Text(kNewCashLabel)),
    ];
    final ids = {for (final i in items) i.value};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AmountInputField(
          controller: amount,
          validator: QuickAddValidators.amount,
        ),
        const SizedBox(height: AppSpacing.xxl),
        const _Label('From'),
        DropdownButtonFormField<String>(
          // A new list (the Cash account was just added) starts a new field,
          // so the value is always one of the items.
          key: ValueKey(('from', offerNewCash)),
          initialValue: ids.contains(fromId) ? fromId : null,
          isExpanded: true,
          style: _valueStyle(context),
          decoration: _fieldDecoration(
            Icons.logout_outlined,
            hint: 'Choose an account',
          ),
          items: items,
          onChanged: onFrom,
          validator: (_) => fromId == null ? 'Choose an account' : null,
        ),
        const SizedBox(height: AppSpacing.lg),
        const _Label('To'),
        DropdownButtonFormField<String>(
          key: ValueKey(('to', offerNewCash)),
          initialValue: ids.contains(toId) ? toId : null,
          isExpanded: true,
          style: _valueStyle(context),
          decoration: _fieldDecoration(
            Icons.login_outlined,
            hint: 'Choose an account',
          ),
          items: items,
          onChanged: onTo,
          validator: (_) =>
              QuickAddValidators.transferAccounts(fromId: fromId, toId: toId),
        ),
        const SizedBox(height: AppSpacing.lg),
        DateTimeField(
          value: occurredAt,
          onChanged: onOccurredAt,
          lastDate: DateTime.now(),
        ),
        const SizedBox(height: AppSpacing.lg),
        _NoteField(controller: note),
      ],
    );
  }
}

/// ATM withdrawal: the account the cash came out of and the Cash account it
/// went into. Saved as a transfer, so it is not spending; FinRoot adds a Cash
/// account on save when the workspace has none.
class _AtmForm extends StatelessWidget {
  const _AtmForm({
    required this.amount,
    required this.note,
    required this.sources,
    required this.cash,
    required this.fromId,
    required this.toId,
    required this.occurredAt,
    required this.onFrom,
    required this.onTo,
    required this.onOccurredAt,
  });

  final TextEditingController amount;
  final TextEditingController note;
  final List<AccountEntity> sources;
  final List<AccountEntity> cash;
  final String? fromId;
  final String toId;
  final DateTime occurredAt;
  final ValueChanged<String?> onFrom;
  final ValueChanged<String?> onTo;
  final ValueChanged<DateTime> onOccurredAt;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    if (sources.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: Text(
          'Cash comes out of a bank account. Add your bank account with the '
          'Accounts screen first.',
          style: muted,
        ),
      );
    }

    DropdownMenuItem<String> item(AccountEntity a) => DropdownMenuItem(
      value: a.id,
      child: Text(
        '${a.name} · ${a.typeLabel}',
        overflow: TextOverflow.ellipsis,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AmountInputField(
          controller: amount,
          validator: QuickAddValidators.amount,
        ),
        const SizedBox(height: AppSpacing.xxl),
        const _Label('Withdrawn from'),
        DropdownButtonFormField<String>(
          key: ValueKey(('source', sources.length)),
          initialValue: sources.any((a) => a.id == fromId) ? fromId : null,
          isExpanded: true,
          style: _valueStyle(context),
          decoration: _fieldDecoration(
            Icons.account_balance_outlined,
            hint: 'Choose an account',
          ),
          items: sources.map(item).toList(),
          onChanged: onFrom,
          validator: (_) =>
              fromId == null ? 'Choose the account the cash came out of' : null,
        ),
        const SizedBox(height: AppSpacing.lg),
        const _Label('Into cash'),
        DropdownButtonFormField<String>(
          key: ValueKey(('cash', cash.isEmpty)),
          initialValue: cash.isEmpty
              ? kNewCashId
              : cash.any((a) => a.id == toId)
              ? toId
              : cash.first.id,
          isExpanded: true,
          style: _valueStyle(context),
          decoration: _fieldDecoration(Icons.payments_outlined),
          items: cash.isEmpty
              ? const [
                  DropdownMenuItem(
                    value: kNewCashId,
                    child: Text(kNewCashLabel),
                  ),
                ]
              : cash.map(item).toList(),
          onChanged: onTo,
        ),
        const SizedBox(height: AppSpacing.lg),
        DateTimeField(
          value: occurredAt,
          onChanged: onOccurredAt,
          lastDate: DateTime.now(),
        ),
        const SizedBox(height: AppSpacing.lg),
        _NoteField(controller: note),
        Text(
          'This is not spending yet. When you pay with the cash, add it as an '
          'expense with Account: Cash.',
          style: AppTypography.caption.copyWith(color: context.palette.muted),
        ),
      ],
    );
  }
}

/// Fields carry no floating label: the 12px semibold [_Label] sits above them
/// so the labels line up down the form.
InputDecoration _fieldDecoration(IconData icon, {String? hint}) =>
    InputDecoration(hintText: hint, prefixIcon: Icon(icon));

/// 12px semibold muted label above a field.
class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: AppTypography.label.copyWith(color: context.palette.muted),
    ),
  );
}

/// The Expense / Income / Transfer / ATM switch: one round track, the chosen
/// segment carries the brand gradient. ATM is a transfer into Cash.
class _KindSwitch extends StatelessWidget {
  const _KindSwitch({
    required this.kind,
    required this.atm,
    required this.onChanged,
  });
  final QuickAddKind kind;
  final bool atm;
  final void Function(QuickAddKind kind, {bool atm})? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    const items = [
      (QuickAddKind.expense, false, 'Expense', Icons.south_west_rounded),
      (QuickAddKind.income, false, 'Income', Icons.north_east_rounded),
      (QuickAddKind.transfer, false, 'Transfer', Icons.swap_horiz_rounded),
      (QuickAddKind.transfer, true, 'ATM', Icons.local_atm_outlined),
    ];
    // The arrows go when the widest label plus its icon would not fit a
    // segment of the track with room to spare (a 360dp phone at 1.3x text),
    // so the labels keep their size instead of filling the pill edge to edge.
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 0.0;
    for (final (_, _, label, _) in items) {
      final p = TextPainter(
        text: TextSpan(text: label, style: AppTypography.bodyStrong),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      if (p.width > widest) widest = p.width;
      p.dispose();
    }
    return LayoutBuilder(
      builder: (context, c) {
        // Track padding 4 + segment padding 4 on each side.
        final segment = (c.maxWidth - 8) / items.length - 8;
        final showIcons = widest + 16 + 4 + 24 <= segment;
        return _track(context, palette, items, showIcons);
      },
    );
  }

  Widget _track(
    BuildContext context,
    AppPalette palette,
    List<(QuickAddKind, bool, String, IconData)> items,
    bool showIcons,
  ) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(
        color: palette.subtle,
        shape: StadiumBorder(side: BorderSide(color: palette.line)),
      ),
      child: Row(
        children: [
          for (final (value, isAtm, label, icon) in items)
            Expanded(
              child: Semantics(
                button: true,
                selected: kind == value && atm == isAtm,
                child: Material(
                  color: Colors.transparent,
                  shape: const StadiumBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: Ink(
                    decoration: kind == value && atm == isAtm
                        ? ShapeDecoration(
                            shape: const StadiumBorder(),
                            gradient: palette.gradient,
                          )
                        : null,
                    child: InkWell(
                      onTap: onChanged == null
                          ? null
                          : () => onChanged!(value, atm: isAtm),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 14,
                          horizontal: 4,
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (showIcons) ...[
                              Icon(
                                icon,
                                size: 16,
                                color: kind == value && atm == isAtm
                                    ? Colors.white
                                    : palette.muted,
                              ),
                              const SizedBox(width: 4),
                            ],
                            Flexible(
                              child: _SegmentLabel(
                                label,
                                color: kind == value && atm == isAtm
                                    ? Colors.white
                                    : palette.ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A wrapping grid of round pills; the chosen one carries the gradient.
class _PillWrap extends StatelessWidget {
  const _PillWrap({
    required this.options,
    required this.selected,
    required this.onSelected,
    this.onLongPress,
    this.trailing,
  });

  final List<String> options;
  final String? selected;
  final ValueChanged<String> onSelected;

  /// Optional long-press on a chip (removing a custom subcategory).
  final ValueChanged<String>? onLongPress;

  /// An extra chip after the options (the "Add" chip).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      children: [
        for (final o in options)
          Semantics(
            button: true,
            selected: o == selected,
            label: o,
            excludeSemantics: true,
            child: Material(
              color: o == selected ? Colors.transparent : palette.card,
              shape: StadiumBorder(
                side: BorderSide(
                  color: o == selected ? Colors.transparent : palette.line,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: Ink(
                decoration: o == selected
                    ? ShapeDecoration(
                        shape: const StadiumBorder(),
                        gradient: palette.gradient,
                      )
                    : null,
                child: InkWell(
                  onTap: () => onSelected(o),
                  onLongPress: onLongPress == null
                      ? null
                      : () => onLongPress!(o),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: 9,
                    ),
                    child: Text(
                      o,
                      style: AppTypography.bodyStrong.copyWith(
                        color: o == selected ? Colors.white : palette.ink,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ?trailing,
      ],
    );
  }
}

/// "Subcategory" chips under the category: the person's own subs first, then
/// the built-ins, then a "+ Add" chip. Optional - tap the chosen chip to clear.
class _SubcategorySection extends ConsumerWidget {
  const _SubcategorySection({
    super.key,
    required this.category,
    required this.store,
    required this.only,
    required this.selected,
    required this.onSelected,
    required this.onAdd,
    required this.onRemove,
  });

  final String category;
  final Map<String, List<String>> store;

  /// Set while the pickers are narrowed to one budget: the ones in it.
  final List<String>? only;
  final String? selected;
  final ValueChanged<String> onSelected;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final customLower = {
      for (final c in customSubsFor(category, store)) c.toLowerCase(),
    };
    final options = subOptionsFor(
      category,
      store,
      hidden: ref.watch(hiddenSubcategoriesProvider),
    );
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _Label('Subcategory (optional)'),
          _PillWrap(
            options: [
              // An edited row keeps a sub this list no longer has.
              if (selected != null && !options.contains(selected)) selected!,
              for (final o in options)
                if (only == null || only!.contains(o) || o == selected) o,
            ],
            selected: selected,
            onSelected: onSelected,
            onLongPress: (s) {
              if (customLower.contains(s.toLowerCase())) onRemove(s);
            },
            trailing: Semantics(
              button: true,
              label: 'Add subcategory',
              excludeSemantics: true,
              child: Material(
                color: Colors.transparent,
                shape: StadiumBorder(side: BorderSide(color: palette.line)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onAdd,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: 9,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.add_rounded,
                          size: 16,
                          color: palette.accent,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'Add',
                          style: AppTypography.bodyStrong.copyWith(
                            color: palette.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tiny dialog to create a subcategory under [group]; pops the saved name.
class _AddSubDialog extends ConsumerStatefulWidget {
  const _AddSubDialog({required this.group});
  final String group;

  @override
  ConsumerState<_AddSubDialog> createState() => _AddSubDialogState();
}

class _AddSubDialogState extends ConsumerState<_AddSubDialog> {
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await ref
          .read(customSubcategoriesProvider.notifier)
          .add(widget.group, _name.text);
      if (mounted) Navigator.pop(context, saved);
    } on Failure catch (f) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = f.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New subcategory'),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: 40,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => _busy ? null : _save(),
        decoration: InputDecoration(
          hintText: 'For example Swiggy',
          helperText: 'Under ${widget.group}. Shared with your workspace.',
          helperMaxLines: 2,
          errorText: _error,
          errorMaxLines: 3,
          counterText: '',
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Add')),
      ],
    );
  }
}

/// One value style for every field — dropdowns default to the heavier
/// titleMedium, the date and note to bodyLarge, which also left the date box
/// shorter than the rest.
TextStyle? _valueStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyLarge;

/// A segment label that stays on one line, scaling down rather than wrapping
/// ("Transfe / r") on a narrow phone or with large system text.
class _SegmentLabel extends StatelessWidget {
  const _SegmentLabel(this.text, {required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      style: AppTypography.bodyStrong.copyWith(color: color),
    ),
  );
}

class _NoteField extends StatelessWidget {
  const _NoteField({required this.controller});
  final TextEditingController controller;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Label('Note (optional)'),
        TextFormField(
          controller: controller,
          maxLength: 400,
          textCapitalization: TextCapitalization.sentences,
          decoration: _fieldDecoration(
            Icons.notes_outlined,
            hint: 'Add a note',
          ).copyWith(counterText: ''),
          validator: QuickAddValidators.note,
        ),
      ],
    );
  }
}

class _ViewOnlyNote extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Row(
        children: [
          Icon(Icons.visibility_outlined, color: scheme.onSurfaceVariant),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              'Your role in this workspace is view-only. Ask a workspace '
              'owner or admin to record transactions.',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorNote extends StatelessWidget {
  const _ErrorNote(this.message);
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: AppRadius.field,
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 20, color: scheme.onErrorContainer),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: scheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );
  }
}
