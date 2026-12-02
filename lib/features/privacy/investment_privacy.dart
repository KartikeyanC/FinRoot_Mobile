import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/device/device_prefs.dart';
import '../app_lock/app_lock.dart';
import '../workspace/application/workspace_providers.dart';

/// Investments private mode, two separate curtains:
///
///  * **Hide amounts** (the eye): every investment amount, price and quantity
///    reads [kAmountMask]. For a bus or a train; tap again to show.
///  * **Private accounts**: a demat account left out altogether (its holdings,
///    its share of every total, its name) until the person proves it is them.
///    For a family member looking over the phone. It locks again whenever
///    FinRoot goes to the background.
///
/// `investmentsProvider` leaves the private accounts out, so Home, Net worth
/// and Freedom follow without knowing about this.
///
/// ⚠️ A curtain on this phone, not access control: the choice is kept on the
/// device, and the website and other members of the workspace still see every
/// account.
const kAmountMask = '••••';
const _kHideAmounts = 'finroot.invest.hideAmounts';
const _kPrivate = 'finroot.invest.private.';

class InvestmentPrivacy {
  const InvestmentPrivacy({
    this.amountsHidden = false,
    this.privateAccounts = const {},
    this.unlocked = false,
  });

  final bool amountsHidden;

  /// The accounts (`accountOf`) the person marked private.
  final Set<String> privateAccounts;

  /// True after the proof, until the app is left.
  final bool unlocked;

  /// The accounts to leave out right now.
  Set<String> get hiddenAccounts => unlocked ? const {} : privateAccounts;

  InvestmentPrivacy copyWith({
    bool? amountsHidden,
    Set<String>? privateAccounts,
    bool? unlocked,
  }) => InvestmentPrivacy(
    amountsHidden: amountsHidden ?? this.amountsHidden,
    privateAccounts: privateAccounts ?? this.privateAccounts,
    unlocked: unlocked ?? this.unlocked,
  );
}

class InvestmentPrivacyController extends Notifier<InvestmentPrivacy>
    with WidgetsBindingObserver {
  @override
  InvestmentPrivacy build() {
    WidgetsBinding.instance.addObserver(this);
    ref.onDispose(() => WidgetsBinding.instance.removeObserver(this));

    final tenant = _tenant();
    final p = _prefs();
    final private = {
      ...?(tenant == null ? null : p?.getStringList('$_kPrivate$tenant')),
    };
    // The app lock turns the Recents cover off with itself; keep it on while
    // an account is private.
    ref.listen(appLockProvider.select((s) => s.enabled), (_, on) {
      if (!on) _coverRecents();
    });
    if (private.isNotEmpty) scheduleMicrotask(_coverRecents);
    return InvestmentPrivacy(
      amountsHidden: p?.getBool(_kHideAmounts) ?? false,
      privateAccounts: private,
    );
  }

  /// The workspace, or null where there is none (widget tests).
  String? _tenant() {
    try {
      return ref.watch(currentTenantIdProvider);
    } on Object {
      return null;
    }
  }

  /// Device prefs, or null where none were provided (widget tests): the
  /// choices then last for this run only.
  SharedPreferences? _prefs() {
    try {
      return ref.read(sharedPreferencesProvider);
    } on Object {
      return null;
    }
  }

  /// Keeps a private account out of the recent-apps picture.
  void _coverRecents() {
    if (!ref.mounted || state.privateAccounts.isEmpty) return;
    unawaited(ref.read(appLockPlatformProvider).setHideInRecents(true));
  }

  Future<void> setAmountsHidden(bool hidden) async {
    state = state.copyWith(amountsHidden: hidden);
    await _prefs()?.setBool(_kHideAmounts, hidden);
  }

  /// Marks [account] private, or not. Only offered once [unlocked].
  Future<void> setPrivate(String account, bool private) async {
    final next = {...state.privateAccounts};
    private ? next.add(account) : next.remove(account);
    state = state.copyWith(privateAccounts: next);
    if (next.isEmpty) {
      final lockOn = ref.read(appLockProvider).enabled;
      unawaited(ref.read(appLockPlatformProvider).setHideInRecents(lockOn));
    } else {
      _coverRecents();
    }
    final tenant = ref.read(currentTenantIdProvider);
    if (tenant != null) {
      await _prefs()?.setStringList('$_kPrivate$tenant', next.toList());
    }
  }

  /// Call only after `confirmItsYou`.
  void unlock() => state = state.copyWith(unlocked: true);

  void lock() {
    if (state.unlocked) state = state.copyWith(unlocked: false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      lock();
    }
  }
}

final investmentPrivacyProvider =
    NotifierProvider<InvestmentPrivacyController, InvestmentPrivacy>(
      InvestmentPrivacyController.new,
      name: 'investmentPrivacy',
    );

/// True while the eye hides investment amounts.
final amountsHiddenProvider = Provider<bool>(
  (ref) => ref.watch(investmentPrivacyProvider.select((p) => p.amountsHidden)),
  name: 'amountsHidden',
);

/// Turns an investment amount into [mask] while the eye hides them:
/// `final m = amountMask(ref); Text(m(plainAmount(v, 'INR')))`.
String Function(String) amountMask(WidgetRef ref, {String mask = kAmountMask}) {
  final hidden = ref.watch(amountsHiddenProvider);
  return (text) => hidden ? mask : text;
}

/// Wraps a sheet that may be showing a private account: it closes itself the
/// moment private accounts lock, so it is not still open when FinRoot is
/// opened again.
class ClosesWhenPrivateLocks extends ConsumerWidget {
  const ClosesWhenPrivateLocks({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(investmentPrivacyProvider.select((p) => p.hiddenAccounts), (
      before,
      now,
    ) {
      if (now.isEmpty || before?.isNotEmpty == true) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive && !route.isFirst) {
        Navigator.of(context).removeRoute(route);
      }
    });
    return child;
  }
}
