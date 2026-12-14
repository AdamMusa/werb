# Second run: every window in front (2026-12-13)

The first run (below) started each program directly, and macOS left some
windows behind others; a hidden web view is not drawn, which made Tauri and
Flutter look lighter than they are. This run starts each app through `open`,
as a person would, so its window comes to the front. All 30 measured runs
(6 tools × 5) drew the page. The harness is `harness.rb`; the first run's
numbers are kept below for the record, but these supersede them.

| Tool | Launch to page loaded: median (min–max) | phys_footprint: app / web engine / total | RSS total | Page drawn |
| --- | ---: | ---: | ---: | ---: |
| werb | 1046 ms (1011–1153) | 26.2 / 118.6 / 144.8 MB | 247 MB | 5/5 |
| Rust (wry + tao) | 1360 ms (992–1807) | 25.4 / 125.5 / 150.8 MB | 190 MB | 5/5 |
| Tauri | 1170 ms (1061–1467) | 26.7 / 122.6 / 149.3 MB | 202 MB | 5/5 |
| Electron | 1598 ms (1312–2031) | 41.4 / 173.4 / 214.5 MB | 407 MB | 5/5 |
| Flutter | 1489 ms (1142–2908) | 33.0 / 126.9 / 160.4 MB | 211 MB | 5/5 |
| Ruflet | 1525 ms (1347–1591) | 78.2 / 126.8 / 204.6 MB | 241 MB | 5/5 |

Notes: times include `open`'s own start-up cost (the same for every tool) and
the network. In one werb run six WebKit helper processes appeared after launch
instead of three (another app on the machine started a web view); medians are
used throughout. Electron's "web engine" figure is its own helper processes.
RSS counts memory shared with other processes and swings with what else is
running, which is why the README quotes phys_footprint.

Afterwards werb gained `MallocSpaceEfficient=1` in its macOS `Info.plist`
(`LSEnvironment`). Measured alone with the same harness, five runs, all drawn:
app process 24.4 MB median (24.1–25.2), against 26.2 MB before. Run directly
with the variable set, three runs each: 26.9 MB without, 24.7 MB with.

## Build time (2026-12-13)

From scratch to a runnable app, dependencies already downloaded, same Mac.

| Tool | Command | Seconds |
| --- | --- | ---: |
| werb | `werb build` | 0.15, 0.13, 0.13 |
| werb, with installer | `werb dist` (.dmg) | 5.16, 4.14, 5.15 |
| Electron | `electron-packager` after removing `dist/` | 1.8 |
| Rust (wry + tao) | `cargo clean`, then `cargo build --release` and bundling | 17.18 |
| Flutter | `build/` removed, then `flutter build macos --release` | 34.4 |
| Ruflet | `build/client/build` removed, then the Flutter step only | 58.51 |
| Tauri | `cargo clean`, then `tauri build --bundles app` | 72.27 |
| Tauri, with installer | `tauri build --bundles dmg` | failed after 162 s: "Finder got an error: AppleEvent timed out" |

One run each except werb. Ruflet's figure leaves out everything `ruflet build`
does before Flutter, which could not be re-run cleanly here.

---

# Desktop shell benchmark: one window showing https://alkimist.dev/

Date: 2026-12-13 (run started 00:14 local time).
Machine: MacBook (Mac14,7), Apple M2, 24 GB RAM, macOS 27.0.1 (26A434), arm64. Xcode 27.2.

Each tool builds the smallest app that opens one 1200x800 window showing the
public page https://alkimist.dev/. 5 measured runs per app after 1 discarded
warm-up run. Every raw number is in `results.json`.

## Results

| Tool | Version | App size | Download size (zip) | Time to page loaded: median (min–max) | Memory (RSS) app / helpers / total | Page drawn |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| werb | werb 0.1.0 | 0.5 MB | 0.2 MB | 905 ms (880–948) | 102 MB / 148 MB / 249 MB | 5/5 |
| Rust (wry + tao) | wry 0.58.2, tao 0.38.0 | 0.7 MB | 0.3 MB | 927 ms (888–956) | 100 MB / 150 MB / 251 MB | 5/5 |
| Tauri | Tauri 2.13.0 (wry 0.58.2) | 3.2 MB | 1.3 MB | 950 ms (947–1004) | 98 MB / 144 MB / 241 MB | 1/5 |
| Electron | Electron 45.7.0 | 263.6 MB | 119.2 MB | 1056 ms (896–1168) | 159 MB / 312 MB / 471 MB | 5/5 |
| Flutter | Flutter 3.44.8, webview_flutter 4.14.1 | 38.8 MB | 15.5 MB | 1019 ms (1001–1390) | 109 MB / 143 MB / 253 MB | 1/5 |
| Ruflet | ruflet 0.0.23 (Flutter 3.44.8) | 82.5 MB | 32.3 MB | 1222 ms (1200–1928) | 168 MB / 148 MB / 316 MB | 5/5 |
| werb (default splash) | werb 0.1.0 | 0.5 MB | 0.2 MB | 926 ms (913–1164) | 102 MB / 149 MB / 251 MB | 5/5 |

MB for sizes = 1,000,000 bytes; MB for memory = MiB (1,048,576 bytes).
"Page drawn" = runs in which a capture of the app's own window, taken after the
memory reading, showed the page rather than a blank window (see caveat 1).
The last row is the same werb app built without `app.splash false`; it is a
note, not a seventh tool.

### Exact sizes, phys_footprint, helper count

| Tool | App bytes (sum of files) | `du -sk` (KB) | Zip bytes | phys_footprint app / helpers / total | Helper processes |
| --- | ---: | ---: | ---: | ---: | ---: |
| werb | 467606 | 468 | 236241 | 28 MB / 118 MB / 145 MB | 3 |
| Rust (wry + tao) | 724863 | 716 | 346844 | 28 MB / 118 MB / 145 MB | 3 |
| Tauri | 3205828 | 3140 | 1332157 | 27 MB / 77 MB / 104 MB | 3 |
| Electron | 263557557 | 258252 | 119205408 | 43 MB / 174 MB / 216 MB | 3 |
| Flutter | 38847670 | 38004 | 15496753 | 32 MB / 77 MB / 109 MB | 3 |
| Ruflet | 82538217 | 80784 | 32325060 | 91 MB / 118 MB / 210 MB | 3 |
| werb (default splash) | 467644 | 468 | 236520 | 28 MB / 90 MB / 118 MB | 3 |

Helper processes: for werb, wry, Tauri, Flutter and Ruflet these are one each of
`com.apple.WebKit.WebContent`, `.Networking` and `.GPU`; for Electron, its own
child processes (2 x "Helper", 1 x "Helper (Renderer)").

## How it was measured

`harness.rb` (Ruby) does everything; `report.rb` prints the tables above from
`results.json`.

- **App size**: sum of the sizes of every file in the `.app` bundle (`lstat`,
  symlinks not followed) and `du -sk`. **Download size**: size of
  `ditto -c -k --keepParent App.app app.zip`.
- **Time to page loaded**: monotonic clock read just before spawning the
  executable inside `Contents/MacOS` directly (not through `open`), and again
  when the line that tool prints on "page finished loading" arrives on the
  app's stdout/stderr pipe. So it includes process start, window creation, the
  network fetch and the pipe delivery. The page comes from the internet; the
  apps were run round-robin (werb, wry, Tauri, Electron, Flutter, Ruflet,
  werb-with-splash, then again) to spread network variance. 2 s pause between
  runs. The warm-up round means every app had already loaded the page once
  (HTTP caches warm).
- **Memory**: 10 s after the page-loaded line, `ps -axo pid,ppid,rss,comm`.
  "app" is the RSS of the process that was spawned; "helpers" is the RSS of
  all its descendants plus every `com.apple.WebKit.WebContent/Networking/GPU`
  process whose pid did not exist in a snapshot taken just before launch.
  Median of the 5 runs. `phys_footprint` comes from `footprint --json` on the
  same pids at the same moment.
- **Page drawn**: after the memory reading the harness captures only the app's
  own window (`screencapture -l <window id>`, id from `winid.js`) and calls it
  drawn when the PNG is over 300 KB (a window showing the page is ~800 KB, a
  blank one ~80 KB). The last capture per app is in `screenshots/`.
- Apps were stopped with TERM (then KILL) sent only to the pid the harness
  started and its descendants. No WebKit helper was left running after any run.

## What a developer must install to build

| Tool | Needed to build the app |
| --- | --- |
| werb | Ruby and the werb gem (`werb build` took under a second here and compiled nothing; not verified on a machine without Xcode tools) |
| Rust (wry + tao) | Rust toolchain (cargo/rustc 1.99.1 here) and Xcode Command Line Tools; the `.app` bundle is made by `wry/bundle.sh` |
| Tauri | Rust toolchain, Xcode Command Line Tools, and the Tauri CLI (`@tauri-apps/cli` 2.13.1 via npm here, which needs Node) |
| Electron | Node.js and npm (v26.4.0 / 11.17.0 here); `electron` 45.7.0 and `@electron/packager` 20.3.1 as project dependencies |
| Flutter | Flutter SDK (3.44.8) and full Xcode (27.2); plugin `webview_flutter` 4.14.1 (`webview_flutter_wkwebview` 3.26.2) |
| Ruflet | Ruby and the ruflet gems (0.0.23), Flutter SDK, full Xcode, CocoaPods (1.16.2), plus the workarounds in caveat 2 |

## Caveats

1. **Tauri and Flutter windows were blank in 4 of their 5 measured runs.** The
   benchmark windows open behind whatever window is in front on the desktop
   (the harness cannot bring them forward; macOS refused the activation). In
   those runs the page-loaded event still arrived with the final URL
   `https://alkimist.dev/`, but the window capture 10 s later showed an empty
   window. Launched by hand, both apps do draw the page (verified by window
   captures at 3, 6, 9 and 12 s for Tauri and at 6-8 s for Flutter). werb,
   wry, Electron and Ruflet were drawn in 5/5 runs. Why Tauri and Flutter
   behave differently when covered was not established. Effect on the numbers:
   Tauri's one drawn run used 251 MB total RSS against 240-241 MB in three
   undrawn runs, so its memory row is probably ~10 MB lower than a visible
   window would give; Flutter's drawn run was the anomalous last round (see 7)
   so nothing can be concluded for it. Their time-to-loaded figures are for the
   load event, not for pixels on screen. Re-run with the benchmark windows
   unobstructed before quoting the Tauri/Flutter memory figures.
2. **Ruflet did not build as installed.** `ruflet build macos --self` (ruflet
   0.0.23) failed three ways on this machine and the app measured here needed
   all three worked around (scripted in `ruflet/build.sh`):
   (a) the client template calls `RufletRuntime.sendToRuby/receiveFromRuby/
   closeBridge`, which the newest published `ruby_runtime` (0.0.14 on pub.dev)
   does not have - built instead against the unpublished local checkout
   a local, unpublished `ruby_runtime` checkout (pubspec says 0.0.12,
   40 uncommitted files) through `RUFLET_RUBY_RUNTIME_PATH`;
   (b) the template's Dart code does not compile on Flutter 3.44.8
   (`CupertinoPageTransitionsBuilder` moved out of `material.dart`), and
   Flutter 3.41.2, where it would compile, cannot build for macOS with Xcode
   27.2 - one import line was added and, because `ruflet build` restores the
   file, the final `flutter build macos` step was run by hand;
   (c) CocoaPods targets were set to macOS 10.15, which Xcode 27.2 rejects -
   forced to 12.0 in the generated Podfile.
   Also, in the embedded mruby runtime the page-finished event raised
   `uninitialized constant Ruflet::Event::JSON` before reaching the app's
   handler; `ruflet/main.rb` installs a pass-through stand-in so the line can be
   printed. Nobody without that local checkout can reproduce the Ruflet row.
   A first attempt showed a grey window (the page never loaded); that was my
   first `main.rb` (it set `page.spacing = 0` and omitted `method: "get"`;
   which of the two mattered was not isolated), fixed before measuring. The Ruflet row is from the fixed app, drawn in 5/5 runs.
3. **Electron bundles its own browser engine** (Chromium) and Node; the other
   five use the WKWebView that ships with macOS, whose code is not counted in
   their app size and whose helper processes are shared system binaries.
4. **Flutter and Ruflet bundles are universal** (x86_64 + arm64), which is what
   `flutter build macos --release` produces by default; the others are
   arm64-only. In the Flutter app about 18 MB of the 38.8 MB is x86_64 code
   (FlutterMacOS 15.3 MB, App 2.0 MB, Runner 1.0 MB). No arm64-only Flutter
   build was made or measured.
5. **Flutter and Ruflet apps are sandboxed** (App Sandbox entitlement, the
   Flutter template default) with `com.apple.security.network.client`; the
   other four are not sandboxed. All six are ad-hoc signed, none notarized.
6. **Icons**: the Tauri bundle contains a 17 KB `.icns` and Ruflet/Flutter/
   Electron their default icons; the werb and wry bundles have no icon.
7. **Network and machine noise**: the page is fetched from the internet on
   every run and other apps (browser, editor, this agent) were running. The
   last round was visibly disturbed (Ruflet 1928 ms; Tauri, Flutter and Ruflet
   50-65 MB lower total RSS than in their other runs). Medians are reported;
   the raw runs are in `results.json`.
8. **werb with `app.splash false` still loads an empty page first** and then
   navigates to the URL (its trace prints "splash shown" then "app requested"
   at ~340 ms), so it is not strictly "requesting the page directly" as the
   other tools do. With the default splash the median was 926 ms against 905 ms.
9. **Debug hooks**: each app prints one line when the page finishes loading
   (werb via its existing `WERB_DEBUG=1` trace, which prints a few more lines;
   the others via a handler added for this benchmark). The time is taken by
   the harness when it reads that line, not from the number the app prints.
10. **Tauri profile** is `opt-level = "s"` (as in the existing baseline
    project); the plain wry build uses `opt-level = "z"`. Both use LTO, strip,
    `panic = "abort"`, one codegen unit.
11. **Flutter needed one fix to build**: `MACOSX_DEPLOYMENT_TARGET` raised from
    10.15 to 12.0 in the generated Xcode project (Xcode 27.2 requirement).
12. **Window size**: all windows were reported by the window server as
    1200x781 (1200x784 once for wry); the screen is not tall enough for an
    800-point content area plus title bar. Same for every tool.
13. **WebKit helper attribution** is by "appeared after launch". Another app
    creating a web view in the same seconds would be miscounted; every run
    showed exactly three new helpers, so this probably did not happen.
14. Sample size is 5 runs per app on one machine on one night.

## Re-running

```sh
(cd werb && ruby ../../werb/exe/werb build)
(cd werb_splash && ruby ../../werb/exe/werb build)
wry/bundle.sh
(cd tauri && npm install && npx tauri build --bundles app)
(cd electron && npm install && npm run package)
(cd flutter && flutter build macos --release)
RUFLET_RUBY_RUNTIME_PATH=/path/to/ruby_runtime ruflet/build.sh
ruby harness.rb            # writes results.json, screenshots/
ruby report.rb             # prints the tables
```

## Size measured again, 14 December 2026

werb's runtime is now compiled as one whole, with unused code removed
(`rake shell`). The same app (`app.splash false`, <https://alkimist.dev/>),
built with `werb build macos` from the `small-desktop` branch, measured the
same way:

| Tool | App bytes (sum of files) | `du -sk` (KB) | Zip bytes |
| --- | ---: | ---: | ---: |
| werb | 258011 | 264 | 137894 |

That is 0.26 MB for the app and 0.14 MB to download (0.47 MB and 0.24 MB
above). Start-up time and memory were not measured again; the numbers above
were taken with the larger runtime.
