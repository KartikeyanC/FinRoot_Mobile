import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../design/design.dart';
import '../../../domain/constants.dart';
import '../../quick_add/data/custom_categories.dart';
import '../../quick_add/domain/expense_subcategories.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/budget_providers.dart';
import '../data/category_buckets.dart';
import '../domain/budget_buckets.dart';

Future<void> openCategoryBuckets(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const CategoryBucketsScreen()));

/// Picks the jar [category] counts in, for the whole workspace.
Future<void> openBucketPicker(
  BuildContext context, {
  required String category,
  required String current,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _BucketSheet(category: category, current: current),
);

/// Budget → What counts where: the jar each expense category is counted in.
/// The same choices as the web's Budget page, shared by the whole workspace.
class CategoryBucketsScreen extends ConsumerWidget {
  const CategoryBucketsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final choices = ref.watch(categoryBucketsProvider).value ?? const {};
    final custom =
        ref.watch(customExpenseCategoriesProvider).value ?? const <String>[];
    final rows = ref.watch(budgetSpendRowsProvider).value ?? const [];
    final canEdit = ref.watch(currentRoleProvider)?.canWrite ?? false;

    final web = [
      for (final g in kExpenseGroups)
        if (!kExpenseCategories.contains(g.name)) g.name,
    ];
    final builtIn = {...kExpenseCategories, ...web};
    // Their own, plus any other name already in the ledger.
    final yours = [
      for (final c in {
        ...custom,
        ...choices.keys,
        for (final r in rows) r.category,
      })
        if (c.isNotEmpty && !builtIn.contains(c)) c,
    ];

    final sections = [
      if (yours.isNotEmpty) ('Your categories', yours),
      ('Categories', kExpenseCategories),
      ('Used on the website', web),
    ];

    return AppPage(
      title: 'What counts where',
      padBody: false,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          AppSpacing.xs,
          AppSpacing.screenGutter,
          AppSpacing.huge,
        ),
        children: [
          Text(
            'Choose the jar each expense category is counted in, Needs '
            'included. It applies to past entries too, and to everyone in '
            'this workspace, on the phone and the web. Spending shows once '
            'that jar has an amount.'
            '${canEdit ? '' : ' Only the owner or an admin can change this.'}',
            style: AppTypography.body.copyWith(color: context.palette.muted),
          ),
          for (final (title, names) in sections) ...[
            SectionTitle(title),
            for (final name in names)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: ListRow(
                  key: Key('bucket-for-$name'),
                  title: name,
                  subtitle: 'Counts in ${bucketForCategory(name, choices)}',
                  chevron: canEdit,
                  onTap: canEdit
                      ? () => openBucketPicker(
                          context,
                          category: name,
                          current: bucketForCategory(name, choices),
                        )
                      : null,
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _BucketSheet extends ConsumerStatefulWidget {
  const _BucketSheet({required this.category, required this.current});
  final String category;
  final String current;

  @override
  ConsumerState<_BucketSheet> createState() => _BucketSheetState();
}

class _BucketSheetState extends ConsumerState<_BucketSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _pick(String bucket) async {
    final navigator = Navigator.of(context);
    if (bucket == widget.current) return navigator.pop();
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(categoryBucketsProvider.notifier)
          .setBucket(widget.category, bucket);
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text('${widget.category} now counts in $bucket')),
      );
    } on Failure catch (f) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = f.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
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
            '${widget.category} counts in',
            style: AppTypography.title.copyWith(color: context.palette.ink),
          ),
          const SizedBox(height: AppSpacing.sm),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final b in kBudgetBuckets)
                  ListTile(
                    key: Key('pick-bucket-$b'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(b),
                    trailing: b == widget.current
                        ? Icon(
                            Icons.check_rounded,
                            color: context.finance.brandText,
                          )
                        : null,
                    enabled: !_busy,
                    onTap: () => _pick(b),
                  ),
              ],
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              _error!,
              style: AppTypography.body.copyWith(color: context.finance.danger),
            ),
          ],
        ],
      ),
    );
  }
}
