import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/device/device_prefs.dart';
import '../domain/whats_new_entries.dart';

const _kLastSeen = 'finroot.whats_new.last_seen';

/// Whether this device has seen the newest "What's new" entry. Per device
/// (SharedPreferences). On a first install nothing is shown: the newest
/// version is stored silently the first time this is read.
class WhatsNewController extends Notifier<bool> {
  /// What app start should do; computed once, before the silent store.
  WhatsNewAction startAction = WhatsNewAction.none;

  @override
  bool build() {
    final p = _prefs();
    if (p == null) return false;
    startAction = whatsNewActionFor(p.getString(_kLastSeen));
    if (startAction == WhatsNewAction.storeSilently) {
      p.setString(_kLastSeen, latestWhatsNewVersion);
      return false;
    }
    return startAction == WhatsNewAction.show;
  }

  /// Device prefs, or null where none were provided (widget tests): nothing
  /// is ever shown then.
  SharedPreferences? _prefs() {
    try {
      return ref.read(sharedPreferencesProvider);
    } on Object {
      return null;
    }
  }

  /// "Got it", or the full list opened: the newest entry is seen.
  Future<void> markSeen() async {
    state = false;
    startAction = WhatsNewAction.none;
    await _prefs()?.setString(_kLastSeen, latestWhatsNewVersion);
  }
}

/// True while the newest entry is unseen on this device (the unread dot).
final whatsNewUnseenProvider = NotifierProvider<WhatsNewController, bool>(
  WhatsNewController.new,
  name: 'whatsNewUnseen',
);
