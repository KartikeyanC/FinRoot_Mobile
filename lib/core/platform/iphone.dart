import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

/// Running on an iPhone or iPad. dart:io, not defaultTargetPlatform: widget
/// tests run as "android" on the host and must keep the Android behaviour.
///
/// iPhone has no SMS or notification reading, no floating Quick Log, no
/// Google code scanner and no UPI intent that answers back, so the screens
/// built on those (`finroot/payment_capture`, `finroot/quick_log`,
/// `finroot/upi`) are hidden or explain themselves there. See
/// docs/ios-build.md.
bool get isIPhone => !kIsWeb && Platform.isIOS;
