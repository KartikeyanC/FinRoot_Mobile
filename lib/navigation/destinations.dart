import 'package:flutter/material.dart';

import '../domain/constants.dart';

/// A primary navigation target. The order here is the order in the bottom bar
/// / rail. Quick Add is deliberately NOT in this list — it is an action button,
/// not a destination (brief §5, §7).
enum AppDestination {
  home(
    path: '/',
    label: 'Home',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
  ),
  transactions(
    path: '/transactions',
    label: 'Transactions',
    icon: Icons.receipt_long_outlined,
    selectedIcon: Icons.receipt_long_rounded,
  ),
  trackers(
    path: '/trackers',
    label: 'Trackers',
    icon: Icons.donut_large_outlined,
    selectedIcon: Icons.donut_large_rounded,
    menu: FeatureMenu.trackers,
  ),
  more(
    path: '/more',
    label: 'More',
    icon: Icons.grid_view_outlined,
    selectedIcon: Icons.grid_view_rounded,
  );

  const AppDestination({
    required this.path,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    this.menu,
  });

  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;

  /// If set, this destination is only shown when the workspace's effective
  /// menus include it (M3 wires the real check; today everything shows).
  final FeatureMenu? menu;

  static AppDestination byIndex(int i) => AppDestination.values[i];
}

/// Secondary features that live under "More" (brief §5). Menu-gated where the
/// web equivalent is.
class MoreEntry {
  const MoreEntry(this.label, this.icon, this.route, {this.menu, this.phase});
  final String label;
  final IconData icon;
  final String route;
  final FeatureMenu? menu;

  /// Which milestone delivers the real screen. Null once shipped.
  final String? phase;
}

/// More entries left out on iPhone: Scan & pay needs Android's QR scanner
/// and UPI hand-off (`finroot/upi`); Detected payments reads notifications
/// and SMS (`finroot/payment_capture`), which iOS never allows. Pay bills
/// (R10) pays through the same UPI hand-off.
const kAndroidOnlyRoutes = <String>{
  '/scan-pay',
  '/detected-payments',
  '/pay-bills',
};

const kMoreEntries = <MoreEntry>[
  MoreEntry('Accounts', Icons.account_balance_wallet_outlined, '/accounts'),
  MoreEntry('Cards', Icons.credit_card_outlined, '/cards'),
  MoreEntry('Credit score', Icons.speed_outlined, '/credit-score'),
  MoreEntry('Pay bills', Icons.receipt_long_outlined, '/pay-bills'),
  MoreEntry(
    'Income',
    Icons.payments_outlined,
    '/income',
    menu: FeatureMenu.income,
  ),
  MoreEntry(
    'Budget',
    Icons.pie_chart_outline,
    '/budget',
    menu: FeatureMenu.budget,
  ),
  MoreEntry('Goals', Icons.flag_outlined, '/goals', menu: FeatureMenu.goals),
  MoreEntry(
    'Investments',
    Icons.trending_up_rounded,
    '/investments',
    menu: FeatureMenu.investments,
  ),
  MoreEntry(
    'Live prices',
    Icons.show_chart_rounded,
    '/live-prices',
    menu: FeatureMenu.investments,
  ),
  MoreEntry(
    'Net worth',
    Icons.balance_outlined,
    '/net-worth',
    menu: FeatureMenu.netWorth,
  ),
  MoreEntry(
    'Freedom',
    Icons.wb_twilight_outlined,
    '/freedom',
    menu: FeatureMenu.netWorth,
  ),
  MoreEntry('Trips', Icons.luggage_outlined, '/trips', menu: FeatureMenu.trips),
  MoreEntry('Who owes what', Icons.handshake_outlined, '/who-owes-what'),
  MoreEntry(
    'Refunds',
    Icons.undo_rounded,
    '/refunds',
    menu: FeatureMenu.expenses,
  ),
  MoreEntry('Spaces', Icons.diversity_3_outlined, '/spaces'),
  MoreEntry('Debts', Icons.account_balance_outlined, '/debts'),
  MoreEntry('Subscriptions', Icons.subscriptions_outlined, '/subscriptions'),
  MoreEntry(
    'Insurance',
    Icons.health_and_safety_outlined,
    '/insurance',
    menu: FeatureMenu.insurance,
  ),
  MoreEntry('Calendar', Icons.calendar_month_outlined, '/calendar'),
  MoreEntry('Recurring', Icons.event_repeat_outlined, '/recurring'),
  MoreEntry(
    'Reminders',
    Icons.notifications_none,
    '/reminders',
    menu: FeatureMenu.reminders,
  ),
  MoreEntry('Ask FinRoot', Icons.auto_awesome_outlined, '/ask'),
  MoreEntry(
    'Bill Scan',
    Icons.document_scanner_outlined,
    '/bill-scan',
    menu: FeatureMenu.billScan,
  ),
  MoreEntry('Scan & pay', Icons.qr_code_scanner_outlined, '/scan-pay'),
  MoreEntry(
    'Calculator',
    Icons.calculate_outlined,
    '/calculator',
    menu: FeatureMenu.calculator,
  ),
  MoreEntry(
    'Import',
    Icons.file_upload_outlined,
    '/import',
    menu: FeatureMenu.import,
  ),
  MoreEntry(
    'Export',
    Icons.file_download_outlined,
    '/export',
    menu: FeatureMenu.export,
  ),
  MoreEntry('Voice', Icons.mic_none, '/voice'),
  MoreEntry('Bank sync', Icons.sync_alt_outlined, '/bank-sync'),
  MoreEntry('Detected payments', Icons.bolt_outlined, '/detected-payments'),
  MoreEntry('Insights', Icons.insights_outlined, '/insights'),
  MoreEntry('Search', Icons.search_outlined, '/search'),
  MoreEntry('Sync & backup', Icons.add_to_drive_outlined, '/backup'),
  MoreEntry('Workspace', Icons.workspaces_outline, '/workspace'),
  MoreEntry(
    'Sign in on a computer',
    Icons.qr_code_2_outlined,
    '/sign-in-on-computer',
  ),
  MoreEntry(
    'Billing',
    Icons.credit_card_outlined,
    '/billing',
    menu: FeatureMenu.billing,
  ),
  MoreEntry('Perks', Icons.redeem_outlined, '/perks'),
  MoreEntry('Settings', Icons.settings_outlined, '/settings', phase: 'M3'),
];
