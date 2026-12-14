[werb](../README.md) · [Getting started](getting-started.md) · [Configuration](configuration.md) · [Commands](commands.md) · [Packaging](packaging.md) · [Bundled apps](bundled.md) · [Signing](signing.md) · **Mobile** · [Benchmarks](benchmarks.md) · [How it works](how-it-works.md) · [Contributing](contributing.md)

# werb on phones: iOS and Android

The same idea as on the desktop: your web app's address, name and icon, in
the web view that is already on the device, with a small runtime written in
Ruby and compiled ahead of time by Spinel. Nothing of your app ships inside
it. werb on phones is for web apps only: there is no native UI toolkit, no
plugin system and no bridge from JavaScript to native code.

```bash
werb dev ios                # this app, served from this folder, in the iOS Simulator
werb preview ios            # the address in werb.rb, in the iOS Simulator
werb build ios              # a development build of the iPhone app, in build/ios-arm64/
werb dist ios               # the release, as an .ipa in dist/

werb dev android            # this app on the connected Android emulator or phone
werb preview android
werb build android          # a development .apk in build/android-arm64/
werb dist android           # the release .apk in dist/
werb dist android --aab     # the release as a bundle for Google Play
werb dist ios android       # both, as on the desktop
```

`--device NAME` chooses the simulator, emulator or phone. `WERB_DEBUG=1`
prints the runtime's trace (window created, splash shown, first page shown):
in the terminal for iOS, in `adb logcat -s werb` for Android.
`werb configure --check` lists what each phone package needs on this computer.

## Development builds and releases

| | `werb build`, `werb dev`, `werb preview` | `werb dist` |
|---|---|---|
| Signed with | Android: a debug key werb makes (`~/.werb/android-debug.pem`). iOS Simulator: ad hoc. iPhone: the development identity and profile found on your Mac | Android: your key (`app.android keystore:`). iOS: the identity and profile found on your Mac (App Store profile first), or the ones `app.ios` names |
| Can be debugged | yes (Android `debuggable`) | no |
| Plain http to this computer | allowed, for `werb dev` | refused: `app.url` must be the deployed address; no cleartext unless `app.url` itself is http |
| Version and build number | from werb.rb | from werb.rb (`app.version`, `app.mobile build:`) |
| Where | `build/<system>/` | `dist/`, named `Name-1.2.3-android.apk`, `-android.aab`, `-ios.ipa`, `-ios-simulator.zip` |

`werb dist ios` signs with what it finds on your Mac: a provisioning profile
that covers `app.identifier` and whose certificate is in your keychain (see
Signing in the README). When nothing fits it still makes an .ipa, named
`-ios-unsigned.ipa`, and says why. `werb dist android` without a keystore
stops with the line to add to werb.rb.

## Settings

In `werb.rb`, beside the desktop settings. `app.name`, `app.url`,
`app.identifier`, `app.version`, `app.icon` and `app.splash` mean on phones
what they mean on the desktop.

```ruby
Werb.configure do |app|
  app.name = "Blue Whale"
  app.url = "https://app.example.com"
  app.identifier = "com.example.bluewhale"
  app.version = "1.4.2"

  # The icon: one square PNG, 512 pixels or more (1024 for the App Store).
  app.icon "art/icon.png", background: "#0b1020", monochrome: "art/shape.png"

  # The launch screen and the splash that follows it.
  app.splash background: "#ffffff", color: "#101114", text: "Starting",
             image: "art/splash.png",                 # default: the icon
             dark: { background: "#101114", color: "#ffffff" }

  app.mobile orientation: :portrait,   # :portrait, :landscape, :all (the default)
             status_bar: :light,       # :light or :dark text, :hidden; left out: chosen to be readable
             background: "#0b1020",    # behind the status bar, instead of the page's own colour
             edge_to_edge: false,      # true: the page draws under the bars itself (env(safe-area-inset-top))
             pull_to_refresh: true,    # pulling the page down from its top loads it again
             loading: false,           # no spinner in the middle of the screen while a page loads (default: shown)
             build: 42                 # build number beside the version, where a store wants one

  # What the page may ask the phone for, with the reason iOS shows the user.
  app.permissions camera: "To scan receipts", microphone: "To record voice notes",
                  location: "To find shops near you", photos: "To save pictures"

  app.ios identity: "Apple Distribution: Your Company (TEAMID)", profile: "ios/app.mobileprovision"
  app.android keystore: "android/release.p12", password: ENV["ANDROID_KEYSTORE_PASSWORD"]
end
```

### Icons

werb makes every icon file itself, from the one PNG, in Ruby
(`lib/werb/image.rb` reads, resizes and writes PNG: area averaging with
premultiplied alpha). No ImageMagick, no `sips`. An icon that is not square,
is smaller than 512 pixels or is not a PNG is refused with a message naming
the setting.

- **Android:** `mipmap-mdpi` to `mipmap-xxxhdpi` (48 to 192 pixels) for
  Android 7, and from Android 8 an adaptive icon: your picture as the
  foreground, scaled to stay inside the safe zone whatever shape the launcher
  cuts, over `background:` (white if you set none). `monochrome:` adds the
  one-colour layer Android 13 uses for themed icons.
- **iOS:** every size iPhone and iPad ask for, as loose PNG files named in
  Info.plist (`CFBundleIcons`), without transparency. That is enough for the
  Simulator (seen) and, by Apple's documentation, for an iPhone. **The App
  Store wants more:** the 1024 pixel icon inside a compiled asset catalog
  (`Assets.car`), which only Xcode's `actool` can write. When Xcode is on the
  Mac, werb calls `actool` and the app has it; without Xcode the app has only
  the loose files and App Store Connect will refuse the upload.

### Launch screen and splash

Two things follow each other and are made to look the same, so that nothing
flashes: the picture the system shows before the app's code runs, and the
splash the runtime shows until your first page is up.

- **iOS:** Info.plist's `UILaunchScreen` names a picture werb writes
  (`WerbLaunch`): the icon, rounded, centred. With the default colours the
  system puts it on white, or on black in dark mode. With your own
  `background:` the picture carries the colour. The runtime then shows the
  same picture in the same place, under a see-through splash page (name and
  progress bar), and removes both when the first page has loaded.
- **Android:** a theme in the resource table werb writes: the window
  background, and from Android 12 the system splash screen's colour and
  picture (`windowSplashScreenBackground`, `windowSplashScreenAnimatedIcon`),
  with a second colour for night mode. The runtime continues as on iOS.
- `app.splash false`: the plain background, no picture, no in-app splash.
- `dark:` sets the colours for dark mode. Without it the defaults are white
  and near black.

Seen frame by frame: `docs/screenshots/ios-launch-sequence.png`,
`android-launch-sequence.png`, and both again in dark mode (`-dark.png`).
On Android one frame of the system's own fade lies between the system splash
and the app's; the colour does not change.

## What a web app can do in it

| | iOS | Android |
|---|---|---|
| `alert()`, `confirm()` | yes | yes |
| `prompt()` | yes | yes (Android's own) |
| Links, Back, swipe back | yes; a link asking for a new window opens in the same one | yes; Back goes back a page, then leaves the app |
| `mailto:`, `tel:`, `sms:`, other apps' links | handed to the system | handed to the system |
| `<input type=file>` | photo library, camera, Files | Android's file chooser |
| Downloads | saved, then iOS's sheet (Save to Files, share) | Android's download manager, into Downloads, with a notice |
| Camera, microphone | iOS asks, with your reason; your own pages are not asked twice | Android asks; granted to your own pages only |
| Position | iOS asks, with your reason, then WebKit asks once more per site | Android asks, then granted to your own pages |
| Cookies and storage between launches | kept | kept (written when the app is left) |
| Rotation | no reload | no reload |
| Address cannot be reached | a page saying so, with "Try again" | the same |
| Pull to refresh | `pull_to_refresh: true`: iOS's own refresh control | `pull_to_refresh: true`: a disc with a turning ring, drawn by a script werb runs in the page (below) |
| A page takes its time (link, form, reload) | iOS's spinner on a small plate in the middle, after 0.3 s; `loading: false` for none | Android's spinner on a disc in the middle, after 0.3 s; `loading: false` for none |
| Web view crashed or updated under the app | iOS reloads | the screen is made again |
| No web view on the device | cannot happen | a notice, and the app closes |

Out of scope, and not there: push notifications, deep links, anything in the
background, in-app purchases.

## What a developer needs

| To do this | You need |
|---|---|
| `werb build android`, `werb dist android` (.apk and .aab) | Ruby. Nothing else: no Android SDK, no Gradle, no Java. Works on macOS, Linux and Windows. |
| `werb dev android`, `werb preview android` | `adb` (Android SDK platform-tools) and an emulator or a phone with USB debugging. |
| `werb build ios`, `werb dist ios` | A Mac (`codesign` and `ditto` are part of macOS). Xcode only for the App Store icon (above). |
| `werb dev ios`, `werb preview ios` | A Mac with Apple Silicon, and Xcode (the Simulator is part of it). |
| An iPhone, TestFlight, the App Store | Your Apple Developer membership: a signing identity in your keychain and a provisioning profile for `app.identifier`. werb finds them; `app.ios identity:` and `profile:` choose by hand. |
| Handing out an .apk, Google Play | Your own key in a PKCS #12 keystore (`keytool -genkeypair -storetype PKCS12 -keystore release.p12 -alias release -keyalg RSA -keysize 2048 -validity 10000`). Set `app.android keystore:` and `password:`. Keep both out of the repository. |

Nobody using werb installs Spinel, a C compiler, the NDK, Swift, Kotlin or
Java. The runtimes are in the gem, already compiled, as on the desktop:

    shells/ios-arm64/werb             iPhone and iPad
    shells/ios-simulator-arm64/werb   the Simulator on Apple Silicon
    shells/android-arm64/werb         Android phones, and emulators on Apple Silicon
    shells/android-x86_64/werb        Android emulators on Intel and AMD computers

A development .apk and the .aab carry both Android runtimes (`lib/arm64-v8a`, `lib/x86_64`). The release .apk carries arm64 only, which is what phones have; `app.android processors: %w[arm64 x86_64]` adds the other.
Name, address, icon, splash and the mobile settings are data: `werb build`
writes them to `werb.conf` inside the app and the runtime reads them when it
starts. Nothing is compiled per app.

## How it works

`shell/mobile.rb` is the runtime. It shares `identity.rb` (settings, splash
page) and `desktop_core.rb` (splash, then the app) with the desktop one.

### iOS: `shell/mobile_ios.rb`

Ruby talks to UIKit and WebKit through the Objective-C runtime, exactly as
`desktop_macos.rb` does to AppKit: `objc_msgSend` declared once per shape of
message. The classes iOS expects are made at run time out of Ruby methods
(`objc_allocateClassPair`, `class_addMethod`): `RubyAppDelegate`,
`RubySceneDelegate` (named in Info.plist; also the web view's navigation, UI
and download delegate) and `RubyViewController` (status bar). Where WebKit
hands over a "block" to be answered, Ruby answers it through `NSInvocation`;
where UIKit wants one, Ruby builds the small record a block is.

`lib/werb/ios.rb` assembles the `.app` and the `.ipa`: the runtime,
`werb.conf`, the icons, the launch picture and an Info.plist written in Ruby.
No Xcode project exists at any point.

### Android: `shell/mobile_android.rb`

The screen is `werb.Screen`, a subclass of Android's `NativeActivity`, which
loads `libwerb.so` and calls the Ruby method `Shell.created`. From there Ruby
calls Android's Java classes through JNI: a `WebView` in a `FrameLayout` that
keeps clear of the system bars, the splash over it, and so on.

`lib/werb/android.rb` writes the `.apk` in Ruby: the binary
AndroidManifest.xml, the resource table (colours, icons, the theme), the zip
with the libraries on 16 KB boundaries, and the signature (APK Signature
Scheme v2, through Ruby's OpenSSL). `lib/werb/bundle.rb` writes the `.aab`
from the same parts: manifest and resources in protocol buffers, and a .jar
signature.

Two things in it are unusual and were decided on purpose. Both are flagged
again at the end.

**1. `CALLER`: machine instructions as numbers.** JNI is a table of function
pointers, and Spinel's interop can only call functions that have a name.
`CALLER` in `shell/mobile_android.rb` is an Array of fourteen arm64
instruction words, each commented, which Ruby copies into memory at start
and reaches through `bsearch`: it loads a function and its arguments from a
record, calls it, and stores the answer. `CALLER_X86_64` is the same in 41
bytes for Intel and AMD processors. They were read off the NDK's assembler
once; no assembly file is in the repository. The clean fix is a
call-by-address in Spinel itself (to propose upstream), after which both
arrays go away.

**2. `classes.dex`, written by Ruby (an experiment).** Android hands some
events only to a Java object of the app's own: a chosen file, a permission
prompt, a download, a link to another app, a failed page. `lib/werb/dex.rb`
therefore writes a `classes.dex` of 2248 bytes, as bytes, from Ruby. No Java
or Kotlin source exists, and neither `javac` nor `d8` is used. It declares
four classes and nothing else:

| Class | Extends | Methods declared `native` (their bodies are Ruby, in `libwerb.so`) |
|---|---|---|
| `werb.Screen` | `NativeActivity` | `onActivityResult`, `onRequestPermissionsResult` |
| `werb.Pages` | `WebViewClient` | `shouldOverrideUrlLoading`, `onPageStarted`, `onPageFinished`, `onReceivedError`, `onRenderProcessGone` |
| `werb.Asks` | `WebChromeClient` | `onShowFileChooser`, `onPermissionRequest`, `onProgressChanged`, `onGeolocationPermissionsShowPrompt` |
| `werb.Downloads` | `Object`, implements `DownloadListener` | `onDownloadStart` |

The only bytecode in it is each class's constructor: call the parent's
constructor, return (two instructions). Ruby registers its methods for the
native ones with JNI's `RegisterNatives`. Android's own `dexdump` reads the
file, and Android 14 and 16 load it. The experiment lives in its own commits
(`053958f`, `bc07892`, `9c0c26d`) and can be reverted; without it the Android
app still shows pages, but loses uploads, permissions, downloads, links to
other apps and its own "could not be reached" page.

### Pull to refresh and the loading spinner

**The spinner** is the system's own on both: `UIActivityIndicatorView` on a
small plate of the system's frosted material on iOS, an indeterminate
`ProgressBar` on a disc on Android, in the middle of the page, light or dark
as the phone is. It is asked for when a page begins to load and shown only
if the page is still loading 0.3 s later, so quick pages show none. It is
not shown for the first page (the splash has its own progress) nor while a
pull to refresh is under way, it lets touches through, and it is put away
when the page has finished, failed, turned out to be a download or was given
up for another. On Android the first word that a link was followed is the
load's progress (`onProgressChanged`); `onPageStarted` comes only once the
server has answered, which is too late for a slow server. A frame inside a
page that loads slowly does not bring the spinner up.

**Pull to refresh on iOS** is `UIRefreshControl` on the web view's scroll
view. **Android** has no such view without an extra Java library (AndroidX),
so werb teaches the page the gesture: after each page load the web view runs
a short script in it (`PULL_SCRIPT` in `shell/mobile_android.rb`, 2.2 KB of
JavaScript kept as text in the Ruby runtime). This was chosen over a touch
listener in the dex because only the page knows what is scrollable under the
finger: the script starts a pull only when the page and every element under
the finger are scrolled to their very top, the finger goes down more than
sideways, and nothing in the page has claimed the touch (a map, a slider) or
opted out with CSS `overscroll-behavior`. It only listens (its listeners are
passive), so scrolling is never slowed or blocked. While the finger pulls, a
disc with a ring follows it; let go past the mark (about 140 points of
travel) and the ring spins while the page asks for the address
`werb:refresh`, which the runtime answers by loading the page again, once.
Let go earlier and the disc goes away. The disc is drawn through
`element.style`, which a content security policy does not forbid.

### Building the runtimes (maintainers)

    SPINEL=path/to/spinel rake shell:ios shell:android

Spinel turns `shell/mobile.rb` into C on the Mac; Xcode's clang compiles it
for iOS and the NDK's clang for Android (arm64 and x86_64), together with
Spinel's runtime library, which the same task builds for each system.

    rake smoke:ios[simulator]  smoke:android[serial]      a development build shows its page
    rake packages:ios[simulator]                          build and dist from one werb.rb; the .ipa checked;
                                                          the release installed in the Simulator; page checked
    rake packages:android[serial]                         the same; the release .apk installed; version, not
                                                          debuggable, page checked
    rake packages:mobile[simulator,serial]                both

The `ios` and `android` jobs of `.github/workflows/ci.yml` run the two
package checks on every push: on a macOS runner with the Simulator, and on a
Linux runner with an x86_64 emulator.

## How it compares

[benchmarks/MOBILE_RESULTS.md](../benchmarks/MOBILE_RESULTS.md): werb beside Swift,
Kotlin, Flutter, React Native, Tauri and Ruflet, each showing the same page
in the iOS Simulator and an Android emulator (size, time to page, memory,
what must be installed).

## What is verified, and how

On one Mac (Apple Silicon, Xcode 27.2, Android SDK), 13 December 2026, and
on GitHub's runners. Screenshots are in `docs/screenshots/`.

| What | How it was checked |
|---|---|
| Release .apk from `werb dist android` | `rake packages:android` on the arm64 emulator (Android 16) and on GitHub (x86_64 emulator, Android 14): installed from `dist/`, version and build number read back, not debuggable, "first page shown" (`android-release-apk.png`). `apksigner verify` accepted an earlier build of it |
| Release .aab from `werb dist android --aab` | `bundletool validate` accepts it; `jarsigner -verify` says verified; the .apk bundletool makes from it installs and shows the page (`android-from-aab.png`). bundletool was the copy in Gradle's cache; nothing was installed |
| Release for the Simulator from `werb dist ios-simulator` | `rake packages:ios`, here (iOS 26.4) and on GitHub: unzipped from `dist/`, installed, "first page shown" (`ios-simulator-release.png`) |
| .ipa from `werb dist ios` | same task: `Payload/Name.app`, `codesign --verify --strict` (ad hoc identity), version, build number, iPhoneOS, no local-network exception, icons and launch picture present |
| x86_64 Android runtime | only on GitHub's emulator (this Mac's emulators are arm64) |
| iPad, and iOS 17 | iPad Air 11-inch simulator, iOS 17.4: page and home-screen icon (`ipad-ios17-example-com.png`, `ipad-home-screen.png`) |
| Launch without a flash, light and dark | screen recordings cut into frames, both systems (`*-launch-sequence*.png`) |
| iOS: `prompt()` | text typed, the page received it (`ios-prompt.png`) |
| iOS: download | attachment link: share sheet with the file, 32 bytes (`ios-download.png`) |
| iOS: `<input type=file>` | picker shown, photo chosen, the page read name and size (`ios-file-input.png`, `ios-file-chosen.png`) |
| iOS: camera | the page got a video track. The Simulator showed no system prompt for it, so the reason text was not seen |
| iOS: position | iOS's prompt with the reason from `app.permissions`, WebKit's prompt, then the coordinates set on the Simulator (`ios-location-permission.png`, `ios-position.png`) |
| iOS: `sms:` link | Messages opened with the number (`ios-external-link.png`) |
| iOS: cookies | a counter in a cookie went up across quitting and starting the app. (In the Simulator it also went on counting in a second sample app showing the same address, which was not looked into) |
| iOS: web view process stopped | its process killed from the Mac: the page loaded again |
| iOS: pull to refresh, rotation | one pull, one reload; rotated without reloading (`ios-rotated.png`) |
| Loading spinner, iOS | slow test page (3 s): spinner in the middle about 0.4 s after the tap, gone when the page came, in light and dark mode (`ios-loading-spinner.png`, `-dark.png`); none for a fast page; gone when a slow link became a download; none left after a failed page; none during pull to refresh |
| Loading spinner, Android | the same slow page: spinner after the delay, gone when the page came, light and dark (`android-loading-spinner.png`, `-dark.png`); none for a fast page; none left after a failed page, a load given up for another, or a slow download; a slow frame inside the page shows none; `loading: false` shows none |
| Pull to refresh, Android | one pull: the disc follows the finger, spins, and the server counted exactly one more load (`android-pull-to-refresh.png`, `-loading.png`); a short pull, a pull with the page scrolled down, and a pull inside a scrolled container of the page's own did not reload; also seen in dark mode |
| Android: camera | Android's prompt, then a video track (`android-camera-permission.png`) |
| Android: file chooser, download, `mailto:` | file chosen and read by the page; file in Downloads; Gmail opened (`android-file-chosen.png`, `android-download.png`, `android-mailto.png`) |
| Android: `prompt()` | Android's dialog; the page received the text (`android-prompt.png`) |
| Android: cookies, rotation, unreachable page, Back | `android-cookie-kept.png`, `android-rotated.png`, `android-unreachable.png` |
| `status_bar: :hidden` with `edge_to_edge: true` | both systems (`*-hidden-bar-edge-to-edge.png`) |
| Settings, icons, PNG code, packaging, signatures, the dex | `rake test` (32 tests); it passes on GitHub on macOS, Linux and Windows |

## What is not verified or not there

- **A real iPhone.** `werb dist ios` found the development identity and the
  profile for any app on the author's Mac, signed with them, and
  `codesign --verify --strict` accepts the result with the right team and
  app identifier. It has not been installed on a phone, an App Store
  profile has not gone through, and uploading to App Store Connect is not
  part of werb.
- **The App Store icon without Xcode** (see Icons).
- **A real Android phone.** Emulators only: Android 16 (arm64) and 14
  (x86_64). The manifest says Android 7 and up; nothing below 14 was run.
- **An upload to Google Play** of the .aab.
- **Position on Android:** the prompts appear and are granted, but the
  emulator gave no position (the page reported a timeout), so no value was seen.
- **No web view on an Android device:** the code is there; the emulator's
  web view could not be removed to try it.
- **Android launcher masks:** the adaptive icon was seen in the launcher's
  one shape; other shapes and the themed (monochrome) icon were not looked at.
- **The spinner lets touches through:** so made on both systems (not a thing to tap on Android, no user interaction on iOS), not tried by tapping under it. On iOS a load given up by the user (swipe back while loading) was not tried, and `loading: false` was checked on Android only.
- **Pull to refresh on Android** is seen on the emulator's WebView only (Android 16); real pages with their own pull gestures, and pages with `edge_to_edge: true`, were not tried. Back on the "could not be reached" page stays on it, and Back while the very first link is still loading leaves the app: both as before this work.
- **`edge_to_edge: true` on its own** was looked at on Android only.
- **iOS `mailto:` and `tel:`:** the Simulator has no Mail or Phone; `sms:` went through the same code.
- **Simulators on Intel Macs:** no runtime.
- **Names with emoji on Android:** texts go to Java as "modified UTF-8";
  characters outside the basic plane may come out wrong.

## Decisions for the owner

1. **`CALLER`** stays as it is, as decided, now in two arrays (arm64,
   x86_64). Proposing a call-by-address to Spinel would remove both.
2. **The Ruby-written `classes.dex`** is an experiment: keep it, or revert
   its three commits and lose the Android features listed above.
3. **Apple:** which team, identity and profile sign the iOS app; then
   `werb dist ios` can be tried on a phone for the first time.
4. **Android:** the release keystore; then the .aab can be tried on Google Play.
