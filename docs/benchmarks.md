[werb](../README.md) · [Getting started](getting-started.md) · [Configuration](configuration.md) · [Commands](commands.md) · [Packaging](packaging.md) · [Bundled apps](bundled.md) · [Signing](signing.md) · [Mobile](mobile.md) · **Benchmarks** · [How it works](how-it-works.md) · [Contributing](contributing.md)

# Benchmarks

## Desktop

Six ways to put the same web app in a desktop window, measured the same way.
Each app opens one 1200 × 800 window on <https://alkimist.dev/>, a production
Rails app. Apple M2, macOS 27, five runs each after a warm-up, taken in
rotation so that network swings fall on every tool alike.

### werb against the rest, at a glance

| Compared with | werb is smaller | werb builds faster | werb starts faster | werb uses less memory |
|---|---:|---:|---:|---:|
| Electron | **1021×** | **14×** | **1.53×** | **1.48×** |
| Ruflet | **320×** | **450×** ¹ | **1.46×** | **1.41×** |
| Flutter | **151×** | **265×** | **1.42×** | **1.11×** |
| Tauri 2 | **12×** | **556×** | **1.12×** | **1.03×** |
| Rust (wry + tao) | **2.8×** | **132×** | **1.30×** | **1.04×** |

*Smaller*: size of the app. *Builds faster*: from source to a runnable app.
*Starts faster*: launch to page loaded. *Less memory*: the app with its web
engine. The full numbers follow.

### Build time

| | Build the app | Compared with werb | Make the installer (.dmg) |
|---|---:|---:|---:|
| **werb** | **0.13 s** | baseline | **5.2 s** |
| Electron | 1.8 s | 14× slower | no command of its own |
| Rust (wry + tao) | 17.2 s | 132× slower | no command of its own |
| Flutter | 34.4 s | 265× slower | no command of its own |
| Ruflet | 58.5 s ¹ | 450× slower | no command of its own |
| Tauri 2 | 72.3 s | 556× slower | failed here ³ |

*Build the app*: a build from scratch to a runnable app, with every tool's
dependencies already downloaded. Werb's is the median of three; the others
were timed once. *Make the installer*: the tool's own command for a disk image.

Werb is in a different class here because it compiles nothing on your
machine: its runtime was compiled ahead of time and ships in the gem, so a
build is a copy, a settings file and an icon. Rust, Tauri, Flutter and Ruflet
compile your app's shell from source each time. Electron is quick for the same
reason werb is (it copies a prebuilt program), but that program is 264 MB.
Nearly all of werb's 5 seconds for the installer is macOS's own disk image
tool; `werb dist --zip` takes under a second.

³ `tauri build --bundles dmg` ran for 162 s and then stopped: its script
drives Finder to lay out the disk image, and Finder did not answer.

### Footprint

| | App size | Compared with werb | Download | Engines shipped inside | To build it you install |
|---|---:|---:|---:|---|---|
| **werb** | **0.26 MB** | baseline | **0.14 MB** | none | Ruby |
| Rust (wry + tao) | 0.72 MB | 2.8× larger | 0.35 MB | none | Rust, Xcode tools |
| Tauri 2 | 3.2 MB | 12× larger | 1.3 MB | none | Rust, Node, Xcode tools |
| Flutter | 38.8 MB | 151× larger | 15.5 MB | Flutter's own rendering engine | Flutter SDK, Xcode |
| Ruflet | 82.5 MB | 320× larger | 32.3 MB | Flutter's engine and a Ruby runtime | Ruby, Flutter SDK, Xcode, CocoaPods |
| Electron | 263.6 MB | 1021× larger | 119.2 MB | a whole browser (Chromium) and Node | Node |

werb's size was measured again on 14 December 2026, after its runtime was
compiled as one whole with unused code removed (0.47 MB before). The start-up
and memory numbers below were taken with the larger runtime.

All six draw the page with a web view; five of them use the one built into
macOS (Flutter and Ruflet through a plugin, on top of the engine they ship for
their own interface), and Electron brings its own.

### Start-up and memory

| | Launch to page loaded | werb is | Memory, the app itself | Memory, with the web engine | werb uses |
|---|---:|---:|---:|---:|---:|
| **werb** | **1046 ms** (1011–1153) | baseline | **24 MB** ² | **145 MB** | baseline |
| Tauri 2 | 1170 ms (1061–1467) | 1.12× faster | 27 MB | 149 MB | 1.03× less |
| Rust (wry + tao) | 1360 ms (992–1807) | 1.30× faster | 25 MB | 151 MB | 1.04× less |
| Flutter | 1489 ms (1142–2908) | 1.42× faster | 33 MB | 160 MB | 1.11× less |
| Ruflet | 1525 ms (1347–1591) | 1.46× faster | 78 MB | 205 MB ¹ | 1.41× less |
| Electron | 1598 ms (1312–2031) | 1.53× faster | 41 MB | 215 MB | 1.48× less |

*werb is … faster* compares median start-up times; *werb uses … less* compares
memory with the web engine (Electron's 215 MB is 1.48 times werb's 145 MB).
*Launch to page loaded*: median (range) of five runs, from opening the app to
its "page finished loading" event; the page comes over the internet.
*Memory*: what macOS charges each process (`phys_footprint`, the figure
Activity Monitor shows), ten seconds after the page has loaded. *The app
itself* is the tool's own process; *with the web engine* adds the processes
that draw the page. Every app was opened in front and its window captured
afterwards to confirm the page was really drawn, and all 30 runs were.

**How to read this.** Werb, Tauri and Rust all draw with the same system web
view, and once a page is on screen that web view is nearly all of the cost.
The three are within a megabyte or two of each other on memory, and their
start-up ranges overlap, so werb's lead in the median here is not a claim that it is
faster. What werb changes is everything around the web view: the size of what
you ship, the toolchain you need, and the language you work in. Flutter and
Ruflet add their own engine's memory on top, and Electron pays for carrying a
whole browser.

¹ Ruflet 0.0.23 did not build as published on this toolchain and needed local
patches; its row is not reproducible from the released gems alone. Its build
time counts only the Flutter step, so the real figure is higher.<br>
² Werb asks macOS's allocator to favour memory over speed (`MallocSpaceEfficient`),
which takes its own process from 26 MB to 24 MB. This was added after the
six-tool run and measured the same way, five runs; the last column is from the
six-tool run, before the change.

Full method, raw numbers and every caveat: [benchmarks/RESULTS.md](../benchmarks/RESULTS.md).
The harness is [benchmarks/harness.rb](../benchmarks/harness.rb).

## Mobile

Seven ways to put the same web page in a phone app, each the smallest app
that shows <https://alkimist.dev/> in one full-screen web view. Measured on
the iOS Simulator (iPhone 17 Pro, iOS 26.4) and an Android emulator
(Android 16, arm64) on an Apple M2. **No real phone was used**, so read
times and memory as a comparison between tools on this Mac. Sizes are the
real thing.

### Android

| | App size (.apk) | Compared with werb | Launch to page loaded | Memory, the app |
|---|---:|---:|---:|---:|
| Kotlin (native) | 0.01 MB | 25× smaller | 1890 ms | 91 MB |
| **werb** | **0.32 MB** | baseline | **2025 ms** | **94 MB** |
| Rust (Tauri 2) | 5.82 MB | 18× larger | 2370 ms | 106 MB |
| Flutter | 15.18 MB | 48× larger | 3171 ms | 128 MB |
| React Native | 18.86 MB | 59× larger | 2377 ms | 120 MB |
| Ruflet | 46.26 MB | 145× larger | not measured | 161 MB |

### iOS

| | App size | Compared with werb | Launch to page loaded | Memory, the app |
|---|---:|---:|---:|---:|
| Swift (native) | 0.09 MB | 3.3× smaller | 2218 ms | 26 MB |
| **werb** | **0.30 MB** | baseline | **2233 ms** | **22 MB** |
| Rust (Tauri 2) | 7.17 MB | 24× larger | not measured | 26 MB |
| React Native | 18.83 MB | 62× larger | 2362 ms | 25 MB |
| Flutter | 15.05 MB | 50× larger | 2914 ms ⁴ | 111 MB ⁴ |
| Ruflet | 40.82 MB | 135× larger | 3281 ms ⁴ | 174 MB ⁴ |

**How to read this.** werb is level with native Swift and Kotlin on speed
and memory: the differences are smaller than the spread between runs,
because about two seconds of every run is the network fetching the page.
Native apps are smaller, and bare: no icon, no splash. werb's sizes include
every icon size and the launch screen. *Memory, the app* is the app's own
process (`phys_footprint` on iOS, PSS on Android, so do not compare the two
systems); the web view's helper processes add about 76 MB on iOS and 103 MB
on Android for every tool, since all of them use the system web view.

**What is old in these tables.** werb's sizes are today's (release `.apk`
for arm64, and the iPhone `.app`). Times and memory were measured one day
earlier with werb's previous, larger runtimes (0.97 MB and 0.46 MB apps),
before the pull to refresh and loading indicator were added, and have not
been measured again.

⁴ Flutter has no release mode for the iOS Simulator, so Flutter's and
Ruflet's iOS times and memory are of debug builds. Their sizes are release
sizes.

Full method, every run and every caveat: [benchmarks/MOBILE_RESULTS.md](../benchmarks/MOBILE_RESULTS.md).

---

← [Mobile](mobile.md) · [How it works](how-it-works.md) →
