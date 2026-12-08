import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../design/design.dart';
import '../../../domain/constants.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/merchant_providers.dart';
import '../domain/merchant_engine.dart';
import '../domain/phone_categories.dart';

const _kindLabel = {
  MerchantRuleKind.contains: 'Note contains',
  MerchantRuleKind.payee: 'Payee is exactly',
  MerchantRuleKind.vpa: 'UPI ID is',
};

/// Settings → Merchant rules (R2, #15, #18): the workspace's own "this payee
/// goes in that category" rules, learnt from "Always" after a save or added
/// here. They come before the built-in shops. Shared by everyone in the
/// workspace, web and phone; only an owner or admin may change them (the web's
/// `MerchantRulesCard`).
class MerchantRulesScreen extends ConsumerStatefulWidget {
  const MerchantRulesScreen({super.key});

  @override
  ConsumerState<MerchantRulesScreen> createState() =>
      _MerchantRulesScreenState();
}

class _MerchantRulesScreenState extends ConsumerState<MerchantRulesScreen> {
  String _query = '';

  @override
  void initState() {
    super.initState();
    // The old per-phone Scan & pay memory shows up here as rules, once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(shopMemoryMigratorProvider).run();
    });
  }

  Future<void> _edit(MerchantRule? rule) async {
    final saved = await showModalBottomSheet<MerchantRule>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _RuleEditor(rule: rule),
    );
    if (saved == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(merchantRulesWriterProvider).put(saved);
      messenger.showSnackBar(
        SnackBar(content: Text(rule == null ? 'Rule added' : 'Rule updated')),
      );
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'The rule wasn\'t saved.${e is Failure ? ' ${e.message}' : ''}',
          ),
        ),
      );
    }
  }

  Future<void> _delete(MerchantRule rule) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(merchantRulesWriterProvider).delete(rule.id);
      messenger.showSnackBar(const SnackBar(content: Text('Rule deleted')));
    } on Object catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'The rule wasn\'t deleted.${e is Failure ? ' ${e.message}' : ''}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final rules = ref.watch(merchantRulesProvider);
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? false;
    final palette = context.palette;
    final q = _query.trim().toLowerCase();
    final shown = [
      for (final r in rules.reversed) // newest first
        if (q.isEmpty ||
            (r.name ?? '').toLowerCase().contains(q) ||
            r.patterns.any((p) => p.contains(q)) ||
            categoryLabel(r.category, r.subcategory).toLowerCase().contains(q))
          r,
    ];
    return AppPage(
      title: 'Merchant rules',
      subtitle: 'Where a payee\'s spending goes',
      actions: [
        if (canWrite)
          IconButton(
            key: const Key('merchant-rules-add'),
            tooltip: 'Add rule',
            icon: const Icon(Icons.add_rounded),
            onPressed: () => _edit(null),
          ),
      ],
      body: ListView(
        padding: const EdgeInsets.only(top: AppSpacing.md, bottom: 96),
        children: [
          Text(
            'Tried before the 300 built-in shops. Answer "Always" after '
            'changing a category and a rule appears here. Shared by everyone '
            'in this workspace, on the web and the phone app.'
            '${canWrite ? '' : ' Only an owner or admin can change them.'}',
            style: AppTypography.label.copyWith(color: palette.muted),
          ),
          const SizedBox(height: AppSpacing.md),
          if (rules.length > 8) ...[
            TextField(
              key: const Key('merchant-rules-search'),
              decoration: const InputDecoration(
                hintText: 'Search rules',
                prefixIcon: Icon(Icons.search_outlined),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          if (rules.isEmpty)
            Text(
              'No rules yet.',
              style: AppTypography.body.copyWith(color: palette.muted),
            ),
          for (final r in shown)
            Padding(
              key: ValueKey('merchant-rule-${r.id}'),
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: ListRow(
                icon: Icons.storefront_outlined,
                title: r.name ?? (r.patterns.isEmpty ? '' : r.patterns.first),
                subtitle:
                    '${_kindLabel[r.kind]} ${r.patterns.join(', ')} → '
                    '${categoryLabel(r.category, r.subcategory)}'
                    '${r.type == null ? '' : ' · ${r.type!.name} only'}',
                onTap: canWrite ? () => _edit(r) : null,
                trailing: canWrite
                    ? IconButton(
                        tooltip: 'Delete ${r.name ?? r.patterns.first}',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: () => _delete(r),
                      )
                    : null,
              ),
            ),
        ],
      ),
    );
  }
}

/// Add or edit one rule; pops the rule to save.
class _RuleEditor extends StatefulWidget {
  const _RuleEditor({this.rule});
  final MerchantRule? rule;

  @override
  State<_RuleEditor> createState() => _RuleEditorState();
}

class _RuleEditorState extends State<_RuleEditor> {
  late MerchantRuleKind _kind;
  late final TextEditingController _patterns;
  late final TextEditingController _name;

  /// Null = either.
  late TxnType? _type;
  late String _category;
  String? _sub;

  @override
  void initState() {
    super.initState();
    final r = widget.rule;
    _kind = r?.kind ?? MerchantRuleKind.contains;
    _patterns = TextEditingController(text: r?.patterns.join(', ') ?? '');
    _name = TextEditingController(text: r?.name ?? '');
    _type = r == null ? TxnType.expense : r.type;
    _category = r?.category ?? kExpenseGroups.first.name;
    _sub = r?.subcategory;
    _patterns.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _patterns.dispose();
    _name.dispose();
    super.dispose();
  }

  bool get _isIncome => _type == TxnType.income;

  List<String> get _categories => [
    if (_isIncome)
      ...kIncomeCategories
    else
      for (final g in kExpenseGroups) g.name,
    // A stored category the lists don't know (custom) stays choosable.
    if (!(_isIncome
        ? kIncomeCategories.contains(_category)
        : kExpenseGroups.any((g) => g.name == _category)))
      _category,
  ];

  List<String> get _subs {
    if (_isIncome) return const [];
    for (final g in kExpenseGroups) {
      if (g.name == _category) return g.subs;
    }
    return const [];
  }

  void _setType(TxnType? type) {
    final fits = type == TxnType.income
        ? kIncomeCategories.contains(_category)
        : kExpenseGroups.any((g) => g.name == _category);
    setState(() {
      _type = type;
      if (!fits) {
        _category = type == TxnType.income
            ? kIncomeCategories.first
            : kExpenseGroups.first.name;
      }
      if (!fits || type == TxnType.income) _sub = null;
    });
  }

  void _save() {
    final patterns = parsePatterns(_patterns.text);
    if (patterns.isEmpty) return;
    final r = widget.rule;
    final name = _name.text.trim();
    Navigator.of(context).pop(
      MerchantRule(
        id: r?.id ?? newMerchantRuleId(),
        kind: _kind,
        patterns: patterns,
        name: name.isEmpty ? null : name,
        type: _type,
        category: _category,
        subcategory: _isIncome ? null : _sub,
        hits: r?.hits ?? 0,
        updatedAt: DateTime.now().toUtc().toIso8601String(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final subs = _subs;
    final ready = parsePatterns(_patterns.text).isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.xl,
        right: AppSpacing.xl,
        top: AppSpacing.xs,
        bottom: MediaQuery.viewInsetsOf(context).bottom + AppSpacing.xl,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.rule == null ? 'Add rule' : 'Edit rule',
              style: AppTypography.title.copyWith(color: palette.ink),
            ),
            const SizedBox(height: AppSpacing.lg),
            DropdownButtonFormField<MerchantRuleKind>(
              key: const Key('rule-kind'),
              initialValue: _kind,
              decoration: const InputDecoration(labelText: 'Match when'),
              items: [
                for (final k in _kindLabel.keys)
                  DropdownMenuItem(value: k, child: Text(_kindLabel[k]!)),
              ],
              onChanged: (v) => setState(() => _kind = v ?? _kind),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('rule-patterns'),
              controller: _patterns,
              decoration: InputDecoration(
                labelText: _kind == MerchantRuleKind.vpa ? 'UPI IDs' : 'Words',
                hintText: _kind == MerchantRuleKind.vpa
                    ? 'shop@okaxis'
                    : 'sri sai stores, sai stores',
                helperText: 'Separate several with commas.',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            TextField(
              key: const Key('rule-name'),
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Show the payee as (optional)',
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<TxnType?>(
              key: const Key('rule-type'),
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'For'),
              items: const [
                DropdownMenuItem(
                  value: TxnType.expense,
                  child: Text('Expenses'),
                ),
                DropdownMenuItem(value: TxnType.income, child: Text('Income')),
                DropdownMenuItem(child: Text('Either')),
              ],
              onChanged: _setType,
            ),
            const SizedBox(height: AppSpacing.md),
            DropdownButtonFormField<String>(
              key: ValueKey('rule-category-$_type'),
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Category'),
              items: [
                for (final c in _categories)
                  DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() {
                _category = v ?? _category;
                _sub = null;
              }),
            ),
            if (subs.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.md),
              DropdownButtonFormField<String?>(
                key: ValueKey('rule-sub-$_category'),
                initialValue: subs.contains(_sub) ? _sub : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Subcategory'),
                items: [
                  const DropdownMenuItem<String?>(child: Text('None')),
                  for (final s in subs)
                    DropdownMenuItem<String?>(value: s, child: Text(s)),
                ],
                onChanged: (v) => setState(() => _sub = v),
              ),
            ],
            const SizedBox(height: AppSpacing.xl),
            FilledButton(
              key: const Key('rule-save'),
              onPressed: ready ? _save : null,
              child: Text(widget.rule == null ? 'Add rule' : 'Save rule'),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
          ],
        ),
      ),
    );
  }
}
