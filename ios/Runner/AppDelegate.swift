import Flutter
import UIKit
import UserNotifications
import WidgetKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // flutter_local_notifications (M12): required so a notification can be
    // shown while the app is in the foreground on iOS 10+. DEVICE-UNVERIFIED
    // — no macOS/iOS toolchain available (M2 I-1).
    if #available(iOS 10.0, *) {
      UNUserNotificationCenter.current().delegate = self
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    HomeWidgetChannel.register(messenger: engineBridge.applicationRegistrar.messenger())
  }
}

/// The iPhone side of the "finroot/home_widget" channel (R9, gate B6).
/// NEVER COMPILED: written on Windows with no Mac (see docs/ios-build.md).
///
/// The Dart side (`home_widget_gateway.dart`) sends `update` with the same
/// map the Android widget gets (`WidgetFigures.toMap()`: formatted strings
/// only) and `clear` on sign-out. Both are written to the App Group that the
/// widget extension (ios/FinRootWidgets) reads, then every widget timeline is
/// reloaded. `takeLaunchAction` is Android-only: the iPhone widget has no
/// buttons, tapping it just opens FinRoot.
enum HomeWidgetChannel {
  /// Must match the App Group in Runner.entitlements and
  /// FinRootWidgets.entitlements, and `FinRootWidgetStore.appGroup`.
  static let appGroup = "group.com.finroot.mobile"
  static let figuresKey = "finroot.widget.figures"

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "finroot/home_widget", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "update":
        guard let map = call.arguments as? [String: Any] else {
          result(FlutterError(code: "bad_args", message: "update needs a map", details: nil))
          return
        }
        write(map)
        result(nil)
      case "clear":
        clear()
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Keeps only the strings, booleans and numbers the widget reads, and
  /// marks the figures as signed in (the Android store does the same).
  static func write(_ map: [String: Any]) {
    guard let defaults = UserDefaults(suiteName: appGroup) else { return }
    var clean: [String: Any] = ["signedIn": true]
    for (key, value) in map {
      switch value {
      case let s as String: clean[key] = s
      // Flutter sends both booleans and ints as NSNumber; `as? Bool` would
      // also take an int 0 or 1, so tell them apart by CF type.
      case let n as NSNumber:
        clean[key] = CFGetTypeID(n) == CFBooleanGetTypeID() ? n.boolValue : n.intValue
      default: break
      }
    }
    defaults.set(clean, forKey: figuresKey)
    reload()
  }

  /// Signed out: the widget shows dashes, not the last person's spend.
  static func clear() {
    UserDefaults(suiteName: appGroup)?.removeObject(forKey: figuresKey)
    reload()
  }

  private static func reload() {
    if #available(iOS 14.0, *) {
      WidgetCenter.shared.reloadAllTimelines()
    }
  }
}
