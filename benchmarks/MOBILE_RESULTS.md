# Mobile benchmark: one full-screen web view showing https://alkimist.dev/

Date: 2026-12-13, run from 04:20 to 04:43 local time (the third full run; the earlier two are described in caveat 3).
Machine: MacBook (Mac14,7), Apple M2, 24 GB RAM, macOS 27.0.1 (26A434), Xcode 27.2.
iOS: the Simulator, iPhone 17 Pro, iOS 26.4. Android: an emulator, Android 16
(API 36), arm64, System WebView 133.0.6943.137. **No real phone was used.**

Each tool builds the smallest app that shows the public page
https://alkimist.dev/ in one full-screen web view. 5 measured runs per app
and system after 1 discarded warm-up run, round-robin across the apps.
`benchmarks/mobile_harness.rb` measures; the comparison apps are Swift,
Kotlin, Dart, JavaScript and Rust, so they are not in this repository (they
were built in a folder beside it, `bench_mobile/`).

werb here is the `mobile` branch at commit cbeacd2, on Android as `werb dist` makes it
(the release, signed with a throwaway key), in the Simulator as `werb build
ios-simulator` makes it (the same runtime file as the release).

## Results

> **Sizes since this run (2026-12-13, later the same day).** The runtimes were
> rebuilt for size (whole-program optimisation, no big-number support, no
> unwind tables) and the release .apk now carries the phone processor only.
> werb today: release .apk 0.31 MB (was 0.97), iPhone .app 0.29 MB (was
> 0.46), .ipa 0.12 MB (was 0.20). Both smaller runtimes were run once and
> showed their page (iOS Simulator; arm64 Android emulator, Android 16).
> Times and memory below were measured with the earlier runtimes and have
> not been measured again.

### iOS Simulator

| Tool | Version | .app run in the Simulator | zipped | .app for iPhone (release, unsigned) | zipped | Time to page finished: median (min–max) | Memory (RSS) app / WebKit helpers | phys_footprint app / helpers | Page drawn |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| werb | werb 0.2.0 (mobile branch) | 0.45 MB | 0.20 MB | 0.46 MB | 0.20 MB | 2233 ms (2098–2253) | 229 MB / 546 MB | 22 MB / 76 MB | 5/5 |
| Swift (UIKit + WKWebView) | Swift 6.4.2 (Xcode 27.2) | 0.09 MB | 0.02 MB | 0.09 MB | 0.02 MB | 2218 ms (2105–2230) | 246 MB / 545 MB | 26 MB / 76 MB | 5/5 |
| Flutter | Flutter 3.44.8, webview_flutter 4.14.1 | 146.10 MB (debug) | 46.30 MB | 15.05 MB | 6.23 MB | 2914 ms (2621–3019) (debug) | 388 MB / 545 MB (debug) | 111 MB / 76 MB | 5/5 |
| React Native | React Native 0.89.0, react-native-webview 14.0.1 | 18.90 MB | 5.59 MB | 18.83 MB | 5.49 MB | 2362 ms (2191–2624) | 247 MB / 548 MB | 25 MB / 77 MB | 5/5 |
| Rust (Tauri 2 mobile) | Tauri 2.13.1 (wry 0.58.2) | 7.17 MB | 1.98 MB | 7.17 MB | 1.97 MB | not measured | 236 MB / 545 MB | 26 MB / 76 MB | 5/5 |
| Ruflet | ruflet 0.0.23 (Flutter 3.44.8) | 216.11 MB (debug) | 67.45 MB | 40.82 MB | 16.26 MB | 3281 ms (3232–3340) (debug) | 459 MB / 545 MB (debug) | 174 MB / 76 MB | 5/5 |
| werb (default splash) | werb 0.2.0 (mobile branch) | 0.45 MB | 0.20 MB | 0.46 MB | 0.20 MB | 2255 ms (2186–2310) | 234 MB / 553 MB | 23 MB / 78 MB | 5/5 |

### Android emulator

| Tool | Version | .apk | Time to page finished: median (min–max) | Memory (PSS) app / web view renderer | RSS app / renderer | Page drawn |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| werb | werb 0.2.0 (mobile branch) | 0.97 MB | 2025 ms (1940–2321) | 94 MB / 103 MB | 197 MB / 237 MB | 5/5 |
| Kotlin (Activity + WebView) | Kotlin 1.8.20, R8 | 0.01 MB | 1890 ms (1675–2423) | 91 MB / 103 MB | 194 MB / 236 MB | 5/5 |
| Flutter | Flutter 3.44.8, webview_flutter 4.14.1 | 15.18 MB | 3171 ms (2554–3261) | 128 MB / 98 MB | 242 MB / 237 MB | 5/5 |
| React Native | React Native 0.89.0, react-native-webview 14.0.1 | 18.86 MB | 2377 ms (2130–3413) | 120 MB / 103 MB | 225 MB / 237 MB | 5/5 |
| Rust (Tauri 2 mobile) | Tauri 2.13.1 (wry 0.58.2) | 5.82 MB | 2370 ms (1868–3134) | 106 MB / 103 MB | 211 MB / 237 MB | 5/5 |
| Ruflet | ruflet 0.0.23 (Flutter 3.44.8) | 46.26 MB | not measured | 161 MB / 82 MB | 276 MB / 220 MB | 5/5 |
| werb (default splash) | werb 0.2.0 (mobile branch) | 0.97 MB | 2525 ms (2313–2883) | 97 MB / 104 MB | 201 MB / 238 MB | 5/5 |

MB for sizes = 1,000,000 bytes; MB for memory = MiB (1,048,576 bytes).
The first werb row is built with `app.splash false`, as in the desktop
benchmark; the last row is the same app with the default splash. It is a
note, not an eighth tool.
"Page drawn": the screenshot taken after the memory reading is not a flat
colour (file size over 60 KB). One screenshot of every app on each system
(run 3 of the first full run) was looked at: all fourteen show the page.
In this run the check by file size passed 70 of 70 times.
werb's .apk now carries its runtime for two processors (arm64 and x86_64), the
icons in every density and the launch picture, which is why it grew from
0.42 MB in the first run. The others' .apk files are arm64 only.

### Every measured run

Times in ms; `–` where there was no line to time (see caveats 4 and 5).

| App | iOS Simulator | Android emulator |
| --- | --- | --- |
| werb | 2098, 2233, 2252, 2253, 2149 | 2025, 1940, 2321, 2167, 1985 |
| Swift | 2105, 2218, 2212, 2230, 2230 | |
| Kotlin | | 1890, 2031, 2423, 1736, 1675 |
| Flutter | 2956, 2914, 2621, 2885, 3019 | 3171, 2890, 3261, 2554, 3247 |
| React Native | 2456, 2624, 2235, 2191, 2362 | 3413, 2354, 2130, 2377, 2523 |
| Tauri | –, –, –, –, – | 2028, 2506, 2370, 1868, 3134 |
| Ruflet | 3340, 3269, 3334, 3232, 3281 | –, –, –, –, – |
| werb (default splash) | 2259, 2186, 2310, 2255, 2209 | 2329, 2313, 2525, 2883, 2699 |

Exact sizes in bytes (Simulator .app, its zip; iPhone .app, its zip; .apk):
werb 450461, 198644; 461081, 195472; 968432 ·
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
3. **Earlier runs, and what they found.** The first full run (01:34 to
   01:59, werb at 9c2c2fb) found a leak: with the default splash, werb on
   iOS kept the splash's web view alive, and with it a fourth WebKit process
   (740 MB of helpers against 516 MB). Fixed in 42d7bcd; in this run every
   app has three helpers in every run. The second full run (03:53 to 04:17)
   measured werb's development .apk by mistake: it is debuggable, which made
   Android give its process about 20 MB more (113 MB PSS). Its numbers were
   discarded and the run repeated with the release .apk. The page answered
   `curl` in 0.2 to 0.9 s before each run.
4. **Tauri on iOS has no time** (still: nothing was found to fill this cell). The line its `on_page_load` hook writes
   arrived in neither the app's console nor the system log, although the same
   code's line arrives on Android and the page is drawn. Its memory was read
   18 s after launch instead. Also, `tauri ios build --target aarch64-sim`
   stopped with "Xcode Simulator SDK 27.2 is not installed" (the newest
   simulator runtime here is 27.0), so the Rust library was built with cargo
   and the generated Xcode project with xcodebuild, by hand; and with a Swift
   toolchain from swiftly first on the PATH that build did not finish until
   `/usr/bin` was put first.
5. **Ruflet on Android has no time** (still). Its page-finished handler runs in the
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
   werb on Android: `onPageFinished` too, which arrives in Ruby. Flutter: the plugin's `onPageFinished` in Dart. React Native: the
   JavaScript `onLoadEnd`, which on iOS reaches the harness through the
   system log (`log stream`), whose delay is unknown. Differences of a few
   tens of milliseconds between tools are inside this.
8. **The network is most of the time.** About 2 s of every run is fetching
   and drawing the page. The spread within one app (for example werb on
   Android: 1940–2321 ms, Kotlin: 1675–2423 ms) is larger than most
   differences between apps. Read the medians as: werb, Swift and Kotlin are
   level; React Native and Tauri a little slower; Flutter and Ruflet slower
   by 0.7 to 1.1 s. With the default splash werb on Android took about
   0.5 s longer in this run (2525 ms against 2025 ms); on iOS no difference.
9. **The smallest apps are not typical ones.** The Kotlin app is a bare
   `Activity` without AndroidX, shrunk by R8: 12.7 KB; a project from Android
   Studio's template, with AndroidX, is larger (not built here). The Swift app has no icon; the
   werb apps carry theirs (about 40 KB on iOS). React Native's .apk is the
   template's release build, which does not minify.
10. **werb's Android runtime** is the one described in `docs/mobile.md`,
    including the machine instructions through which Ruby calls JNI and the
    `classes.dex` that Ruby writes.
11. **Layout.** Tauri and Ruflet draw the page under the status bar on
    Android; the others keep it below.

## Re-running

```bash
# the apps: see apps.json in the folder (format at the top of the harness)
ruby benchmarks/mobile_harness.rb path/to/bench_mobile --ios <simulator udid> --android <emulator serial>
ruby benchmarks/mobile_harness.rb path/to/bench_mobile --report
```
