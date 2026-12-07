import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/device/device_prefs.dart';

/// Holdings as a list or as cards (R6, Fold parity #41). Kept on this device
/// only, under the same key the website uses for its own choice.
enum HoldingsView { list, cards }

const kHoldingsViewKey = 'finroot.holdingsView';

final holdingsViewProvider =
    NotifierProvider<HoldingsViewController, HoldingsView>(
      HoldingsViewController.new,
      name: 'holdingsView',
    );

class HoldingsViewController extends Notifier<HoldingsView> {
  SharedPreferences? get _prefs {
    try {
      return ref.read(sharedPreferencesProvider);
    } catch (_) {
      return null; // tests and previews without device prefs: a list
    }
  }

  @override
  HoldingsView build() =>
      _prefs?.getString(kHoldingsViewKey) == HoldingsView.cards.name
      ? HoldingsView.cards
      : HoldingsView.list;

  Future<void> set(HoldingsView view) async {
    state = view;
    await _prefs?.setString(kHoldingsViewKey, view.name);
  }
}
