# Mobile benchmark: one full-screen web view showing https://alkimist.dev/

Date: 2026-12-13, run from 01:34 to 01:59 local time.
Machine: MacBook (Mac14,7), Apple M2, 24 GB RAM, macOS 27.0.1 (26A434), Xcode 27.2.
iOS: the Simulator, iPhone 17 Pro, iOS 26.4. Android: an emulator, Android 16
(API 36), arm64, System WebView 133.0.6943.137. **No real phone was used.**

Each tool builds the smallest app that shows the public page
https://alkimist.dev/ in one full-screen web view. 5 measured runs per app
and system after 1 discarded warm-up run, round-robin across the apps.
`benchmarks/mobile_harness.rb` measures; the comparison apps are Swift,
Kotlin, Dart, JavaScript and Rust, so they are not in this repository (they
were built in a folder beside it, `bench_mobile/`).

werb here is the `mobile` branch at commit 9c2c2fb.

## Results

### iOS Simulator

| Tool | Version | .app run in the Simulator | zipped | .app for iPhone (release, unsigned) | zipped | Time to page finished: median (min–max) | Memory (RSS) app / WebKit helpers | phys_footprint app / helpers | Page drawn |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| werb | werb 0.1.0 (mobile branch) | 0.40 MB | 0.18 MB | 0.39 MB | 0.17 MB | 2301 ms (2164–2407) | 224 MB / 516 MB | 25 MB / 82 MB | 5/5 |
| Swift (UIKit + WKWebView) | Swift 6.4.2 (Xcode 27.2) | 0.09 MB | 0.02 MB | 0.09 MB | 0.02 MB | 2330 ms (2139–2355) | 239 MB / 515 MB | 28 MB / 82 MB | 5/5 |
| Flutter | Flutter 3.44.8, webview_flutter 4.14.1 | 146.10 MB (debug) | 46.30 MB | 15.05 MB | 6.23 MB | 3121 ms (2907–3246) (debug) | 363 MB / 517 MB (debug) | 113 MB / 81 MB | 5/5 |
| React Native | React Native 0.89.0, react-native-webview 14.0.1 | 18.90 MB | 5.59 MB | 18.83 MB | 5.49 MB | 2567 ms (2417–2722) | 240 MB / 515 MB | 29 MB / 83 MB | 5/5 |
| Rust (Tauri 2 mobile) | Tauri 2.13.1 (wry 0.58.2) | 7.17 MB | 1.98 MB | 7.17 MB | 1.97 MB | not measured | 228 MB / 514 MB | 28 MB / 81 MB | 5/5 |
| Ruflet | ruflet 0.0.23 (Flutter 3.44.8) | 216.11 MB (debug) | 67.45 MB | 40.82 MB | 16.26 MB | 3824 ms (3559–3888) (debug) | 455 MB / 515 MB (debug) | 172 MB / 82 MB | 5/5 |
| werb (default splash) | werb 0.1.0 (mobile branch) | 0.40 MB | 0.18 MB | 0.39 MB | 0.18 MB | 2444 ms (2260–2848) | 226 MB / 740 MB (see caveat 3) | 26 MB / 107 MB | 5/5 |

### Android emulator

| Tool | Version | .apk (arm64) | Time to page finished: median (min–max) | Memory (PSS) app / web view renderer | RSS app / renderer | Page drawn |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| werb | werb 0.1.0 (mobile branch) | 0.42 MB | 2280 ms (2045–2900) | 83 MB / 88 MB | 196 MB / 237 MB | 5/5 |
| Kotlin (Activity + WebView) | Kotlin 1.8.20, R8 | 0.01 MB | 2039 ms (1910–2372) | 80 MB / 88 MB | 193 MB / 236 MB | 5/5 |
| Flutter | Flutter 3.44.8, webview_flutter 4.14.1 | 15.18 MB | 3314 ms (2457–3530) | 117 MB / 82 MB | 242 MB / 236 MB | 5/5 |
| React Native | React Native 0.89.0, react-native-webview 14.0.1 | 18.86 MB | 3144 ms (2562–3472) | 109 MB / 88 MB | 225 MB / 237 MB | 5/5 |
| Rust (Tauri 2 mobile) | Tauri 2.13.1 (wry 0.58.2) | 5.82 MB | 2908 ms (2155–3592) | 95 MB / 88 MB | 210 MB / 237 MB | 5/5 |
| Ruflet | ruflet 0.0.23 (Flutter 3.44.8) | 46.26 MB | not measured | 152 MB / 66 MB | 277 MB / 218 MB | 5/5 |
| werb (default splash) | werb 0.1.0 (mobile branch) | 0.42 MB | 2104 ms (1789–2611) | 81 MB / 88 MB | 197 MB / 238 MB | 5/5 |

MB for sizes = 1,000,000 bytes; MB for memory = MiB (1,048,576 bytes).
The first werb row is built with `app.splash false`, as in the desktop
benchmark; the last row is the same app with the default splash. It is a
note, not an eighth tool.
"Page drawn": the screenshot taken after the memory reading is not a flat
colour (file size over 60 KB). One screenshot of every app on each system
(run 3) was also looked at: all fourteen show the page.

### Every measured run

Times in ms; `–` where there was no line to time (see caveats 4 and 5).

| App | iOS Simulator | Android emulator |
| --- | --- | --- |
| werb | 2301, 2407, 2290, 2164, 2333 | 2143, 2900, 2280, 2045, 2697 |
| Swift | 2330, 2355, 2139, 2288, 2334 | |
| Kotlin | | 2025, 2372, 2039, 1910, 2062 |
| Flutter | 2907, 3189, 3050, 3121, 3246 | 3530, 3493, 2820, 3314, 2457 |
| React Native | 2722, 2487, 2567, 2690, 2417 | 3404, 3144, 2562, 2564, 3472 |
| Tauri | –, –, –, –, – | 2908, 3592, 2433, 2155, 3451 |
| Ruflet | 3824, 3630, 3844, 3888, 3559 | –, –, –, –, – |
| werb (default splash) | 2260, 2848, 2444, 2717, 2406 | 2611, 2240, 1928, 2104, 1789 |

Exact sizes in bytes (Simulator .app, its zip; iPhone .app, its zip; .apk):
werb 395125, 177362; 391251, 174835; 419161 ·
Swift 94512, 19852; 92163, 18099 ·
Kotlin 12709 (.apk) ·
Flutter 146099387, 46301270; 15045085, 6231122; 15183680 ·
React Native 18901432, 5590049; 18834359, 5489036; 18857641 ·
Tauri 7169100, 1979204; 7172778, 1965164; 5818624 ·
Ruflet 216109532, 67451877; 40815740, 16264091; 46262133.

## How it was measured

- **Size.** iOS: the sum of the sizes of every file in the `.app`, and the
  size of `ditto -c -k --keepParent` of it (what an .ipa weighs, give or take
  its signature). Two builds are listed: the one that ran in the Simulator
  and a release build for iPhone, unsigned and never run. Android: the size
  of the signed .apk, arm64 only for every tool.
- **Time to page finished.** A monotonic clock on the Mac, read just before
  `xcrun simctl launch` (iOS) or `adb shell am start` (Android) and again
  when the line the app writes on "page finished loading" arrives: on the
  app's console for iOS, in `logcat` for Android. It includes the launch
  command, process start, the web view, the network fetch of the page and
  the delivery of the line. The page comes from the internet; the round-robin
  order spreads the network's variance over the apps.
- **Memory**, 10 s after the page finished. iOS: the app is a process on the
  Mac; `ps` gives its RSS and `footprint` its phys_footprint. WebKit draws
  the page in helper processes (`WebContent`, `Networking`, `GPU`); those
  that appeared after the launch are summed. Android: `dumpsys meminfo` for
  the app (TOTAL PSS, TOTAL RSS) and for the web view's sandboxed renderer
  process that appeared after the launch.
- Between runs the app is stopped (`simctl terminate`, `am force-stop`), with
  a 2 s pause.

## What a developer must install to build

| Tool | For Android | For iOS |
| --- | --- | --- |
| werb | Ruby and the gem. Nothing else: the .apk is written and signed in Ruby. (`adb` to run it on an emulator or phone.) | A Mac, Ruby and the gem. Xcode for the Simulator and for the App Store form of the icon; not to assemble the app. |
| Swift | | Xcode. (Here: `swiftc` and a hand-written Info.plist, no Xcode project.) |
| Kotlin | A JDK, the Android SDK (platform, build-tools) and a Kotlin compiler; normally Android Studio or Gradle with the Android plugin. (Here: without Gradle, with Android Studio's kotlinc and the SDK's R8, aapt2, zipalign and apksigner.) | |
| Flutter | The Flutter SDK, a JDK, the Android SDK; Gradle and the Android plugin are downloaded by the build. | The Flutter SDK, Xcode, CocoaPods. On this machine the deployment target had to be raised from 13.0 to 15.0 by hand (Xcode 27.2 refuses lower). |
| React Native | Node and npm (343 MB of `node_modules`), a JDK, the Android SDK and NDK; Gradle is downloaded by the build. `ANDROID_HOME` must be set. | Node and npm, Xcode, CocoaPods (485 MB of Pods). A UTF-8 locale must be set or `pod install` stops. |
| Rust (Tauri 2 mobile) | Rust with the Android target (the toolchain with three mobile targets: 1.4 GB), Node for the Tauri CLI, a JDK, the Android SDK and NDK. | Rust with the iOS targets, Node, Xcode, and from Homebrew: xcodegen, CocoaPods, libimobiledevice. On this machine `tauri ios build` refused to run (caveat 4) and the app was built by hand. |
| Ruflet | Ruby and the ruflet gems, the Flutter SDK and everything Flutter needs, plus the workarounds of caveat 6. | The same, plus Xcode and CocoaPods. |

## Caveats

1. **Simulator and emulator, not phones.** An app in the iOS Simulator is a
   Mac process using the Mac's WebKit build for the Simulator; the Android
   emulator is a virtual machine. Times and memory say how the tools compare
   on this Mac, not what a phone would show. Sizes are the real thing, except
   as caveat 2 says.
2. **Flutter and Ruflet ran in debug mode on iOS.** Flutter has no release
   mode for the Simulator, so their Simulator rows (size, time, memory) are
   of debug builds with Dart's JIT. Their release size is in the iPhone
   column; their release speed and memory on iOS were not measured. Every
   other row is a release build. The Android rows are all release builds.
3. **This run found a leak in werb, since fixed.** With the default splash,
   werb on iOS kept the splash's web view alive after removing it from the
   screen, and with it a fourth WebKit process (740 MB of helpers against
   516 MB). The fix is commit 42d7bcd; one run afterwards showed three
   helpers and 520 MB (2231 ms). The table is the run before the fix. A
   second full run with the fixed runtime was started and abandoned: the page
   began to take about 20 s to answer every other request (also to `curl`),
   which has nothing to do with the apps.
4. **Tauri on iOS has no time.** The line its `on_page_load` hook writes
   arrived in neither the app's console nor the system log, although the same
   code's line arrives on Android and the page is drawn. Its memory was read
   18 s after launch instead. Also, `tauri ios build --target aarch64-sim`
   stopped with "Xcode Simulator SDK 27.2 is not installed" (the newest
   simulator runtime here is 27.0), so the Rust library was built with cargo
   and the generated Xcode project with xcodebuild, by hand; and with a Swift
   toolchain from swiftly first on the PATH that build did not finish until
   `/usr/bin` was put first.
5. **Ruflet on Android has no time.** Its page-finished handler runs in the
   embedded Ruby, whose standard error cannot be read on Android. Memory was
   read 18 s after launch.
6. **Ruflet did not build as installed**, as in the desktop benchmark:
   `ruflet build apk --self` needed a `ruby_runtime` from a local checkout
   (copied for this run), an import added for
   `CupertinoPageTransitionsBuilder`, the iOS deployment target raised to
   15.0, and Flutter's build step run by hand. Nobody without that checkout
   can reproduce its rows.
7. **The lines that stop the clock are not the same event in every tool.**
   Swift and werb on iOS: `webView(_:didFinish:)`. Kotlin: `onPageFinished`.
   werb on Android has no Java of its own to be called back, so it asks the
   web view every 20 ms whether its progress has reached 100: up to 20 ms
   late. Flutter: the plugin's `onPageFinished` in Dart. React Native: the
   JavaScript `onLoadEnd`, which on iOS reaches the harness through the
   system log (`log stream`), whose delay is unknown. Differences of a few
   tens of milliseconds between tools are inside this.
8. **The network is most of the time.** About 2 s of every run is fetching
   and drawing the page. The spread within one app (for example werb on
   Android: 2045–2900 ms) is larger than most differences between apps.
   Read the medians as: werb, Swift and Kotlin are level; Flutter, React
   Native and Ruflet are slower by a few hundred milliseconds to 1.5 s.
9. **The smallest apps are not typical ones.** The Kotlin app is a bare
   `Activity` without AndroidX, shrunk by R8: 12.7 KB; a project from Android
   Studio's template, with AndroidX, is larger (not built here). The Swift app has no icon; the
   werb apps carry theirs (about 40 KB on iOS). React Native's .apk is the
   template's release build, which does not minify.
10. **werb's Android runtime** is the one described in `docs/mobile.md`,
    including the fourteen machine instructions through which Ruby calls JNI.
11. **Layout.** Tauri and Ruflet draw the page under the status bar on
    Android; the others keep it below.

## Re-running

```bash
# the apps: see apps.json in the folder (format at the top of the harness)
ruby benchmarks/mobile_harness.rb path/to/bench_mobile --ios <simulator udid> --android <emulator serial>
ruby benchmarks/mobile_harness.rb path/to/bench_mobile --report
```
