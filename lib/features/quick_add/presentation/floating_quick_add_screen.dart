import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../core/money/money.dart';
import '../../../data/local/database_providers.dart';
import '../../../design/design.dart';
import '../../../domain/constants.dart';
import '../../accounts/application/accounts_providers.dart';
import '../../accounts/domain/account.dart';
import '../../accounts/domain/account_closed.dart';
import '../../budget/data/category_buckets.dart';
import '../../budget/data/custom_budgets.dart';
import '../../budget/data/subcategory_buckets.dart';
import '../../budget/domain/budget_buckets.dart';
import '../../budget/domain/subcategory_buckets.dart';
import '../../cards/application/card_settings.dart';
import '../../categories/data/category_settings.dart';
import '../../categories/domain/category_lists.dart';
import '../../categories/presentation/category_dialogs.dart';
import '../../sync/application/background_sync.dart';
import '../../sync/application/sync_engine.dart';
import '../../transactions/presentation/widgets/category_style.dart';
import '../application/quick_add_controller.dart';
import '../data/custom_categories.dart';
import '../data/custom_subcategories.dart';
import '../domain/expense_subcategories.dart';
import '../domain/paid_from.dart';
import '../domain/quick_add_draft.dart';

/// Route of the floating Quick Add. Opened only by Android's
/// QuickAddDialogActivity (quick-settings tile / app-icon shortcut), which
/// shows it in a transparent window over whatever app the person is in.
const floatingQuickAddPath = '/quick-add-float';

/// One of the six quick categories, and what it saves as. FinRoot has no
/// "Grocery" or "Bills" category, so those map onto the nearest existing
/// one, with a note where the mapping loses information.
///
/// [icon] matches the icon the ledger shows for [category] (see
/// [CategoryStyle]), except Grocery, which gets a basket so it does not read
/// as a second Food tile.
class QuickCategory {
  const QuickCategory(this.icon, this.label, this.category, [this.note]);
  final IconData icon;
  final String label;
  final String category;
  final String? note;
}

const quickCategories = [
  QuickCategory(Icons.restaurant_outlined, 'Food', 'Food & Dining'),
  QuickCategory(Icons.flight_takeoff_outlined, 'Travel', 'Travel'),
  QuickCategory(
    Icons.local_grocery_store_outlined,
    'Grocery',
    'Food & Dining',
    'Groceries',
  ),
  QuickCategory(Icons.shopping_bag_outlined, 'Shopping', 'Shopping'),
  QuickCategory(Icons.bolt_outlined, 'Bills', 'Utilities'),
  QuickCategory(Icons.movie_outlined, 'Entertainment', 'Entertainment'),
];

/// What a save with no pill picked is filed under.
const uncategorised = 'Other';

/// Null when [raw] is a usable amount, else why not.
String? amountProblem(String raw) {
  final v = double.tryParse(raw.trim());
  if (v == null || !v.isFinite) return 'Enter the amount you paid.';
  if (v <= 0) return 'The amount must be more than zero.';
  if (v > 100000000) return 'That amount looks too large.';
  return null;
}

const _window = MethodChannel('finroot/quick_log');

/// Runs after Quick Log has saved, before its window closes. The window hides
/// at once (Android sends it to the back), then waits for the push to reach
/// the server: closing straight away killed the push, leaving the entry
/// "Pending" until the main app was opened. Anything still unsent is handed
/// to Android's background sync. Overridden in tests.
final quickLogAfterSaveProvider = Provider<Future<void> Function()>((ref) {
  return () async {
    try {
      await _window.invokeMethod<void>('hide');
    } on Object {
      // Not on Android / no channel: the window just stays until it closes.
    }
    await ref
        .read(syncEngineProvider.notifier)
        .syncNow(force: true)
        .timeout(const Duration(seconds: 20), onTimeout: () {});
    if (await ref.read(appDatabaseProvider).syncOutboxDao.countPending() > 0) {
      await requestSyncSoon();
    }
  };
}, name: 'quickLogAfterSave');

/// The numpad's backspace key.
const backspaceKey = '⌫';

/// [amount] after pressing [key] on the numpad: a digit, '.' or
/// [backspaceKey]. Keeps at most one '.', two decimals and nine whole digits;
/// a key that would break that is ignored.
String pressKey(String amount, String key) {
  if (key == backspaceKey) {
    return amount.isEmpty ? amount : amount.substring(0, amount.length - 1);
  }
  final dot = amount.indexOf('.');
  if (key == '.') {
    if (dot >= 0) return amount;
    return amount.isEmpty ? '0.' : '$amount.';
  }
  if (dot >= 0) return amount.length - dot > 2 ? amount : '$amount$key';
  if (amount == '0') return key; // no leading zeros
  return amount.length >= 9 ? amount : '$amount$key';
}

/// The amount as the big preview shows it: "₹ 0.00" until something is typed.
String amountPreview(String amount) => amount.isEmpty ? '₹ 0.00' : '₹ $amount';

/// A compact card over a dimmed background. Top to bottom: a sideways row of
/// categories, the picked one's subcategories, how it was paid and from which
/// account, then a large amount preview over its own numpad (so Android's full
/// keyboard never opens) and one Save. Account names only, never balances:
/// this window opens without the app lock (`isQuickAddEngineProvider`). Saves through the normal Quick Add path — an offline-first
/// local write that syncs in the background — then closes the window at
/// once, returning the person to the app they paid in.
class FloatingQuickAddScreen extends ConsumerStatefulWidget {
  const FloatingQuickAddScreen({super.key, this.close});

  /// Closes the floating window. Defaults to finishing the Android activity.
  final VoidCallback? close;

  @override
  ConsumerState<FloatingQuickAddScreen> createState() =>
      _FloatingQuickAddScreenState();
}

class _FloatingQuickAddScreenState
    extends ConsumerState<FloatingQuickAddScreen> {
  var _amount = '';
  QuickCategory? _category;
  // A workspace category picked instead of one of the six (they exclude each other).
  String? _custom;
  // Optional subcategory under the picked category; saved as `Sub · note`.
  String? _sub;
  // Needs, Wants…: narrows the two rows to what counts there. Null shows all.
  String? _bucket;
  // Optional: how it was paid, and the account the money left.
  PaidFrom? _paidFrom;
  String? _accountId;
  String? _error;
  bool _saving = false;
  final _categoryScroll = ScrollController();

  @override
  void dispose() {
    _categoryScroll.dispose();
    super.dispose();
  }

  void _close() => (widget.close ?? SystemNavigator.pop)();

  void _press(String key) {
    if (_saving) return;
    HapticFeedback.selectionClick();
    setState(() {
      _amount = pressKey(_amount, key);
      _error = null;
    });
  }

  Future<void> _save() async {
    final problem = amountProblem(_amount);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final note = composeDescription(
        _sub,
        (_custom == null ? _category?.note : null) ?? '',
      );
      await ref
          .read(quickAddControllerProvider)
          .submit(
            kind: QuickAddKind.expense,
            amount: Money.parse(_amount),
            occurredAt: DateTime.now(),
            category: _custom ?? _category?.category ?? uncategorised,
            note: note.isEmpty ? null : note,
            paymentMode: _paidFrom?.paymentMode,
            accountId: _accountId,
          );
      // The write is local, so this returns at once; the window hides, then
      // closes once the entry has been pushed.
      await ref.read(quickLogAfterSaveProvider)();
      _close();
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = f.message;
      });
    }
  }

  Future<void> _addCategory() async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => NewCategoryDialog(bucket: _bucket),
    );
    if (name != null && mounted) {
      setState(() {
        _custom = name;
        _category = null;
        _sub = null;
      });
      // The new tile joins the far end of the row; bring it into view.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_categoryScroll.hasClients) return;
        _categoryScroll.animateTo(
          _categoryScroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      });
    }
  }

  Future<void> _addSub(String group) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _AddSubDialog(group: group),
    );
    if (name == null || !mounted) return;
    setState(() => _sub = name);
    // Added while looking at one budget, so that is where it counts.
    final category = _custom ?? _category?.category, bucket = _bucket;
    if (category == null ||
        bucket == null ||
        bucketForCategory(
              category,
              ref.read(categoryBucketsProvider).value ?? const {},
            ) ==
            bucket) {
      return;
    }
    try {
      await ref
          .read(subcategoryBucketsProvider.notifier)
          .setBucket(category, name, bucket);
    } on Failure catch (f) {
      if (mounted) setState(() => _error = f.message);
    }
  }

  void _pickQuick(QuickCategory c) => setState(() {
    // Tapping the picked tile again un-picks it.
    _category = identical(c, _category) ? null : c;
    _custom = null;
    _sub = null;
  });

  void _pickCustom(String name) => setState(() {
    _custom = name == _custom ? null : name;
    _category = null;
    _sub = null;
  });

  /// Tapping the picked way again un-picks it, and its account with it. An
  /// account that also fits the new way stays picked (a bank account, then its
  /// debit card), and an only choice picks itself.
  void _pickPaidFrom(PaidFrom how, List<AccountEntity> accounts) =>
      setState(() {
        if (how == _paidFrom) {
          _paidFrom = null;
          _accountId = null;
          return;
        }
        final fits = how.accountsIn(accounts);
        _paidFrom = how;
        if (!fits.any((a) => a.id == _accountId)) {
          _accountId = fits.length == 1 ? fits.single.id : null;
        }
      });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final finance = context.finance;
    final pickedCategory = _custom ?? _category?.category;
    final pickedLabel = _custom ?? _category?.label;
    final group = pickedCategory == null
        ? null
        : groupNameForCategory(pickedCategory);
    final subStore =
        ref.watch(customSubcategoriesProvider).value ??
        const <String, List<String>>{};
    final hiddenSubs = ref.watch(hiddenSubcategoriesProvider);
    List<String> subsOf(String category) =>
        subOptionsFor(category, subStore, hidden: hiddenSubs);
    // Settings → Categories: hidden ones leave the row, unless just picked.
    final hidden = ref.watch(hiddenCategoriesProvider(CategoryKind.expense));
    final customs = visibleCategories(
      ref.watch(customExpenseCategoriesProvider).value ?? const <String>[],
      hidden,
      keep: _custom,
    );

    final choices =
        ref.watch(categoryBucketsProvider).value ?? const <String, String>{};
    final subChoices =
        ref.watch(subcategoryBucketsProvider).value ??
        const <String, Map<String, String>>{};
    final customBudgets = ref.watch(customBudgetsProvider);
    final quick = [
      for (final c in quickCategories)
        if (!hidden.contains(c.category)) c,
    ];
    final row = {for (final c in quick) c.category, ...customs};
    List<String> fromWeb(String b) =>
        webCategoriesIn(b, row, hidden, choices, subChoices);
    // The row's categories with anything in a budget, and their subs there.
    Map<String, List<String>> inBucket(String b) => {
      for (final i in bucketContents(
        {...row, ...fromWeb(b)},
        subsOf,
        b,
        choices,
        subChoices,
      ))
        i.name: i.subs,
    };
    final counted = _bucket == null ? null : inBucket(_bucket!);
    // An empty budget narrows nothing: there would be no tile left to tap.
    final only = (counted?.isEmpty ?? true) ? null : counted;
    // The picked one stays when the filter that brought it is gone.
    final others = {
      ...customs,
      if (_bucket != null) ...fromWeb(_bucket!),
      ?_custom,
    };
    // What is picked stays, whatever the filter.
    bool shows(String category) =>
        only == null ||
        only.containsKey(category) ||
        category == pickedCategory;
    final onlySubs = only?[pickedCategory];
    final subs = [
      if (pickedCategory != null)
        for (final s in subsOf(pickedCategory))
          if (onlySubs == null || onlySubs.contains(s) || s == _sub) s,
    ];
    // Closed accounts (R4, #34) are not offered for a new entry.
    final accounts = openForPicking(
      ref.watch(workspaceAccountsProvider).value ?? const <AccountEntity>[],
      (a) => a.id,
      ref.watch(closedAccountsProvider),
    );
    final how = _paidFrom;
    final payable = how?.accountsIn(accounts) ?? const <AccountEntity>[];
    final account = payable.where((a) => a.id == _accountId).firstOrNull;

    // What the save will file under, said before the tap rather than after:
    // "no pick" used to save as Other without a word.
    final filedUnder = pickedLabel == null
        ? 'No category · saves as Other'
        : _sub == null
        ? pickedLabel
        : '$pickedLabel › $_sub';
    // With a filter on, also where it really counts: Food & Dining shows under
    // Wants for its one subcategory there, but on its own counts in Needs.
    final summary = _bucket == null
        ? filedUnder
        : '$filedUnder · ${ref.bucketName(bucketForSub(pickedCategory ?? uncategorised, _sub, choices, subChoices))}';

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        children: [
          // Dim the app underneath; tapping outside the card cancels.
          Positioned.fill(
            child: GestureDetector(
              onTap: _saving ? null : _close,
              child: ColoredBox(
                color: palette.shadow.withValues(
                  alpha: palette.isDark ? 0.7 : 0.55,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Align(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.screenGutter,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: _Panel(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.xl,
                        AppSpacing.md,
                        AppSpacing.lg,
                        AppSpacing.lg,
                      ),
                      // Every block shares the card's one left edge; nothing is
                      // centred except the amount, so rows of different length
                      // no longer zig-zag. Spacing is tight on purpose: with a
                      // category and an account picked, Save must still show on
                      // a 360×800 phone without scrolling.
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          HitSlop(
                            margin: const EdgeInsets.all(4),
                            child: Row(
                              children: [
                                ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 150,
                                  ),
                                  child: Text(
                                    'Quick log',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.title.copyWith(
                                      color: palette.ink,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    heightFactor: 1,
                                    child: _BudgetFilter(
                                      selected: _bucket,
                                      options: [
                                        ...offeredBuckets(
                                          customBudgets,
                                          (b) =>
                                              b == _bucket ||
                                              inBucket(b).isNotEmpty,
                                        ),
                                      ],
                                      onSelected: _saving
                                          ? null
                                          : (b) {
                                              setState(() => _bucket = b);
                                              if (_categoryScroll.hasClients) {
                                                _categoryScroll.jumpTo(0);
                                              }
                                            },
                                    ),
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                RoundIconButton(
                                  icon: Icons.close_rounded,
                                  tooltip: 'Close',
                                  onPressed: _saving ? null : _close,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          _CategoryRow(
                            controller: _categoryScroll,
                            children: [
                              for (final c in quick)
                                if (shows(c.category))
                                  _CategoryTile(
                                    icon: c.icon,
                                    style: CategoryStyle.of(
                                      context,
                                      c.category,
                                      TxnType.expense,
                                    ),
                                    label: c.label,
                                    selected: identical(c, _category),
                                    onTap: () => _pickQuick(c),
                                  ),
                              for (final name in others)
                                if (shows(name))
                                  _CategoryTile(
                                    style: CategoryStyle.of(
                                      context,
                                      name,
                                      TxnType.expense,
                                    ),
                                    label: name,
                                    selected: name == _custom,
                                    onTap: () => _pickCustom(name),
                                  ),
                              _CategoryTile(
                                icon: Icons.add_rounded,
                                label: 'Add category',
                                isAdd: true,
                                selected: false,
                                onTap: _saving ? null : _addCategory,
                              ),
                            ],
                          ),
                          if (group != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            const _SectionLabel('Subcategory · optional'),
                            const SizedBox(height: AppSpacing.xs),
                            _ChipRow(
                              key: const Key('quick-log-subs'),
                              children: [
                                for (final sub in subs)
                                  _PickChip(
                                    label: sub,
                                    selected: sub == _sub,
                                    onSelected: (on) =>
                                        setState(() => _sub = on ? sub : null),
                                  ),
                                ActionChip(
                                  avatar: Icon(
                                    Icons.add_rounded,
                                    size: 18,
                                    color: palette.accentText,
                                  ),
                                  label: const Text('New'),
                                  labelStyle: AppTypography.label.copyWith(
                                    fontSize: 13,
                                    color: palette.accentText,
                                  ),
                                  backgroundColor: palette.card,
                                  side: BorderSide(color: palette.line),
                                  tooltip: 'Add a subcategory to $pickedLabel',
                                  onPressed: _saving
                                      ? null
                                      : () => _addSub(group),
                                ),
                              ],
                            ),
                          ],
                          const SizedBox(height: AppSpacing.md),
                          const _SectionLabel('Paid from · optional'),
                          const SizedBox(height: AppSpacing.xs),
                          Row(
                            key: const Key('quick-log-paid-from'),
                            spacing: AppSpacing.xs,
                            children: [
                              for (final way in PaidFrom.values)
                                Expanded(
                                  child: _PaidFromButton(
                                    way: way,
                                    selected: way == how,
                                    onTap: () => _pickPaidFrom(way, accounts),
                                  ),
                                ),
                            ],
                          ),
                          if (how != null) ...[
                            const SizedBox(height: AppSpacing.sm),
                            if (payable.isEmpty)
                              Text(
                                how == PaidFrom.bank
                                    ? 'No bank account yet. Add one in the '
                                          'app, under Accounts.'
                                    : 'No ${how.label.toLowerCase()} account '
                                          'yet. Saves as paid by '
                                          '${how.paymentMode!.toLowerCase()}.',
                                style: AppTypography.label.copyWith(
                                  color: palette.muted,
                                ),
                              )
                            else
                              _ChipRow(
                                key: const Key('quick-log-accounts'),
                                children: [
                                  for (final a in payable)
                                    _PickChip(
                                      label: a.name,
                                      selected: a.id == _accountId,
                                      onSelected: (on) => setState(
                                        () => _accountId = on ? a.id : null,
                                      ),
                                    ),
                                ],
                              ),
                          ],
                          const SizedBox(height: AppSpacing.md),
                          // The amount sits on top of the keys that type it, so eye
                          // and thumb work in one place at the bottom of the card.
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.lg,
                              vertical: AppSpacing.sm,
                            ),
                            decoration: BoxDecoration(
                              color: palette.subtle,
                              borderRadius: AppRadius.tile,
                            ),
                            child: Column(
                              children: [
                                Semantics(
                                  liveRegion: true,
                                  label: 'Amount',
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      amountPreview(_amount),
                                      key: const Key('quick-add-amount'),
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      style: AppTypography.moneyHero.copyWith(
                                        color: _amount.isEmpty
                                            ? palette.faint
                                            : palette.ink,
                                      ),
                                    ),
                                  ),
                                ),
                                Text(
                                  summary,
                                  key: const Key('quick-log-summary'),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.label.copyWith(
                                    color: pickedLabel == null
                                        ? palette.muted
                                        : palette.accentText,
                                  ),
                                ),
                                Text(
                                  paidFromSummary(how, account),
                                  key: const Key('quick-log-account-summary'),
                                  textAlign: TextAlign.center,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTypography.label.copyWith(
                                    color: account == null
                                        ? palette.muted
                                        : palette.accentText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: AppTypography.bodyStrong.copyWith(
                                color: finance.danger,
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpacing.md),
                          _Numpad(
                            onKey: _press,
                            onClear: () => setState(() => _amount = ''),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          // The theme paints FilledButton as the gradient pill.
                          FilledButton(
                            key: const Key('quick-log-save'),
                            onPressed: _saving ? null : _save,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                            ),
                            child: Text(
                              _saving
                                  ? 'Saving…'
                                  : _amount.isEmpty
                                  ? 'Save'
                                  : 'Save ${amountPreview(_amount)}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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

/// The floating card itself: the kit's card colour, hairline and 20px radius,
/// with the modal shadow since it sits over another app.
class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: AppRadius.card,
        boxShadow: AppShadows.modal(palette.shadow),
      ),
      child: Material(
        color: palette.card,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.card,
          side: BorderSide(color: palette.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// Narrows the card to one budget. A menu in the title row rather than a row
/// of pills: the card has no height to spare on a small phone.
class _BudgetFilter extends ConsumerWidget {
  const _BudgetFilter({
    required this.selected,
    required this.options,
    required this.onSelected,
  });

  final String? selected;
  final List<String> options;

  /// Null turns the menu off.
  final ValueChanged<String?>? onSelected;

  // A menu reads a null value as "dismissed", so All needs one of its own.
  static const _all = '';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final on = selected != null;
    final ink = on ? palette.accentText : palette.ink;
    return PopupMenuButton<String>(
      key: const Key('quick-log-budget'),
      tooltip: 'Show one budget',
      enabled: onSelected != null,
      initialValue: selected ?? _all,
      onSelected: (b) => onSelected?.call(b == _all ? null : b),
      itemBuilder: (_) => [
        const PopupMenuItem(value: _all, child: Text('All budgets')),
        for (final b in options)
          PopupMenuItem(value: b, child: Text(ref.bucketName(b))),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44, maxWidth: 170),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: on ? palette.tint : palette.card,
              shape: StadiumBorder(
                side: BorderSide(color: on ? palette.accent : palette.line),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                6,
                AppSpacing.sm,
                6,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      on ? ref.bucketName(selected!) : 'All budgets',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.label.copyWith(
                        fontSize: 13,
                        color: ink,
                      ),
                    ),
                  ),
                  Icon(Icons.expand_more_rounded, size: 18, color: ink),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTypography.label.copyWith(color: context.palette.muted),
    );
  }
}

IconData _paidFromIcon(PaidFrom how) => switch (how) {
  PaidFrom.bank => Icons.account_balance_outlined,
  PaidFrom.debit || PaidFrom.credit => Icons.credit_card_outlined,
  PaidFrom.wallet => Icons.account_balance_wallet_outlined,
  PaidFrom.cash => Icons.payments_outlined,
};

/// One way of paying: icon over a short name. Five share the card's width, so
/// Cash is never hidden off the end of a row.
class _PaidFromButton extends StatelessWidget {
  const _PaidFromButton({
    required this.way,
    required this.selected,
    required this.onTap,
  });

  final PaidFrom way;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final ink = selected ? palette.accentText : palette.ink;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Paid from ${way.label}',
      excludeSemantics: true,
      child: Material(
        color: selected ? palette.tint : palette.subtle,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.tile,
          side: BorderSide(
            color: selected ? palette.accent : Colors.transparent,
            width: 2,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: AppSpacing.xs,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(_paidFromIcon(way), size: 18, color: ink),
                  const SizedBox(height: AppSpacing.xxs),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      way.short,
                      maxLines: 1,
                      style: AppTypography.label.copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades a sideways row out at its right edge (as FilterPills does) while there
/// is more to swipe to. At the end nothing fades, so the last item, perhaps the
/// picked one, is never dimmed.
class _FadeRight extends StatefulWidget {
  const _FadeRight({required this.child});
  final Widget child;

  @override
  State<_FadeRight> createState() => _FadeRightState();
}

class _FadeRightState extends State<_FadeRight> {
  bool _more = false;

  bool _update(ScrollMetrics metrics) {
    final more = metrics.extentAfter > 1;
    if (more != _more) setState(() => _more = more);
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) => _update(n.metrics),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (n) => _update(n.metrics),
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (r) => LinearGradient(
              colors: [
                Colors.black,
                Colors.black,
                _more ? Colors.transparent : Colors.black,
              ],
              stops: const [0, 0.88, 1],
            ).createShader(r),
            child: widget.child,
          ),
        ),
      );
}

/// One left-aligned line of chips that scrolls sideways, so a long list never
/// pushes Save off a small screen.
class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.children, super.key});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.textScalerOf(context).scale(40).clamp(40, 56),
    child: _FadeRight(
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: children.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (_, i) => children[i],
      ),
    ),
  );
}

/// One choice in a [_ChipRow]: the accent tint and outline when picked.
class _PickChip extends StatelessWidget {
  const _PickChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final ink = selected ? palette.accentText : palette.ink;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      showCheckmark: false,
      selectedColor: palette.tint,
      backgroundColor: palette.card,
      side: BorderSide(color: selected ? palette.accent : palette.line),
      labelStyle: AppTypography.label.copyWith(fontSize: 13, color: ink),
      onSelected: onSelected,
    );
  }
}

/// The categories in one row that swipes sideways. Three and a half tiles show
/// at once, so the cut one says there are more.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.controller, required this.children});
  final ScrollController controller;
  final List<Widget> children;

  static const _visible = 3.5;

  @override
  Widget build(BuildContext context) {
    // Icon tile + label + padding; the label line grows with the text size.
    final tileHeight =
        AppSpacing.sm * 2 +
        _CategoryTile.iconSize +
        AppSpacing.xs +
        MediaQuery.textScalerOf(context).scale(16);
    return LayoutBuilder(
      builder: (context, box) {
        final tileWidth = (box.maxWidth - AppSpacing.sm * 3) / _visible;
        return Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Category',
          child: _FadeRight(
            child: SingleChildScrollView(
              key: const Key('quick-log-categories'),
              controller: controller,
              scrollDirection: Axis.horizontal,
              child: Row(
                spacing: AppSpacing.sm,
                children: [
                  for (final tile in children)
                    SizedBox(width: tileWidth, height: tileHeight, child: tile),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One category choice: the category's pastel [IconTile] over its name. The
/// picked tile takes the accent tint and a 2px accent ring; the add tile is an
/// outlined accent "New".
class _CategoryTile extends StatelessWidget {
  const _CategoryTile({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.style,
    this.isAdd = false,
  });

  static const iconSize = 36.0;

  final String label;

  /// Overrides [style]'s icon (the quick categories pick their own).
  final IconData? icon;
  final CategoryStyle? style;
  final bool isAdd;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final s = style;
    return Semantics(
      button: true,
      selected: isAdd ? null : selected,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: selected
            ? palette.tint
            : isAdd
            ? palette.card
            : palette.subtle,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.tile,
          side: BorderSide(
            color: selected
                ? palette.accent
                : isAdd
                ? palette.line
                : Colors.transparent,
            width: selected ? 2 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.xxs,
              vertical: AppSpacing.sm,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconTile(
                  icon: icon ?? s?.icon ?? Icons.label_rounded,
                  size: iconSize,
                  round: true,
                  tint: isAdd ? palette.tint : s?.tint,
                  color: isAdd ? palette.accentText : s?.color,
                ),
                const SizedBox(height: AppSpacing.xs),
                // A long name shrinks a little rather than losing its end.
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      isAdd ? 'New' : label,
                      maxLines: 1,
                      style: AppTypography.label.copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: selected || isAdd
                            ? palette.accentText
                            : palette.ink,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 3×4 keys: 1–9, then '.', 0 and backspace. Long-press backspace to clear.
/// Each key is a round pill on the quiet fill, so it reads as a keypad rather
/// than loose text.
class _Numpad extends StatelessWidget {
  const _Numpad({required this.onKey, required this.onClear});

  final ValueChanged<String> onKey;
  final VoidCallback onClear;

  static const _rows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['.', '0', backspaceKey],
  ];

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      spacing: AppSpacing.sm,
      children: [
        for (final row in _rows)
          Row(
            spacing: AppSpacing.sm,
            children: [
              for (final key in row)
                Expanded(
                  child: TextButton(
                    onPressed: () => onKey(key),
                    onLongPress: key == backspaceKey ? onClear : null,
                    style: TextButton.styleFrom(
                      minimumSize: const Size.fromHeight(
                        AppSpacing.minTouchTarget,
                      ),
                      backgroundColor: palette.subtle,
                      foregroundColor: palette.ink,
                      shape: const StadiumBorder(),
                    ),
                    child: key == backspaceKey
                        ? Icon(
                            Icons.backspace_outlined,
                            size: 22,
                            color: palette.muted,
                            semanticLabel: 'Delete',
                          )
                        : Text(
                            key,
                            style: AppTypography.title.copyWith(
                              color: palette.ink,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

/// Name a new subcategory under [group] for the whole workspace (the web lists
/// it too); pops with the saved name.
class _AddSubDialog extends ConsumerStatefulWidget {
  const _AddSubDialog({required this.group});
  final String group;

  @override
  ConsumerState<_AddSubDialog> createState() => _AddSubDialogState();
}

class _AddSubDialogState extends ConsumerState<_AddSubDialog> {
  final _name = TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await ref
          .read(customSubcategoriesProvider.notifier)
          .add(widget.group, _name.text);
      if (mounted) Navigator.of(context).pop(saved);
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
      title: Text('New subcategory in ${widget.group}'),
      content: TextField(
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        maxLength: 40,
        onSubmitted: (_) => _busy ? null : _add(),
        decoration: InputDecoration(
          labelText: 'Name',
          hintText: 'e.g. Tea, Bus ticket',
          errorText: _error,
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _busy ? null : _add,
          child: Text(_busy ? 'Adding…' : 'Add'),
        ),
      ],
    );
  }
}
