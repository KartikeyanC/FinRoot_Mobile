import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/error/failure.dart';
import '../../../design/design.dart';
import '../application/bucket_lists.dart';
import '../data/category_buckets.dart';
import '../data/custom_budgets.dart';
import '../data/subcategory_buckets.dart';
import '../domain/budget_buckets.dart';
import '../domain/needs_wants_guide.dart';
import '../domain/subcategory_buckets.dart';

/// Everything that counts in another jar, to move into [bucket]. It stays open
/// after a pick: sorting out a jar usually means moving several things.
class AddToBucketScreen extends ConsumerStatefulWidget {
  const AddToBucketScreen({super.key, required this.bucket});
  final String bucket;

  @override
  ConsumerState<AddToBucketScreen> createState() => _AddToBucketScreenState();
}

class _AddToBucketScreenState extends ConsumerState<AddToBucketScreen> {
  final _search = TextEditingController();

  /// One change at a time: each rewrites a whole setting.
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _add(String category, String? sub) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    var said =
        '${sub ?? category} now counts in ${ref.bucketName(widget.bucket)}';
    try {
      if (sub != null) {
        await ref
            .read(subcategoryBucketsProvider.notifier)
            .setBucket(category, sub, widget.bucket);
      } else {
        await ref
            .read(categoryBucketsProvider.notifier)
            .setBucket(category, widget.bucket);
      }
    } on Failure catch (f) {
      said = f.message;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said)));
  }

  @override
  Widget build(BuildContext context) {
    final choices = ref.watch(categoryBucketsProvider).value ?? const {};
    final subChoices = ref.watch(subcategoryBucketsProvider).value ?? const {};
    final lists = ref.watch(bucketListsProvider);
    final palette = context.palette;
    final label = ref.bucketName(widget.bucket);
    final q = _search.text.trim().toLowerCase();

    // Transport and Travel share one list, so each subcategory shows once.
    final shown = <(String, String)>{};
    final groups = [
      for (final s in lists.sections)
        for (final name in s.names)
          () {
            final from = bucketForCategory(name, choices);
            final group = subGroupFor(name);
            final all = lists.subs[name] ?? const <String>[];
            final nameHit = name.toLowerCase().contains(q);
            return (
              name: name,
              from: from == widget.bucket || !nameHit ? null : from,
              // One with a jar of its own stays there when its category moves.
              partly: all.any((s) => subChoices[group]?[s] != null),
              subs: [
                for (final sub in all)
                  if (bucketForSub(name, sub, choices, subChoices) case final b
                      when b != widget.bucket &&
                          (nameHit || sub.toLowerCase().contains(q)) &&
                          shown.add((group, sub)))
                    (name: sub, from: b),
              ],
              hasSubs: all.isNotEmpty,
            );
          }(),
    ].where((g) => g.from != null || g.subs.isNotEmpty).toList();

    OutlineInputBorder border(Color c) => OutlineInputBorder(
      borderRadius: AppRadius.chip,
      borderSide: BorderSide(color: c),
    );

    return AppPage(
      title: 'Add to $label',
      padBody: false,
      header: TextField(
        key: const Key('add-to-bucket-search'),
        controller: _search,
        onChanged: (_) => setState(() {}),
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: 'Search categories and subcategories',
          prefixIcon: const Icon(Icons.search_outlined),
          filled: true,
          fillColor: palette.card,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: 12,
          ),
          enabledBorder: border(palette.line),
          focusedBorder: border(palette.accent),
          border: border(palette.line),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          AppSpacing.xs,
          AppSpacing.screenGutter,
          AppSpacing.huge,
        ),
        children: [
          Text(
            groups.isEmpty
                ? 'Nothing by that name counts elsewhere.'
                : 'Pick a whole category or one subcategory. It then counts in '
                      '$label only.',
            style: AppTypography.body.copyWith(color: palette.muted),
          ),
          for (final g in groups) ...[
            SectionTitle(g.name),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  if (g.from != null)
                    _PickRow(
                      key: Key('add-${g.name}'),
                      title: g.partly
                          ? 'Rest of ${g.name}'
                          : g.hasSubs
                          ? 'All of ${g.name}'
                          : g.name,
                      strong: true,
                      from: g.from!,
                      onTap: _busy ? null : () => _add(g.name, null),
                    ),
                  for (final s in g.subs)
                    _PickRow(
                      key: Key('add-sub-${s.name}'),
                      title: s.name,
                      from: s.from,
                      usual:
                          usualBucket(subGroupFor(g.name), s.name) ==
                          widget.bucket,
                      onTap: _busy ? null : () => _add(g.name, s.name),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PickRow extends ConsumerWidget {
  const _PickRow({
    super.key,
    required this.title,
    required this.from,
    required this.onTap,
    this.strong = false,
    this.usual = false,
  });

  final String title;
  final String from;
  final VoidCallback? onTap;
  final bool strong;

  /// The reference list puts it in the jar being added to.
  final bool usual;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    return ListTile(
      title: Text(
        title,
        style: (strong ? AppTypography.bodyStrong : AppTypography.body)
            .copyWith(color: palette.ink, fontSize: 15),
      ),
      subtitle: Text.rich(
        TextSpan(
          children: [
            if (usual)
              TextSpan(
                text: 'Usually here · ',
                style: TextStyle(
                  color: context.finance.brandText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            TextSpan(text: 'Now in ${ref.bucketName(from)}'),
          ],
        ),
        style: AppTypography.label.copyWith(
          color: palette.muted,
          fontWeight: FontWeight.w500,
        ),
      ),
      trailing: Icon(Icons.add_rounded, color: palette.accent),
      onTap: onTap,
    );
  }
}
