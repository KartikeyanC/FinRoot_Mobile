# Building FinRoot for iPhone

R9 (0.1.52), gate B6. **None of this has been compiled or run.** There is no
Mac and no Apple account yet, so the iPhone code (Swift and the iOS parts of
the Dart code) was written on Windows and never built. Expect Xcode to flag a
few things the first time; fix them, then work through the checklist at the
end on a real iPhone.

## What you need

- An **Apple Developer Program** membership (paid, yearly). Needed for
  App Groups, TestFlight and the App Store.
- A **Mac** with the Xcode the App Store currently requires (Xcode 26 or later
  at the time of writing), or a cloud Mac (MacinCloud, GitHub Actions macOS
  runners, Codemagic and similar).
- **Flutter** at the same version as on Windows (`flutter --version` there;
  Dart 3.13) and **CocoaPods** (`sudo gem install cocoapods` or Homebrew).
- An **iPhone on iOS 16 or later** for testing (iPhone 8 or newer).

## What is already in the repo

| File | What it is |
| --- | --- |
| `ios/Runner/AppDelegate.swift` | The iPhone side of the `finroot/home_widget` channel: `update` / `clear` write the widget figures to the App Group and reload the widgets. |
| `ios/Runner/Runner.entitlements` | App Group `group.com.finroot.mobile` for the app. |
| `ios/Runner/Info.plist` | Camera, photos, microphone, speech and Face ID usage strings; the `finroot` URL scheme (auth-callback, bank-sync, widget taps). |
| `ios/FinRootWidgets/` | The WidgetKit extension: `FinRootWidgets.swift` (home widget, small and medium; lock-screen rectangular and inline), `FinRootWidgetStore.swift` (reads the App Group), `Info.plist`, `FinRootWidgets.entitlements`. |
| `ios/Podfile` | `platform :ios, '16.0'`. |
| `ios/Runner.xcodeproj/project.pbxproj` | Deployment target raised from 13.0 to 16.0. **No widget target yet** — that is added in Xcode (below), not by hand. |
| `ios/ExportOptions.plist.example` | Now also lists a profile for the widget extension. |

iOS 16 is the minimum because the lock-screen widgets need it; the app target
was raised to match so the pods and the extension agree.

## 1. First build without the widget

```sh
flutter pub get
cd ios && pod install && cd ..
open ios/Runner.xcworkspace
```

In Xcode, select the **Runner** target → **Signing & Capabilities**:

1. Pick your **Team**. Keep the bundle id `com.finroot.mobile`.
2. **+ Capability → App Groups**, add `group.com.finroot.mobile`.
3. In **Build Settings**, check **Code Signing Entitlements** is
   `Runner/Runner.entitlements` (Xcode may make its own file when you add the
   capability; keep one, with the group in it).

Then `flutter run` on the iPhone. The app should start; the home widget
channel already answers (it just has no widget to show yet).

## 2. Add the widget extension

1. **File → New → Target… → Widget Extension.** Product name
   `FinRootWidgets`, bundle id `com.finroot.mobile.FinRootWidgets`. Untick
   "Include Live Activity" and "Include Configuration App Intent". When asked,
   **Activate** the scheme.
2. Xcode creates a `FinRootWidgets` group with template files. **Delete the
   template's Swift files and its Info.plist** (Move to Trash), then
   **File → Add Files to "Runner"…**, pick everything in `ios/FinRootWidgets/`
   and tick only the **FinRootWidgets** target.
3. FinRootWidgets target → **General**: Minimum Deployments **iOS 16.0**.
4. **Build Settings**: Info.plist File = `FinRootWidgets/Info.plist`; Code
   Signing Entitlements = `FinRootWidgets/FinRootWidgets.entitlements`.
5. **Signing & Capabilities**: same Team, **+ App Groups**,
   `group.com.finroot.mobile`.
6. Runner target → **Build Phases**: Xcode should have added an
   "Embed Foundation Extensions" phase with `FinRootWidgets.appex`. If the
   build complains of a cycle, drag that phase above "Thin Binary" / the
   Flutter "Run Script" phases.
7. Version numbers: the extension's Info.plist reads `FLUTTER_BUILD_NAME` /
   `FLUTTER_BUILD_NUMBER`. If Xcode says they are empty for the extension,
   set the target's **Marketing Version** and **Current Project Version** to
   match the app, or add `Flutter/Generated.xcconfig` as its base
   configuration.

Build and run the **Runner** scheme, sign in, open FinRoot once, then add the
widget from the home screen and the lock screen.

### How the widget gets its figures

The Dart code works out the same `WidgetFigures` as on Android and calls
`update` on `finroot/home_widget`. `AppDelegate.swift` stores that map under
`finroot.widget.figures` in `UserDefaults(suiteName: "group.com.finroot.mobile")`
and calls `WidgetCenter.shared.reloadAllTimelines()`. Sign-out calls `clear`,
so the widget shows dashes. The widget never sees a transaction, only the
formatted strings.

Launch actions (`takeLaunchAction`: Scan & pay / Scan bill buttons) stay
Android-only. The iPhone widget has no buttons — on iOS 16 widgets cannot run
them — and tapping it opens `finroot://home`, which the router treats as Home.

## 3. Release: signing, `flutter build ipa`, TestFlight

1. In App Store Connect, create the app `com.finroot.mobile`.
2. In the developer portal, make App Store provisioning profiles for
   `com.finroot.mobile` **and** `com.finroot.mobile.FinRootWidgets`, both
   with the App Group. (Or use automatic signing and skip the profiles.)
3. `cp ios/ExportOptions.plist.example ios/ExportOptions.plist`, fill in the
   team id and the two profile names.
4. Build:

   ```sh
   flutter build ipa --release \
     --dart-define-from-file=config/prod.json \
     --export-options-plist=ios/ExportOptions.plist
   ```

5. Upload `build/ios/ipa/*.ipa` with Transporter (or
   `xcrun altool` / Xcode Organizer), then add testers in **TestFlight**.
6. Supabase: the `finroot://auth-callback` redirect is already allowed for
   Android; the same URL works for iPhone. Nothing new is needed for
   `finroot://bank-sync` in Supabase (the bank sync server sends people
   there itself).

## What does not exist on iPhone

- **SMS and notification reading** (Detected payments, the payment pop-up):
  iOS never lets an app read either. The More entry is hidden on iPhone.
  Spends arrive instead through **Bank sync** (Account Aggregator, once it is
  switched on) and **email forwarding** of bank and card alerts (once its
  domain exists), or by hand with + and Bill Scan.
- **Floating Quick Log** (the Android pop-over window and Quick Settings
  tile): no iOS equivalent. Use + in the app.
- **Scan & pay / UPI pay**: the QR scanner is Google's Android scanner and
  UPI hand-off relies on Android intents that answer back. On iPhone the More
  entry is hidden, `scanQr` says "unavailable" and `pay` says there is no UPI
  app, so nothing can crash if it is reached another way.
- **Hide in Recents** (app lock): Android only. The lock itself (PIN and
  Face ID) works; "back" on the lock screen cannot send the app away on iOS.
- **Background sync** (`workmanager`): not wired on iOS. The Dart side
  already catches the failure, so sync just runs when the app is open. To add
  it later: register `finroot-periodic-sync` and `finroot-price-alerts` in
  `AppDelegate.swift` (`WorkmanagerPlugin.registerPeriodicTask`) and list
  both under `BGTaskSchedulerPermittedIdentifiers` in Info.plist.
- **Google Drive backup** (`google_sign_in`): needs an iOS OAuth client id
  (`GIDClientID` and its reversed id as a URL scheme in Info.plist). None
  exists yet, so leave Drive backup untested until one is made.

## Test first on a real iPhone

1. App starts, sign in with email; password-reset link opens the app
   (`finroot://auth-callback`).
2. Face ID app lock: turn it on, background, come back — the Face ID prompt
   shows (no crash means `NSFaceIDUsageDescription` is right).
3. Camera (Bill Scan), photo picker, microphone + speech (Voice).
4. Home widget, small and medium: figures match the Home screen; "Hide
   income" shows ₹ ••••; sign out shows dashes; the next morning shows ₹0
   before the app is opened.
5. Lock-screen widgets (rectangular and inline) show the same figures.
6. More: no Scan & pay, no Detected payments; every other entry opens.
7. Bank sync (only once the server is switched on): Connect a bank opens
   Safari, approving in the AA app comes back to `finroot://bank-sync` and
   the screen checks the connection.
8. Import a CSV / Excel / PDF with the file picker; share an export.
9. Notifications (reminders) show while the app is open and closed.
10. Rotate on an iPad: the tablet two-pane layout.
