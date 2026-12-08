import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/iphone.dart';
import '../../../design/design.dart';
import '../../../navigation/destinations.dart';
import '../../../navigation/pane_selection.dart';
import '../../../navigation/two_pane.dart';
import '../../accounts/presentation/accounts_screen.dart';
import '../../ask/application/ask_providers.dart';
import '../../ask/presentation/ask_screen.dart';
import '../../bank_sync/application/bank_sync_providers.dart';
import '../../bank_sync/presentation/bank_sync_screen.dart';
import '../../bill_pay/application/bill_pay_providers.dart';
import '../../bill_pay/presentation/pay_bills_screen.dart';
import '../../bill_scan/presentation/bill_scan_screen.dart';
import '../../billing/presentation/billing_screen.dart';
import '../../budget/presentation/budget_screen.dart';
import '../../calculator/presentation/calculator_screen.dart';
import '../../cards/presentation/cards_screen.dart';
import '../../credit/presentation/credit_screen.dart';
import '../../export/presentation/export_screen.dart';
import '../../freedom/presentation/freedom_screen.dart';
import '../../goals/presentation/goals_screen.dart';
import '../../import/presentation/import_screen.dart';
import '../../income/income_screen.dart';
import '../../insights/presentation/insights_screen.dart';
import '../../investments/presentation/investments_screen.dart';
import '../../investments/presentation/live_prices_screen.dart';
import '../../menus/application/menu_providers.dart';
import '../../net_worth/presentation/net_worth_screen.dart';
import '../../perks/presentation/perks_screen.dart';
import '../../qr_login/data/qr_login_gateway.dart';
import '../../qr_login/presentation/qr_login_screen.dart';
import '../../recurring/presentation/recurring_screen.dart';
import '../../refunds/application/refunds_providers.dart';
import '../../refunds/presentation/refunds_screen.dart';
import '../../reminders/presentation/reminders_screen.dart';
import '../../settings/presentation/settings_screen.dart';
import '../../spaces/application/spaces_providers.dart';
import '../../spaces/presentation/spaces_screen.dart';
import '../../split/presentation/split_with_friends_screen.dart';
import '../../split/presentation/who_owes_what_screen.dart';
import '../../trips/presentation/trip_list_screen.dart';
import '../../voice/presentation/voice_screen.dart';
import '../../workspace/presentation/workspace_screen.dart';
import 'workspace_row.dart';

/// "More" — secondary features via progressive disclosure (brief §5).
///
/// Entries whose feature is not in the workspace's effective menus
/// (`get_effective_menus`) render locked rather than hidden: a person who
/// expects a feature should see it is unavailable here, not wonder where it
/// went. No upgrade prompt yet — distinguishing a plan lock from an
/// owner-disabled menu is the billing phase's job (web `menuUpsell`).
///
/// Phone: grouped cards of tiles; tapping one pushes its route. Tablet
/// (expanded): the list and the chosen feature sit side by side in two panes
/// (M16).
class MoreScreen extends ConsumerWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final twoPane = AppBreakpoints.of(context).showsTwoPane;
    final selectedRoute = twoPane
        ? ref.watch(selectedMoreRouteProvider)
        : null;

    void openEntry(MoreEntry e, bool locked) {
      if (twoPane) {
        ref.read(selectedMoreRouteProvider.notifier).select(e.route);
      } else if (locked) {
        showLockedMoreEntry(context, e);
      } else {
        context.push(e.route);
      }
    }

    final list = _MoreList(
      selectedRoute: selectedRoute,
      onOpen: openEntry,
      showTitle: twoPane,
    );

    if (!twoPane) {
      return AppPage(
        title: 'More',
        subtitle: 'Everything else in your workspace',
        padBody: false,
        body: list,
      );
    }

    return Scaffold(
      backgroundColor: context.palette.page,
      body: SafeArea(
        bottom: false,
        child: TwoPane(
          list: list,
          detail: _MorePaneDetail(
            key: ValueKey(selectedRoute),
            route: selectedRoute!,
          ),
        ),
      ),
    );
  }
}

/// How the entries are grouped into cards, by route.
const _kMoreGroups = <(String, List<String>)>[
  (
    'Money',
    [
      '/accounts',
      CardsScreen.route,
      CreditScreen.route,
      PayBillsScreen.route,
      '/budget',
      '/goals',
      '/investments',
      '/live-prices',
      '/net-worth',
      FreedomScreen.route,
      SpacesScreen.route,
      '/debts',
      '/trips',
      '/who-owes-what',
      RefundsScreen.route,
      '/split',
    ],
  ),
  (
    'Plan ahead',
    ['/subscriptions', '/insurance', '/calendar', '/recurring', '/reminders'],
  ),
  (
    'Capture and tools',
    [
      AskScreen.route,
      BankSyncScreen.route,
      '/bill-scan',
      '/voice',
      '/detected-payments',
      '/insights',
      '/search',
      '/calculator',
      '/import',
      '/export',
    ],
  ),
  (
    'App',
    [
      '/workspace',
      QrLoginScreen.route,
      '/billing',
      PerksScreen.route,
      '/backup',
      '/settings',
    ],
  ),
];

/// The More entries to show: all of them, less "Sign in on a computer" until
/// the server side of QR sign-in is switched on ([qrLoginAvailableProvider]),
/// less Refunds until its tables answer ([refundsAvailableProvider]), less
/// Spaces until its tables answer and Ask FinRoot until its server function
/// is deployed (R8), and less Bank sync until aa-connect answers its ping
/// with ok and ready (R9), and less Pay bills until bbps does (R10). On
/// iPhone, the Android-only entries ([kAndroidOnlyRoutes]) are left out.
List<MoreEntry> shownMoreEntries(WidgetRef ref) {
  final qr = ref.watch(qrLoginAvailableProvider);
  final qrOn = qr is AsyncData<bool> && qr.value;
  final refundsOn = ref.watch(refundsAvailableProvider);
  final spacesOn = ref.watch(spacesAvailableProvider);
  final askOn = ref.watch(askAvailableProvider).value == true;
  final bankSyncOn = ref.watch(bankSyncAvailableProvider).value == true;
  final billPayOn = ref.watch(billPayAvailableProvider).value == true;
  return [
    for (final e in kMoreEntries)
      if ((qrOn || e.route != QrLoginScreen.route) &&
          (refundsOn || e.route != RefundsScreen.route) &&
          (spacesOn || e.route != SpacesScreen.route) &&
          (askOn || e.route != AskScreen.route) &&
          (bankSyncOn || e.route != BankSyncScreen.route) &&
          (billPayOn || e.route != PayBillsScreen.route) &&
          (!isIPhone || !kAndroidOnlyRoutes.contains(e.route)))
        e,
  ];
}

class _MoreList extends ConsumerWidget {
  const _MoreList({
    required this.selectedRoute,
    required this.onOpen,
    required this.showTitle,
  });

  final String? selectedRoute;
  final void Function(MoreEntry entry, bool locked) onOpen;
  final bool showTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = shownMoreEntries(ref);
    final grouped = <String>{for (final g in _kMoreGroups) ...g.$2};
    final others = [
      for (final e in shown)
        if (!grouped.contains(e.route)) e,
    ];
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.screenGutter,
        AppSpacing.sm,
        AppSpacing.screenGutter,
        AppSpacing.huge,
      ),
      children: [
        if (showTitle)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Semantics(
              header: true,
              child: Text(
                'More',
                style: AppTypography.display.copyWith(
                  color: context.palette.ink,
                ),
              ),
            ),
          ),
        const MoreWorkspaceRow(),
        for (final g in _kMoreGroups) ...[
          SectionTitle(g.$1),
          _MoreGroupCard(
            entries: [
              for (final route in g.$2)
                for (final e in shown)
                  if (e.route == route) e,
            ],
            selectedRoute: selectedRoute,
            onOpen: onOpen,
          ),
        ],
        if (others.isNotEmpty) ...[
          const SectionTitle('Other'),
          _MoreGroupCard(
            entries: others,
            selectedRoute: selectedRoute,
            onOpen: onOpen,
          ),
        ],
      ],
    );
  }
}

class _MoreGroupCard extends StatelessWidget {
  const _MoreGroupCard({
    required this.entries,
    required this.selectedRoute,
    required this.onOpen,
  });

  final List<MoreEntry> entries;
  final String? selectedRoute;
  final void Function(MoreEntry entry, bool locked) onOpen;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Column(
        children: [
          for (var i = 0; i < entries.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 72,
                endIndent: AppSpacing.lg,
                color: context.palette.line,
              ),
            _MoreTile(
              entry: entries[i],
              selected: entries[i].route == selectedRoute,
              onOpen: onOpen,
            ),
          ],
        ],
      ),
    );
  }
}

/// The embedded feature screen for the tablet More pane. Each real screen is
/// self-contained (its own Scaffold, AppBar, menu-lock handling), so it drops
/// straight in; anything without a screen yet shows a placeholder.
class _MorePaneDetail extends StatelessWidget {
  const _MorePaneDetail({super.key, required this.route});

  final String route;

  @override
  Widget build(BuildContext context) {
    switch (route) {
      case '/accounts':
        return const AccountsScreen();
      case CardsScreen.route:
        return const CardsScreen();
      case QrLoginScreen.route:
        return const QrLoginScreen();
      case '/income':
        return const IncomeScreen();
      case '/budget':
        return const BudgetScreen();
      case '/goals':
        return const GoalsScreen();
      case '/investments':
        return const InvestmentsScreen();
      case '/live-prices':
        return const LivePricesScreen();
      case '/net-worth':
        return const NetWorthScreen();
      case FreedomScreen.route:
        return const FreedomScreen();
      case '/recurring':
        return const RecurringScreen();
      case '/reminders':
        return const RemindersScreen();
      case '/bill-scan':
        return const BillScanScreen();
      case '/voice':
        return const VoiceScreen();
      case '/insights':
        return const InsightsScreen();
      case '/trips':
        return const TripListScreen();
      case '/who-owes-what':
        return const WhoOwesWhatScreen();
      case RefundsScreen.route:
        return const RefundsScreen();
      case SpacesScreen.route:
        return const SpacesScreen();
      case AskScreen.route:
        return const AskScreen();
      case PerksScreen.route:
        return const PerksScreen();
      case BankSyncScreen.route:
        return const BankSyncScreen();
      case CreditScreen.route:
        return const CreditScreen();
      case PayBillsScreen.route:
        return const PayBillsScreen();
      case '/split':
        return const SplitWithFriendsScreen();
      case '/calculator':
        return const CalculatorScreen();
      case '/import':
        return const ImportScreen();
      case '/export':
        return const ExportScreen();
      case '/workspace':
        return const WorkspaceScreen();
      case '/billing':
        return const BillingScreen();
      case '/settings':
        return const SettingsScreen();
    }
    final entry = kMoreEntries.firstWhere(
      (e) => e.route == route,
      orElse: () => kMoreEntries.first,
    );
    return PlaceholderScreen(
      title: entry.label,
      milestone: entry.phase ?? 'a later phase',
      icon: entry.icon,
    );
  }
}

class _MoreTile extends ConsumerWidget {
  const _MoreTile({
    required this.entry,
    required this.selected,
    required this.onOpen,
  });

  final MoreEntry entry;
  final bool selected;
  final void Function(MoreEntry entry, bool locked) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = entry.menu == null
        ? MenuStatus.available
        : ref.watch(menuStatusProvider(entry.menu!));
    final locked = status == MenuStatus.locked;
    final palette = context.palette;

    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? palette.tint : Colors.transparent,
        child: InkWell(
          onTap: () => onOpen(entry, locked),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpacing.minTouchTarget + 8,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.sm,
              ),
              child: Row(
                children: [
                  IconTile(
                    icon: entry.icon,
                    size: 40,
                    tint: locked ? palette.subtle : null,
                    color: locked ? palette.faint : null,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Text(
                      entry.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.bodyStrong.copyWith(
                        fontSize: 15,
                        color: locked ? palette.muted : palette.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  if (locked)
                    Icon(
                      Icons.lock_outline_rounded,
                      size: 18,
                      color: palette.faint,
                    )
                  else
                    Icon(Icons.chevron_right_rounded, color: palette.faint),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

void showLockedMoreEntry(BuildContext context, MoreEntry entry) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final palette = sheetContext.palette;
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.xl,
            AppSpacing.sm,
            AppSpacing.xl,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(
                icon: entry.icon,
                size: 48,
                tint: palette.subtle,
                color: palette.muted,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                "${entry.label} isn't available",
                style: AppTypography.title.copyWith(color: palette.ink),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'This feature is turned off for the current workspace. A '
                "workspace owner can change what's available on the web app.",
                style: AppTypography.body.copyWith(color: palette.muted),
              ),
              const SizedBox(height: AppSpacing.xl),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: const Text('Got it'),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
