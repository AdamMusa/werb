# werb on phones: iOS and Android

The same idea as on the desktop: your app's address, name and icon, in the
web view that is already on the device, with a small shell written in Ruby
and compiled ahead of time by Spinel. Nothing of your app ships inside it.

```bash
werb dev ios                # this app, served from this folder, in the iOS Simulator
werb preview ios            # the address in werb.rb, in the iOS Simulator
werb build ios              # the iPhone app, into build/ios-arm64/
werb dist ios               # signed, as an .ipa in dist/   (needs your Apple signing)

werb dev android            # this app on the connected Android emulator or phone
werb preview android
werb build android          # an .apk in build/android-arm64/, signed with a debug key
werb dist android           # signed with your key, into dist/   (needs your keystore)
```

`--device NAME` chooses the simulator, emulator or phone. `WERB_DEBUG=1`
prints the shell's trace (window created, splash shown, first page shown):
in the terminal for iOS, in `adb logcat -s werb` for Android.

## Settings

In `werb.rb`, beside the desktop settings. `app.name`, `app.url`,
`app.identifier`, `app.version`, `app.icon` and `app.splash` mean on phones
what they mean on the desktop.

```ruby
Werb.configure do |app|
  # ...
  app.mobile orientation: :portrait,   # :portrait, :landscape, :all (the default)
             status_bar: :light,       # :light or :dark text, :hidden (iOS); left out: chosen for you
             background: "#0b1020",    # behind the status bar and while launching
             edge_to_edge: false,      # true: the page draws under the bars itself (env(safe-area-inset-top))
             build: 42                 # build number beside the version, where a store wants one

  app.icon ios: "art/ios.png", android: "art/android.png"   # your own PNG for one system

  app.ios identity: "Apple Distribution: Your Company (TEAMID)", profile: "ios/app.mobileprovision"
  app.android keystore: "android/release.p12", password: ENV["ANDROID_KEYSTORE_PASSWORD"]
end
```

Without `background:`, the splash's background is used while the app
starts. On iOS the colour behind the status bar then follows the page's own
background; on Android it stays (the web view does not say what the page's is).

## What a developer needs

| To do this | You need |
|---|---|
| `werb build android`, `werb dist android` | Ruby. Nothing else: no Android SDK, no Gradle, no Java. Works on macOS, Linux and Windows. |
| `werb dev android`, `werb preview android` | `adb` (Android SDK platform-tools) and an emulator or a phone with USB debugging. |
| `werb build ios`, `werb dist ios` | A Mac. `codesign` and `sips` are part of macOS. Xcode is optional for a test build; a build for the App Store needs it (its `actool` compiles the icon into the form the store asks for, and the launch colour). |
| `werb dev ios`, `werb preview ios` | A Mac with Apple Silicon, and Xcode (the Simulator is part of it). |
| An iPhone, TestFlight, the App Store | Your Apple Developer membership: a signing identity in your keychain and a provisioning profile for `app.identifier`. Set `app.ios identity:` and `profile:`. |
| Handing out an .apk | Your own key in a PKCS #12 keystore (`keytool -genkeypair -storetype PKCS12 -keystore release.p12 -alias release -keyalg RSA -keysize 2048 -validity 10000`). Set `app.android keystore:` and `password:`. Keep both out of the repository. |

Nobody using werb installs Spinel, a C compiler, the NDK, Swift, Kotlin or
Java. The shells are in the gem, already compiled, as on the desktop:

    shells/ios-arm64/werb             iPhone and iPad
    shells/ios-simulator-arm64/werb   the Simulator on Apple Silicon
    shells/android-arm64/werb         Android phones and emulators (arm64); it goes into the .apk as libwerb.so

Name, address, icon, splash and the mobile settings are data: `werb build`
writes them to `werb.conf` inside the app (`key=value` lines, as
`desktop.conf` on the desktop) and the shell reads them when it starts.
Nothing is compiled per app.

## How it works

`shell/mobile.rb` is the shell. It shares `identity.rb` (settings, splash
page) and `desktop_core.rb` (splash, then the app) with the desktop shell.

### iOS: `shell/mobile_ios.rb`

Ruby talks to UIKit and WebKit through the Objective-C runtime, exactly as
`desktop_macos.rb` does to AppKit: `objc_msgSend` declared once per shape of
message. The classes iOS expects are made at run time out of Ruby methods
(`objc_allocateClassPair`, `class_addMethod`):

- `RubyAppDelegate`, handed to `UIApplicationMain`;
- `RubySceneDelegate`, named in Info.plist (`UISceneDelegateClassName`),
  which receives the screen and puts a `WKWebView` on it; it is also the web
  view's navigation and UI delegate;
- `RubyViewController`, for the status bar's style.

The web view is tied to the safe area by Auto Layout, so the page stays
clear of the notch and the home indicator; the colour around it is
`background:`, else the page's own (`underPageBackgroundColor`, observed).
The splash is a second web view laid over the first until the app's first
page has loaded: the app is requested at once and loads behind it, and the
splash is never a page one can swipe back to (`app.splash false`: no splash). `alert()` and
`confirm()` show a `UIAlertController`; its buttons need "blocks", which Ruby
builds as the small records they are, naming a Ruby callback. A link that
asks for a new window opens in the same one. If the address cannot be
reached, a page says so, with "Try again".

`lib/werb/ios.rb` assembles the `.app`: the shell, `werb.conf`, the icon and
an Info.plist written in Ruby. No Xcode project exists at any point.

### Android: `shell/mobile_android.rb`

The app has no Java code (`android:hasCode="false"`). Its screen is
Android's own `NativeActivity`, which loads `libwerb.so` and calls the Ruby
method `Shell.created`. From there Ruby calls Android's Java classes through
JNI: it creates an `android.webkit.WebView` in a `FrameLayout` that keeps
clear of the system bars, with Android's own `WebViewClient` and
`WebChromeClient` (links stay in the web view; `alert()` and `confirm()`
show). A `NativeActivity` draws its window itself; the shell hands the
drawing back (`takeSurface(null)`) so that ordinary views appear. Keys and
touches arrive in Ruby first and are passed on, except Back, which goes back
a page while there is one. The splash is a second web view over the first,
as on iOS. With no Java of our own there is nothing the web view can call
back, so a 20 ms timer asks it whether the page has loaded, until the first
page is up.

`lib/werb/android.rb` assembles the `.apk` in Ruby: the binary
AndroidManifest.xml, the resource table for the icon, the zip with the
library stored on a 16 KB boundary, and the signature (APK Signature Scheme
v2, RSA with SHA-256, through Ruby's OpenSSL). The debug key is made on
first use and kept in `~/.werb/android-debug.pem`.

### Building the shells (maintainers)

    SPINEL=path/to/spinel rake shell:ios shell:android

Spinel turns `shell/mobile.rb` into C on the Mac; Xcode's clang compiles it
for iOS and the NDK's clang for Android, together with Spinel's runtime
library, which the same task builds for each system from Spinel's sources
into `build/`. For Android the shell is a library (`--ext-init werb_boot
--ext-entry Shell.created`). `rake smoke:ios[simulator]` and
`rake smoke:android[serial]` run a sample app and check its trace for
"first page shown". The `mobile` job of `.github/workflows/build-shells.yml`
does the same on GitHub (written, not yet run there).

## How it compares

[benchmarks/MOBILE_RESULTS.md](../benchmarks/MOBILE_RESULTS.md): werb beside Swift,
Kotlin, Flutter, React Native, Tauri and Ruflet, each showing the same page
in the iOS Simulator and an Android emulator (size, time to page, memory,
what must be installed).

## One thing to decide: how Ruby calls JNI

**Every source file is still Ruby, but one of them holds fourteen machine
instructions.** JNI is a table of function pointers, and Spinel's interop
can only call functions that have a name. iOS does not have the problem
(`objc_msgSend` has a name). On Android something must call "the function at
this address", and no function in Android's C library does that with four
arguments and a pointer back (`bsearch`, `qsort` and the like pass two).

What stands there now: `CALLER` in `shell/mobile_android.rb`, an Array of
fourteen arm64 instruction words, each commented, which Ruby copies into
memory at start (`mmap`, `mprotect`) and reaches through `bsearch`. It loads
a function and its arguments from a record, calls it, and stores the answer.
It is why there is no shell for x86_64 Android (old emulators on Intel
computers); that would be a second such Array. The instruction words were
read off the NDK's assembler once; no assembly file is in the repository.

The alternatives, smallest first:

1. **Keep it.** No other language, no extra tool, 56 bytes. But it is
   machine code, written as numbers.
2. **A call-by-address in Spinel.** The right fix: a form of `ffi_func` that
   takes the address at run time. A change to Spinel (github.com/matz/spinel),
   to propose upstream; `CALLER` and the `bsearch` detour would go away.
3. **Spinel's `ffi` package** (`FFI::Function`), which calls by address
   through libffi. No source of ours, but libffi (C) would be compiled for
   Android and linked in, and the shell grows.
4. **A few lines of C** (`ffi_source`). Against the rule; not done.

Until one of these is chosen, Android stays as it is: working, and flagged.

## What is verified, and how

On this Mac (Apple Silicon, Xcode 27.2, Android SDK with NDK 29), 13 December 2026.
Screenshots are in `docs/screenshots/`.

| What | How it was checked |
|---|---|
| iOS shell compiles from Ruby for iPhone and Simulator | `rake shell:ios`; `otool -l` shows platform 2 (iOS) and 7 (Simulator), minimum iOS 15.0 |
| iOS app shows https://example.com | iPhone 17 Pro simulator, iOS 26.4: screenshot `ios-simulator-example-com.png`; trace "first page shown" |
| Splash, icon and name on iOS | `ios-simulator-splash.png` (slow test page), `ios-simulator-home-screen.png` |
| `alert()`, `confirm()` on iOS | test page: `confirm` answered `true` after tapping OK (`ios-simulator-alert.png`) |
| Link with `target="_blank"` on iOS | test page: second page opened in the same view |
| `werb dev ios` | local server started, shown in the Simulator, stopped when the app was closed |
| Android shell compiles from Ruby | `rake shell:android` (NDK 29, API level 24) |
| Android app shows https://example.com | emulator, Android 16 (API 36), arm64: `android-emulator-example-com.png` |
| Splash, icon and name on Android | `android-emulator-splash.png`; launcher icon seen on the home screen |
| `alert()`, `confirm()`, links, Back on Android | test page: `confirm` answered `true`; link opened; Back returned to the first page, Back again left the app (`android-emulator-confirm.png`, `-link.png`) |
| Typing on Android | text field focused, keyboard shown, page resized above it (`android-emulator-keyboard.png`) |
| The .apk made in Ruby is valid | installs on the emulator; `apksigner verify` accepts the v2 signature; `zipalign -c -P 16` accepts the alignment; `aapt2 dump badging` reads the manifest and icon |
| `werb dev android` | local server reached through `adb reverse`; stopped when the app was left |
| Settings, packaging, signature | `ruby -Ilib -Itest test/werb_test.rb` (28 tests; the .apk signature is checked there in Ruby). The same suite passes on GitHub for the branch, on macOS, Linux and Windows |

## What is not verified or not there

- **A real iPhone, and iOS signing.** `werb dist ios` copies the profile,
  takes the entitlements from it and runs `codesign` with your identity. That
  code has never run: no Apple identity was available. Expect to adjust it.
  Uploading to App Store Connect is not part of werb (Transporter or
  `xcrun altool` take the .ipa).
- **A real Android phone, and Android below 16.** Only the API 36 emulator
  was used. The manifest says Android 7 (API 24) and up; untested.
- **Google Play.** Play takes new apps as .aab bundles, not .apk. werb makes
  an .apk (direct download, other stores, testing). Writing an .aab in Ruby
  is possible (protobuf manifest and resources) but is not done.
- **Android, where Java would have to call back.** With no Java class of
  our own, the web view cannot hand these to the shell: file uploads
  (`<input type=file>`), camera and microphone prompts, downloads,
  `mailto:` and `tel:` links, a "could not be reached" page of our own
  (Android's built-in error page shows instead), full-screen video. The
  all-Ruby way to get them: let Ruby also write a small `classes.dex` whose
  classes only declare native methods, implemented in Ruby (no Java source;
  some dozen bytes of Dalvik bytecode for a constructor). Not done; it is
  the same kind of decision as `CALLER`.
- **iOS:** `prompt()` is not shown; downloads are not handled; camera and
  microphone would need usage texts in Info.plist, which `werb.rb` cannot
  set yet. `<input type=file>` uses WebKit's own picker (not tried).
- **Simulators on Intel Macs, x86_64 Android emulators:** no shell.
- **`status_bar: :hidden`** is implemented on iOS only, and was not looked at.
  `edge_to_edge: true` was not looked at on either system.
- **Pages with emoji in the splash text or name on Android:** texts go to
  Java as "modified UTF-8"; characters outside the basic plane may come out wrong.
- **The CI job** for the phone shells has not run.

## Decisions for the owner

1. How Ruby calls JNI on Android (above): keep `CALLER`, or ask Spinel for a
   call-by-address, or link libffi.
2. Whether Ruby may write a `classes.dex` (declarations only) to unlock
   uploads, permissions and downloads on Android.
3. Apple: which team and identity sign the iOS app; then `werb dist ios`
   can be tried for real.
4. Android: the release keystore, and whether Google Play (.aab) matters.
