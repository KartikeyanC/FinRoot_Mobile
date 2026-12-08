import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/providers/providers.dart';
import '../design/components/placeholder_screen.dart';
import '../features/accounts/presentation/accounts_screen.dart';
import '../features/ask/presentation/ask_screen.dart';
import '../features/auth/application/password_recovery.dart';
import '../features/auth/presentation/auth_screen.dart';
import '../features/auth/presentation/reset_password_screen.dart';
import '../features/backup/backup_screen.dart';
import '../features/bank_sync/domain/bank_sync.dart';
import '../features/bank_sync/presentation/bank_sync_screen.dart';
import '../features/bill_pay/presentation/pay_bills_screen.dart';
import '../features/bill_scan/presentation/bill_scan_screen.dart';
import '../features/billing/presentation/billing_screen.dart';
import '../features/budget/presentation/budget_screen.dart';
import '../features/calculator/presentation/calculator_screen.dart';
import '../features/calendar/calendar_screen.dart';
import '../features/cards/presentation/cards_screen.dart';
import '../features/credit/presentation/credit_screen.dart';
import '../features/debts/debts_screen.dart';
import '../features/export/presentation/export_screen.dart';
import '../features/freedom/presentation/freedom_screen.dart';
import '../features/goals/presentation/goals_screen.dart';
import '../features/home/presentation/home_layout_screen.dart';
import '../features/home/presentation/home_screen.dart';
import '../features/import/presentation/import_screen.dart';
import '../features/income/income_screen.dart';
import '../features/insights/presentation/insights_screen.dart';
import '../features/insurance/insurance_screen.dart';
import '../features/investments/presentation/investments_screen.dart';
import '../features/investments/presentation/live_prices_screen.dart';
import '../features/investments/presentation/portfolio_allocation_screen.dart';
import '../features/more/presentation/more_screen.dart';
import '../features/net_worth/presentation/net_worth_screen.dart';
import '../features/payment_capture/presentation/detected_payments_screen.dart';
import '../features/perks/presentation/perks_screen.dart';
import '../features/price_alerts/presentation/price_alerts_screen.dart';
import '../features/qr_login/presentation/qr_login_screen.dart';
import '../features/quick_add/presentation/floating_quick_add_screen.dart';
import '../features/recurring/presentation/recurring_screen.dart';
import '../features/refunds/presentation/refunds_screen.dart';
import '../features/reminders/presentation/reminders_screen.dart';
import '../features/review/presentation/review_screen.dart';
import '../features/search/presentation/search_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/spaces/presentation/spaces_screen.dart';
import '../features/split/presentation/split_with_friends_screen.dart';
import '../features/split/presentation/who_owes_what_screen.dart';
import '../features/subscriptions/subscriptions_screen.dart';
import '../features/trackers/presentation/tracker_detail_screen.dart';
import '../features/trackers/presentation/trackers_screen.dart';
import '../features/transactions/presentation/transactions_screen.dart';
import '../features/trips/presentation/trip_detail_screen.dart';
import '../features/trips/presentation/trip_list_screen.dart';
import '../features/upi_pay/presentation/scan_pay_screen.dart';
import '../features/voice/presentation/voice_screen.dart';
import '../features/workspace/application/workspace_providers.dart';
import '../features/workspace/presentation/no_workspace_screen.dart';
import '../features/workspace/presentation/workspace_screen.dart';
import '../navigation/app_shell.dart';
import '../navigation/destinations.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

class _Routes {
  static const auth = '/auth';
  static const resetPassword = '/reset-password';
  static const noWorkspace = '/no-workspace';
  static const settings = '/settings';
  static const accounts = '/accounts';
  static const cards = CardsScreen.route;
  static const qrLogin = QrLoginScreen.route;
  static const income = '/income';
  static const budget = '/budget';
  static const goals = '/goals';
  static const investments = '/investments';
  static const netWorth = '/net-worth';
  static const freedom = FreedomScreen.route;
  static const recurring = '/recurring';
  static const reminders = '/reminders';
  static const billScan = '/bill-scan';
  static const scanPay = ScanPayScreen.route;
  static const voice = '/voice';
  static const insights = '/insights';
  static const detectedPayments = '/detected-payments';
  static const review = ReviewScreen.route;
  static const search = '/search';
  static const debts = '/debts';
  static const subscriptions = '/subscriptions';
  static const insurance = '/insurance';
  static const calendar = '/calendar';
  static const backup = '/backup';
  static const trips = TripListScreen.route;
  static const whoOwesWhat = WhoOwesWhatScreen.route;
  static const refunds = RefundsScreen.route;
  static const spaces = SpacesScreen.route;
  static const ask = AskScreen.route;
  static const perks = PerksScreen.route;
  static const bankSync = BankSyncScreen.route;
  static const creditScore = CreditScreen.route;
  static const portfolioAllocation = PortfolioAllocationScreen.route;
  static const payBills = PayBillsScreen.route;
  static const split = SplitWithFriendsScreen.route;
  static const calculator = '/calculator';
  static const import = '/import';
  static const export = '/export';
  static const workspace = '/workspace';
  static const billing = '/billing';

  /// "More" entries that have a real screen rather than a milestone placeholder.
  static const realScreens = {
    settings,
    accounts,
    cards,
    qrLogin,
    income,
    budget,
    goals,
    investments,
    livePricesPath,
    priceAlertsPath,
    netWorth,
    freedom,
    recurring,
    reminders,
    billScan,
    scanPay,
    voice,
    insights,
    detectedPayments,
    review,
    search,
    debts,
    subscriptions,
    insurance,
    calendar,
    backup,
    trips,
    whoOwesWhat,
    refunds,
    spaces,
    ask,
    perks,
    bankSync,
    creditScore,
    payBills,
    split,
    calculator,
    import,
    export,
    workspace,
    billing,
  };
}

/// The app router.
///
/// Redirect precedence (M1 audit §14):
/// 1. a password-reset deep link is open → the reset screen, always;
/// 2. not signed in → the auth screen;
/// 3. signed in but no usable workspace → the "no workspace" screen;
/// 4. otherwise the app shell.
final routerProvider = Provider<GoRouter>((ref) {
  // One notifier the router listens to; every auth/workspace change bumps it.
  final refresh = ValueNotifier<int>(0);
  ref.onDispose(refresh.dispose);
  void bump() => refresh.value++;
  ref.listen(authEventProvider, (_, _) => bump());
  ref.listen(membershipsProvider, (_, _) => bump());
  ref.listen(passwordRecoveryProvider, (_, _) => bump());

  return GoRouter(
    navigatorKey: _rootKey,
    initialLocation: AppDestination.home.path,
    debugLogDiagnostics: kDebugMode,
    refreshListenable: refresh,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      final recovering = ref.read(passwordRecoveryProvider);
      final signedIn = ref.read(isSignedInProvider);

      if (recovering) {
        return loc == _Routes.resetPassword ? null : _Routes.resetPassword;
      }
      if (loc == _Routes.resetPassword) {
        // Reached without an active recovery — send the user somewhere real.
        return signedIn ? AppDestination.home.path : _Routes.auth;
      }

      if (!signedIn) {
        return loc == _Routes.auth ? null : _Routes.auth;
      }

      // The Account Aggregator sends people back to finroot://bank-sync
      // (aa-connect APP_RETURN_URL). Flutter hands the router the whole URI;
      // its path is empty, so send it to the Bank sync screen by host.
      if (isBankSyncReturn(state.uri)) return _Routes.bankSync;

      // Signed in. Decide on workspace once memberships have resolved; while
      // they load, let the destination render its own loading state.
      final memberships = ref.read(membershipsProvider);
      final hasUsableWorkspace = memberships.maybeWhen(
        data: (list) => list.any((m) => m.isUsable),
        orElse: () => true, // loading — don't bounce yet
      );
      final resolvedNoWorkspace = memberships.maybeWhen(
        data: (list) => !list.any((m) => m.isUsable),
        error: (_, _) => true,
        orElse: () => false,
      );

      if (resolvedNoWorkspace) {
        return loc == _Routes.noWorkspace ? null : _Routes.noWorkspace;
      }
      if (loc == _Routes.noWorkspace && hasUsableWorkspace) {
        return AppDestination.home.path;
      }
      if (loc == _Routes.auth) return AppDestination.home.path;
      return null;
    },
    routes: [
      GoRoute(path: _Routes.auth, builder: (_, _) => const AuthScreen()),
      GoRoute(
        path: _Routes.resetPassword,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const ResetPasswordScreen(),
      ),
      GoRoute(
        path: _Routes.noWorkspace,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const NoWorkspaceScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => AppShell(navigationShell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppDestination.home.path,
                builder: (_, _) => const HomeScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppDestination.transactions.path,
                builder: (_, _) => const TransactionsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppDestination.trackers.path,
                builder: (_, _) => const TrackersScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppDestination.more.path,
                builder: (_, _) => const MoreScreen(),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: _Routes.settings,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const SettingsScreen(),
      ),
      GoRoute(
        path: _Routes.accounts,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const AccountsScreen(),
      ),
      GoRoute(
        path: '/tracker/:id',
        parentNavigatorKey: _rootKey,
        builder: (_, state) =>
            TrackerDetailScreen(trackerId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: _Routes.budget,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const BudgetScreen(),
      ),
      GoRoute(
        path: _Routes.goals,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const GoalsScreen(),
      ),
      GoRoute(
        path: _Routes.investments,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const InvestmentsScreen(),
      ),
      // The floating Quick Add, shown by Android's QuickAddDialogActivity in a
      // transparent window over another app: a see-through page, so the app
      // underneath stays visible behind the dimmed card.
      GoRoute(
        path: floatingQuickAddPath,
        parentNavigatorKey: _rootKey,
        pageBuilder: (_, state) => CustomTransitionPage<void>(
          key: state.pageKey,
          opaque: false,
          transitionDuration: const Duration(milliseconds: 120),
          child: const FloatingQuickAddScreen(),
          transitionsBuilder: (_, animation, _, child) =>
              FadeTransition(opacity: animation, child: child),
        ),
      ),
      GoRoute(
        path: priceAlertsPath,
        parentNavigatorKey: _rootKey,
        builder: (_, state) => InvestmentsScreen(
          initialTab: InvestmentsTab.alerts,
          alertSymbol: state.uri.queryParameters['symbol'],
          alertName: state.uri.queryParameters['name'],
        ),
      ),
      GoRoute(
        path: livePricesPath,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const LivePricesScreen(),
      ),
      GoRoute(
        path: _Routes.portfolioAllocation,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const PortfolioAllocationScreen(),
      ),
      GoRoute(
        path: _Routes.netWorth,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const NetWorthScreen(),
      ),
      GoRoute(
        path: _Routes.freedom,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const FreedomScreen(),
      ),
      GoRoute(
        path: _Routes.recurring,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const RecurringScreen(),
      ),
      GoRoute(
        path: _Routes.reminders,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const RemindersScreen(),
      ),
      GoRoute(
        path: _Routes.billScan,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const BillScanScreen(),
      ),
      GoRoute(
        path: _Routes.scanPay,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const ScanPayScreen(),
      ),
      GoRoute(
        path: _Routes.voice,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const VoiceScreen(),
      ),
      GoRoute(
        path: _Routes.search,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const SearchScreen(),
      ),
      GoRoute(
        path: _Routes.income,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const IncomeScreen(),
      ),
      GoRoute(
        path: _Routes.debts,
        parentNavigatorKey: _rootKey,
        // ?debt=<id>: opened from a Net worth row, scrolled to that loan.
        builder: (_, state) =>
            DebtsScreen(focusId: state.uri.queryParameters['debt']),
      ),
      GoRoute(
        path: _Routes.cards,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const CardsScreen(),
      ),
      GoRoute(
        path: _Routes.qrLogin,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const QrLoginScreen(),
      ),
      GoRoute(
        path: _Routes.subscriptions,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const SubscriptionsScreen(),
      ),
      GoRoute(
        path: _Routes.insurance,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const InsuranceScreen(),
      ),
      GoRoute(
        path: _Routes.calendar,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const CalendarScreen(),
      ),
      GoRoute(
        path: _Routes.backup,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const BackupScreen(),
      ),
      GoRoute(
        path: _Routes.trips,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const TripListScreen(),
      ),
      GoRoute(
        path: '/trips/:id',
        parentNavigatorKey: _rootKey,
        builder: (_, state) =>
            TripDetailScreen(tripId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: _Routes.whoOwesWhat,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const WhoOwesWhatScreen(),
      ),
      GoRoute(
        path: _Routes.refunds,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const RefundsScreen(),
      ),
      GoRoute(
        path: _Routes.spaces,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const SpacesScreen(),
      ),
      GoRoute(
        path: _Routes.ask,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const AskScreen(),
      ),
      GoRoute(
        path: _Routes.perks,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const PerksScreen(),
      ),
      GoRoute(
        path: _Routes.bankSync,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const BankSyncScreen(),
      ),
      GoRoute(
        path: _Routes.creditScore,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const CreditScreen(),
      ),
      GoRoute(
        path: _Routes.payBills,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const PayBillsScreen(),
      ),
      GoRoute(
        path: _Routes.split,
        parentNavigatorKey: _rootKey,
        builder: (_, state) => SplitWithFriendsScreen(
          prefill: state.extra is SplitPrefill
              ? state.extra! as SplitPrefill
              : null,
        ),
      ),
      GoRoute(
        path: _Routes.calculator,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const CalculatorScreen(),
      ),
      GoRoute(
        path: _Routes.import,
        parentNavigatorKey: _rootKey,
        builder: (_, state) =>
            ImportScreen(broker: state.uri.queryParameters['broker']),
      ),
      GoRoute(
        path: _Routes.export,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const ExportScreen(),
      ),
      GoRoute(
        path: _Routes.workspace,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const WorkspaceScreen(),
      ),
      GoRoute(
        path: _Routes.billing,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const BillingScreen(),
      ),
      GoRoute(
        path: _Routes.detectedPayments,
        parentNavigatorKey: _rootKey,
        builder: (_, state) => DetectedPaymentsScreen(
          addNoticeId: state.uri.queryParameters['add'],
        ),
      ),
      GoRoute(
        path: _Routes.review,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const ReviewScreen(),
      ),
      GoRoute(
        path: _Routes.insights,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const InsightsScreen(),
      ),
      GoRoute(
        path: HomeLayoutScreen.route,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const HomeLayoutScreen(),
      ),
      // Every remaining "More" entry resolves to a milestone placeholder until
      // its feature phase lands.
      for (final e in kMoreEntries)
        if (!_Routes.realScreens.contains(e.route))
          GoRoute(
            path: e.route,
            parentNavigatorKey: _rootKey,
            builder: (_, _) => PlaceholderScreen(
              title: e.label,
              milestone: e.phase ?? 'a later phase',
              icon: e.icon,
            ),
          ),
    ],
  );
});
