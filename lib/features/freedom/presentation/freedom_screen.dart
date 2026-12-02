import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/money/money_format.dart';
import '../../../design/design.dart';
import '../../../domain/constants.dart';
import '../../accounts/presentation/wealth_kit.dart';
import '../../debts/debts.dart';
import '../../income/income_data.dart';
import '../../investments/application/investments_providers.dart';
import '../../menus/application/menu_providers.dart';
import '../../menus/presentation/menu_locked_view.dart';
import '../../net_worth/application/net_worth_providers.dart';
import '../../privacy/income_privacy.dart';
import '../../privacy/investment_privacy.dart';
import '../../summary/application/summary_providers.dart';
import '../../workspace/application/workspace_providers.dart';
import '../application/freedom_providers.dart';
import '../domain/freedom.dart';
import 'freedom_plan_sheet.dart';

/// Freedom — how much is enough, and how long the money lasts. The web has
/// the same page. Opens with the Net Worth menu: it is the same balance sheet,
/// read against spending.
class FreedomScreen extends ConsumerWidget {
  const FreedomScreen({super.key});

  static const route = '/freedom';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(menuStatusProvider(FeatureMenu.netWorth)) ==
        MenuStatus.locked) {
      return const AppPage(
        title: 'Freedom',
        body: MenuLockedView(
          feature: 'Freedom',
          icon: Icons.wb_twilight_outlined,
        ),
      );
    }
    final view = ref.watch(freedomViewProvider);

    return AppPage(
      title: 'Freedom',
      subtitle: 'How much is enough, and how long it lasts',
      padBody: false,
      actions: const [IncomePrivacyButton()],
      body: RefreshIndicator(
        onRefresh: () async {
          ref
            ..invalidate(workspaceSummaryProvider)
            ..invalidate(allInvestmentsProvider)
            ..invalidate(debtsProvider)
            ..invalidate(netWorthEntriesProvider)
            ..invalidate(incomeStreamsProvider)
            ..invalidate(freedomPlanProvider);
        },
        child: view.loading ? const LoadingView() : _Body(view),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body(this.v);
  final FreedomView v;

  static String _list(List<String> names) => names.length < 2
      ? names.join()
      : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;
    final x = v.figures;
    final plan = v.plan;
    final masked = ref.watch(incomePrivacyProvider).masked;
    // The eye on Investments hides every amount here too.
    final m = amountMask(ref, mask: kIncomeMask);
    String money(double v) => m(MoneyFormat.compact(v));
    final canWrite = ref.watch(currentRoleProvider)?.canWrite ?? false;
    final muted = AppTypography.body.copyWith(color: palette.muted);
    void edit() => openFreedomPlanSheet(
      context,
      plan: plan,
      average: v.average,
    );
    String whole(num n) =>
        n == n.roundToDouble() ? n.toStringAsFixed(0) : n.toString();
    final months = whole(plan.emergencyMonths);

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenGutter,
        AppSpacing.xs,
        AppSpacing.screenGutter,
        AppSpacing.huge,
      ),
      children: [
        if (v.failed.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: AppCard(
              child: Text(
                'Couldn’t read your ${_list(v.failed)}, so the figures below '
                'leave that out. Pull down to try again.',
                style: AppTypography.body.copyWith(
                  color: context.finance.danger,
                ),
              ),
            ),
          ),
        MetricCard(
          key: const Key('freedom-number'),
          eyebrow: 'Your freedom number',
          figure: x.known
              ? money(x.target)
              : MoneyFormat.blank,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: x.known
                ? [
                    Semantics(
                      label:
                          'Progress to your freedom number: '
                          '${formatShare(x.progress)}',
                      child: ExcludeSemantics(
                        child: SlimBar(
                          value: x.progress,
                          color: palette.accent,
                          height: 10,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      '${formatShare(x.progress)} there, with '
                      '${money(x.counted)}',
                      style: AppTypography.bodyStrong.copyWith(
                        color: palette.ink,
                      ),
                    ),
                    Text(
                      x.gap > 0
                          ? '${money(x.gap)} to go'
                          : 'You have reached it',
                      style: muted,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      '${money(x.monthly)} a month × 12 × '
                      '${whole(plan.multiple)} years. '
                      '${x.source == SpendSource.typed ? 'The monthly figure is the one in your plan.' : 'The monthly figure is the average of your last '
                                '${v.average.months} full '
                                '${v.average.months == 1 ? 'month' : 'months'} with expenses.'}',
                      style: muted,
                    ),
                    if (x.source == SpendSource.average &&
                        v.average.months < 3) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'That is a short history, so expect this to move. '
                        'Typing your usual monthly spending in Your plan gives '
                        'a steadier figure.',
                        style: muted,
                      ),
                    ],
                    if (x.source == SpendSource.average &&
                        v.monthlyEmis > 0) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'Your loans have EMIs of '
                        '${money(v.monthlyEmis)} a month. Marking '
                        'an EMI paid doesn’t add an expense, so if you don’t '
                        'log them as expenses too, type a monthly figure that '
                        'includes them.',
                        style: muted,
                      ),
                    ],
                  ]
                : [
                    Text(
                      canWrite
                          ? 'FinRoot needs to know what a month costs you. Type '
                                'your monthly spending, or come back after one '
                                'full month of expenses.'
                          : 'FinRoot needs to know what a month costs you. '
                                'Come back after one full month of expenses, or '
                                'ask the workspace owner or an admin to type it.',
                      style: muted,
                    ),
                    if (canWrite) ...[
                      const SizedBox(height: AppSpacing.md),
                      FilledButton(
                        key: const Key('freedom-type-spend'),
                        onPressed: edit,
                        child: const Text('Type your monthly spending'),
                      ),
                    ],
                  ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        _Answer(
          key: const Key('freedom-passive'),
          title: 'Passive income covers',
          figure: masked
              ? kIncomeMask
              : x.passiveCover == null
              ? MoneyFormat.blank
              : formatShare(x.passiveCover!),
          share: masked ? null : x.passiveCover,
          lines: [
            if (masked)
              'Income is hidden. Tap the eye at the top to see this.'
            else if (v.passive > 0)
              '${money(v.passive)} a month from rent, interest '
                  'and other passive streams'
                  '${x.known ? ', against ${money(x.monthly)} of spending.' : '.'}'
            else
              'No passive income yet. Add rent, interest or dividends as a '
                  'passive stream in Income.',
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _Answer(
          key: const Key('freedom-emergency-card'),
          title: 'Emergency fund',
          figure: x.emergencyMonths == null
              ? MoneyFormat.blank
              : formatMonths(x.emergencyMonths!),
          share: x.known ? x.safe / x.emergencyTarget : null,
          lines: [
            '${money(x.safe)} in accounts and deposits.',
            if (x.known)
              x.emergencyGap > 0
                  ? '${money(x.emergencyGap)} short of your '
                        '$months-month target.'
                  : 'Your $months-month target of '
                        '${money(x.emergencyTarget)} is covered.',
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        _Answer(
          key: const Key('freedom-runway'),
          title: 'Without any income',
          figure: x.runwayMonths == null
              ? MoneyFormat.blank
              : formatMonths(x.runwayMonths!),
          share: null,
          lines: [
            'How long ${money(x.usable)} would last: accounts, '
                'deposits and investments you could sell, at today’s value.',
            'Provident fund and property are left out.',
          ],
        ),
        const SectionTitle('What counts toward it'),
        AppCard(
          child: Column(
            children: [
              for (final k in MoneyKind.values)
                _CountRow(
                  k == MoneyKind.property && !plan.countProperty
                      ? '${k.label} (not counted)'
                      : k.label,
                  money(v.assets[k] ?? 0),
                  faded: k == MoneyKind.property && !plan.countProperty,
                ),
              _CountRow(
                'Less what you owe',
                money(-x.loansCounted),
                note: !plan.countProperty && v.loans.home > 0
                    ? 'Home loans of ${money(v.loans.home)} are '
                          'left out, like the home.'
                    : null,
              ),
              _CountRow('Counted', money(x.counted), bold: true),
            ],
          ),
        ),
        const SectionTitle('Your plan'),
        ListRow(
          key: const Key('freedom-plan-row'),
          icon: Icons.tune_rounded,
          title: '${whole(plan.multiple)} years of spending',
          titleMaxLines: 2,
          subtitle: '$months-month emergency fund',
          chevron: canWrite,
          onTap: canWrite ? edit : null,
        ),
        if (!canWrite) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Only the workspace owner or an admin can change this.',
            style: AppTypography.label.copyWith(color: palette.muted),
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
        Text(
          'A rule of thumb to plan with, not financial advice. It doesn’t '
          'forecast returns, tax or price rises, so come back to it as your '
          'spending changes.',
          style: AppTypography.label.copyWith(color: palette.muted),
        ),
      ],
    );
  }
}

class _Answer extends StatelessWidget {
  const _Answer({
    super.key,
    required this.title,
    required this.figure,
    required this.share,
    required this.lines,
  });

  final String title;
  final String figure;

  /// 0..1 for the bar; null draws none.
  final double? share;
  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return MetricCard(
      eyebrow: title,
      figure: figure,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (share != null) ...[
            Semantics(
              label: '$title: ${formatShare(share!)}',
              child: ExcludeSemantics(
                child: SlimBar(value: share!, color: palette.accent),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          for (final l in lines)
            Text(l, style: AppTypography.body.copyWith(color: palette.muted)),
        ],
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  const _CountRow(
    this.label,
    this.amount, {
    this.note,
    this.faded = false,
    this.bold = false,
  });

  final String label;
  final String amount;
  final String? note;
  final bool faded;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final style = (bold ? AppTypography.bodyStrong : AppTypography.body)
        .copyWith(color: faded ? palette.muted : palette.ink);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: style),
                if (note != null)
                  Text(
                    note!,
                    style: AppTypography.label.copyWith(color: palette.muted),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(
            amount,
            style: style.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
