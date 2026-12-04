import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../design/design.dart';
import '../data/category_buckets.dart';
import '../data/custom_budgets.dart';
import '../data/subcategory_buckets.dart';
import '../domain/subcategory_buckets.dart';

/// Picks the jar [category] counts in, for the whole workspace.
Future<void> openBucketPicker(
  BuildContext context, {
  required String category,
  required String current,
}) => _open(context, _BucketSheet(category: category, current: current));

/// Picks the jar one subcategory counts in. [own] is the one it was given, or
/// null while it follows [category], which counts in [categoryBucket].
Future<void> openSubBucketPicker(
  BuildContext context, {
  required String category,
  required String categoryBucket,
  required String sub,
  required String? own,
}) => _open(
  context,
  _BucketSheet(
    category: category,
    sub: sub,
    current: own,
    categoryBucket: categoryBucket,
  ),
);

Future<void> _open(BuildContext context, Widget sheet) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => sheet,
    );

class _BucketSheet extends ConsumerStatefulWidget {
  const _BucketSheet({
    required this.category,
    required this.current,
    this.sub,
    this.categoryBucket,
  });
  final String category;

  /// Set when a subcategory is being placed, not [category] itself.
  final String? sub;

  /// Null: the subcategory follows its category.
  final String? current;
  final String? categoryBucket;

  @override
  ConsumerState<_BucketSheet> createState() => _BucketSheetState();
}

class _BucketSheetState extends ConsumerState<_BucketSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _pick(String? bucket) async {
    final navigator = Navigator.of(context);
    if (bucket == widget.current) return navigator.pop();
    final messenger = ScaffoldMessenger.of(context);
    final sub = widget.sub;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (sub != null) {
        await ref
            .read(subcategoryBucketsProvider.notifier)
            .setBucket(widget.category, sub, bucket);
      } else {
        await ref
            .read(categoryBucketsProvider.notifier)
            .setBucket(widget.category, bucket!);
      }
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            '${sub ?? widget.category} now counts in '
            '${ref.bucketName(bucket ?? widget.categoryBucket!)}',
          ),
        ),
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
    final from = widget.categoryBucket;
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
            '${widget.sub ?? widget.category} counts in',
            style: AppTypography.title.copyWith(color: context.palette.ink),
          ),
          const SizedBox(height: AppSpacing.sm),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                if (from != null)
                  _option(
                    const Key('pick-bucket-follow'),
                    'Same as ${widget.category} (${ref.bucketName(from)})',
                    null,
                  ),
                for (final b in bucketsNeedsFirst(
                  ref.watch(customBudgetsProvider),
                ))
                  _option(Key('pick-bucket-$b'), ref.bucketName(b), b),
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

  Widget _option(Key key, String label, String? bucket) => ListTile(
    key: key,
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    selected: bucket == widget.current,
    selectedColor: context.palette.ink,
    trailing: bucket == widget.current
        ? Icon(Icons.check_rounded, color: context.finance.brandText)
        : null,
    enabled: !_busy,
    onTap: () => _pick(bucket),
  );
}
