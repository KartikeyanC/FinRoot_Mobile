import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design/design.dart';
import '../../workspace/application/workspace_providers.dart';
import '../domain/holding_accounts.dart';

/// Blue, amber, magenta: told apart by colour-blind readers in any pairing
/// (a private account may leave any two side by side), and clear of the green
/// and red that mean profit and loss. Later accounts and Other are grey; the
/// name is always written next to the colour.
const _accountColors = [
  Color(0xFF3B82D9),
  Color(0xFFC98500),
  Color(0xFFC2417F),
];

/// [account]'s colour, by its place among [accounts] (every account, private
/// ones too), so locking one never repaints the others.
Color accountColor(
  BuildContext context,
  String account,
  List<String> accounts,
) {
  final i = accounts.indexOf(account);
  return account == kOtherAccount || i < 0 || i >= _accountColors.length
      ? context.palette.faint
      : _accountColors[i];
}

/// One account in the chart: its whole-number share and its value in words.
typedef AccountShare = ({
  String account,
  Color color,
  int percent,
  String amount,
  bool private,
});

class AccountDot extends StatelessWidget {
  const AccountDot(this.color, {super.key});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(3),
    ),
  );
}

/// Import, already set to [broker]: the holdings file then goes into that
/// demat account without picking the broker again.
String importRouteFor(String broker) =>
    Uri(path: '/import', queryParameters: {'broker': broker}).toString();

/// How the money splits between demat accounts: one bar, and under it each
/// account's name, share and value. A tap on either picks that account; a
/// second tap, or All accounts, goes back. A picked account has an Import
/// button that brings its holdings file straight into it.
class AccountSharesChart extends ConsumerWidget {
  const AccountSharesChart({
    super.key,
    required this.title,
    required this.shares,
    required this.selected,
    required this.onSelected,
  });

  final String title;
  final List<AccountShare> shares;

  /// The picked account, or null for all.
  final String? selected;
  final ValueChanged<String?> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? true;
    final label = AppTypography.label.copyWith(
      color: palette.muted,
      fontSize: 13,
      fontWeight: FontWeight.w500,
    );
    bool faded(String a) => selected != null && selected != a;
    void pick(String a) => onSelected(selected == a ? null : a);
    final drawn = [
      for (final s in shares)
        if (s.percent > 0) s,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 32,
          child: Row(
            children: [
              Expanded(child: Text(title, style: label)),
              if (selected case final picked? when canWrite)
                TextButton.icon(
                  key: const Key('import-account'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                  ),
                  onPressed: () => context.push(importRouteFor(picked)),
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: Text(
                    'Import',
                    semanticsLabel:
                        'Import holdings into ${accountLabel(picked)}',
                  ),
                ),
              if (selected != null)
                TextButton(
                  key: const Key('all-accounts'),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                  ),
                  onPressed: () => onSelected(null),
                  child: const Text('All accounts'),
                ),
            ],
          ),
        ),
        if (drawn.isNotEmpty)
          // The legend below says the same in words and takes the taps that
          // count for a screen reader.
          ExcludeSemantics(
            child: Row(
              spacing: 2,
              children: [
                for (final s in drawn)
                  Expanded(
                    flex: s.percent,
                    child: GestureDetector(
                      key: Key('share-bar-${s.account}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => pick(s.account),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Container(
                          height: 16,
                          decoration: BoxDecoration(
                            color: s.color.withValues(
                              alpha: faded(s.account) ? 0.28 : 1,
                            ),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        LayoutBuilder(
          builder: (context, c) {
            final columns = shares.length < 3 ? shares.length : 3;
            final width =
                (c.maxWidth - AppSpacing.xs * (columns - 1)) / columns;
            return Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final s in shares)
                  SizedBox(
                    width: width,
                    child: _Legend(
                      share: s,
                      selected: selected == s.account,
                      faded: faded(s.account),
                      onTap: () => pick(s.account),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.share,
    required this.selected,
    required this.faded,
    required this.onTap,
  });

  final AccountShare share;
  final bool selected;
  final bool faded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final name = accountLabel(share.account);
    final ink = faded ? palette.muted : palette.ink;
    return Semantics(
      button: true,
      selected: selected,
      label:
          '$name, ${share.percent}%, ${share.amount}'
          '${share.private ? ', private' : ''}',
      excludeSemantics: true,
      child: Material(
        color: selected ? palette.tint : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: selected
              ? BorderSide(color: palette.accent, width: 2)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('share-${share.account}'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    AccountDot(share.color.withValues(alpha: faded ? 0.45 : 1)),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label.copyWith(
                          color: ink,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (share.private) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.lock_outline_rounded, size: 13, color: ink),
                    ],
                  ],
                ),
                Text(
                  '${share.percent}%',
                  style: AppTypography.bodyStrong.copyWith(
                    color: ink,
                    fontSize: 17,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    share.amount,
                    style: AppTypography.label.copyWith(
                      color: palette.muted,
                      fontSize: 13,
                      fontFeatures: const [FontFeature.tabularFigures()],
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
