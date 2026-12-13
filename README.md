<div align="center">

# werb

**Ship your Ruby web app as a native app.**

A cross-platform webview runtime in pure Ruby — half a megabyte, no Electron, no Rust.

Werb takes a Ruby web app — Rails, Sinatra, anything on Rack — and makes it a
native app for macOS, Windows and Linux. Its runtime is Ruby source compiled
ahead of time by [Spinel](https://github.com/matz/spinel), and it renders with
the web view each operating system already has.

[Quick start](#quick-start) · [Benchmarks](#benchmarks) · [Configuration](#configuration) · [Packaging](#packaging) · [How it works](#how-it-works)

</div>

---

## Highlights

- **Pure Ruby, top to bottom.** The command-line tool, the packagers and the
  native runtime are all Ruby. There is no C, Rust, Go or JavaScript layer to
  install, read or maintain, and a test in this repository keeps it that way.
- **Half a megabyte.** The runtime is a single native program of about 0.5 MB.
  No browser engine is bundled.
- **No toolchain.** The compiled runtimes ship inside the gem. Building an app
  is packaging, so it needs nothing but Ruby.
- **Every system from one machine.** A Mac can produce the Windows installer
  and the Linux packages, and the other way round.
- **Ready to hand out.** `.dmg` for macOS, a Setup program for Windows,
  `.deb` / `.rpm` / `.tar.gz` for Linux.
- **Your app stays as it is.** Same views, CSS, JavaScript and Turbo.

## Quick start

**A new app**

```bash
gem install werb
werb new my_app
cd my_app
bundle install
werb dev
```

**An app you already have** — Rails, Sinatra, Hanami, Roda, any Rack app

```bash
bundle add werb
werb init --url https://app.example.com
werb dev        # try it in a desktop window
werb dist all   # package it for every system
```

```text
Packaged My App 1.0.0 for macos-arm64, showing https://app.example.com
  build/macos-arm64/My App.app                    (0.5 MB)
  dist/My App-1.0.0-macos-arm64.dmg               (0.3 MB)
Packaged My App 1.0.0 for windows-x86_64, showing https://app.example.com
  build/windows-x86_64/My App                     (0.6 MB)
  dist/My App-1.0.0-windows-x86_64-setup.exe      (0.6 MB)
Packaged My App 1.0.0 for linux-x86_64, showing https://app.example.com
  build/linux-x86_64/my-app                       (0.5 MB)
  dist/my-app_1.0.0_amd64.deb                     (0.3 MB)
```

## Benchmarks

Six ways to put the same web app in a desktop window, measured the same way.
Each app opens one 1200 × 800 window on <https://alkimist.dev/>, a production
Rails app. Apple M2, macOS 27, five runs each after a warm-up, taken in
rotation so that network swings fall on every tool alike.

### Footprint

| | App size | Download | Engines shipped inside | To build it you install |
|---|---:|---:|---|---|
| **werb** | **0.47 MB** | **0.24 MB** | none | Ruby |
| Rust (wry + tao) | 0.72 MB | 0.35 MB | none | Rust, Xcode tools |
| Tauri 2 | 3.2 MB | 1.3 MB | none | Rust, Node, Xcode tools |
| Flutter | 38.8 MB | 15.5 MB | Flutter's own rendering engine | Flutter SDK, Xcode |
| Ruflet | 82.5 MB | 32.3 MB | Flutter's engine and a Ruby runtime | Ruby, Flutter SDK, Xcode, CocoaPods |
| Electron | 263.6 MB | 119.2 MB | a whole browser (Chromium) and Node | Node |

All six draw the page with a web view; five of them use the one built into
macOS (Flutter and Ruflet through a plugin, on top of the engine they ship for
their own interface), and Electron brings its own. Werb is the smallest by a
wide margin: about a third smaller than hand-written
Rust, 7 times smaller than Tauri, 80 times smaller than Flutter and 560 times
smaller than Electron.

### Start-up and memory

| | Launch to page loaded | Memory, the app itself | Memory, with the web engine |
|---|---:|---:|---:|
| **werb** | **905 ms** (880–948) | 28 MB | 145 MB |
| Rust (wry + tao) | 927 ms (888–956) | 28 MB | 145 MB |
| Tauri 2 | 950 ms (947–1004) | 27 MB | 104 MB ¹ |
| Flutter | 1019 ms (1001–1390) | 32 MB | 109 MB ¹ |
| Electron | 1056 ms (896–1168) | 43 MB | 216 MB |
| Ruflet | 1222 ms (1200–1928) | 91 MB | 210 MB ² |

*Launch to page loaded*: median (range), from starting the program to its
"page finished loading" event; the page comes over the internet.
*Memory*: what macOS charges each process (`phys_footprint`, the figure
Activity Monitor shows), ten seconds after the page has loaded. *The app
itself* is the tool's own process; *with the web engine* adds the processes
that draw the page.

**Where the memory goes.** For werb on this page:

| Process | Memory | What it is |
|---|---:|---|
| werb | 26–28 MB | The window and macOS's own window and web view libraries. |
| Web content | 66–95 MB | alkimist.dev itself: its JavaScript, styles and images. It varies from run to run. |
| Graphics | 15 MB | WebKit's drawing process |
| Networking | 8 MB | WebKit's network process |

Werb's share is at the floor for a macOS window that holds a web view: a
hand-written Rust program measures the same 28 MB. The rest belongs to the
page and to WebKit, and is the same for every tool that uses the system web
view. We tried the switches that could lower it (returning freed memory after
load, software drawing, no page cache): none gave a gain that held up, and
software drawing moved memory from the graphics process into the page's. So
werb leaves WebKit's defaults alone. A lighter page is what lowers this number:
on a simple page the whole app is about 70 MB.

**How to read this.** Werb, Rust and Tauri all draw with the same system web
view, and once a page is on screen that web view is nearly all of the cost:
the three are level on start-up and memory, within the run-to-run spread. What
werb changes is everything around the web view — the size of what you ship,
the toolchain you need, and the language you work in. Electron pays for
carrying its own browser in both size and memory.

¹ In four of the five runs the Tauri and Flutter windows stayed blank behind
other windows, so their web-engine memory is understated; with the page
drawn they would sit near werb and Rust.<br>
² Ruflet 0.0.23 did not build as published on this toolchain and needed local
patches; its row is not reproducible from the released gems alone.

Full method, raw numbers and every caveat: [benchmarks/RESULTS.md](benchmarks/RESULTS.md).
The harness is [benchmarks/harness.rb](benchmarks/harness.rb).

## Commands

| Command | What it does |
|---|---|
| `werb new NAME` | Create a new app, ready to run: a small Sinatra app with its `werb.rb`. |
| `werb init` | Add werb to the app in this folder. Detects Rails, Sinatra and Rack. Options: `--url`, `--name`, `--force`. |
| `werb dev` | Start the app on this computer and open it in a desktop window. |
| `werb preview` | Open the deployed address (`app.url`) in a desktop window, without building. |
| `werb configure` | Check that this computer is ready: runtimes, packaging tools, your settings. |
| `werb build [SYSTEMS]` | Assemble the app into `build/`. |
| `werb dist [SYSTEMS] [PACKAGES]` | Build, then package for distribution into `dist/`. |

`SYSTEMS` is any of `macos`, `windows`, `linux`, or `all`; none means the system
you are on. A processor can be named too: `linux-arm64`, `macos-x86_64`.

### `werb configure`

You never install Spinel or a compiler to use werb: the runtimes are compiled
ahead of time and ship inside the gem. `werb configure` shows what this
computer can do, and changes nothing:

```text
Runtimes (the compiled program inside every app):
  macos-arm64      ready — shipped with the gem, 456 KB
  windows-x86_64   ready — shipped with the gem, 457 KB
  linux-x86_64     ready — shipped with the gem, 522 KB
  …
Packages `werb dist` can make here:
  macOS   .dmg           ready — uses hdiutil
  Windows setup          ready — made by werb itself
  Linux   .deb           ready — made by werb itself
  Linux   .rpm           not available — install rpm
Settings:
  config/werb.rb  ready — My App 1.0.0
```

For a system the gem has no runtime for, or to work on the runtime itself,
`werb configure --spinel` does the whole job: it downloads Spinel at the
revision werb is written against, builds it, and compiles the runtime for this
computer, all under `~/.werb`. It needs `git`, `make` and a C compiler.

## Configuration

Everything about the desktop app lives in one Ruby file: `config/werb.rb` in a
Rails app, `werb.rb` at the top of any other. It is loaded on its own, without
booting your app, so it can read `ENV` or branch however you like.

```ruby
Werb.configure do |app|
  app.name       = "Alkimist"
  app.url        = "https://app.example.com"
  app.identifier = "com.example.alkimist"
  app.version    = "1.0.0"

  app.window width: 1200, height: 800
  app.icon   = "public/icon.png"
  app.splash background: "#0b1020", color: "#ffffff", text: "Starting…"

  app.description = "Alkimist for your desktop"
  app.publisher   = "Example Ltd"
  app.email       = "hello@example.com"
  app.homepage    = "https://example.com"
  app.license     = "MIT"
  app.copyright   = "© 2026 Example Ltd"
  app.categories "Office", "Network"
end
```

| Setting | Purpose | Default |
|---|---|---|
| `app.name` | Name of the app and its window | The app's module or folder name |
| `app.url` | Address the packaged app shows | — (required to build) |
| `app.server` | Command `werb dev` runs to start the app; `%{port}` is filled in | Detected by `werb init` |
| `app.identifier` | Unique id, reverse-domain style | `com.example.<name>` |
| `app.version` | Three numbers, shown by the system and in file names | `1.0.0` |
| `app.window` | `width:` and `height:` | — |
| `app.icon` | One PNG, converted to `.icns`, `.ico` and the Linux menu icon | `public/icon.png` |
| `app.icon macos:, windows:, linux:` | Your own `.icns`, `.ico` or `.png` for one system, used as it is | Made from `app.icon` |
| `app.splash` | Shown while the app loads | Icon and name |
| `app.description` | One line for installers and package managers | `<name> desktop app` |
| `app.publisher`, `app.email` | Publisher in the Windows installer; maintainer of Linux packages | The app's name |
| `app.homepage` | Listed in Linux packages | — |
| `app.license` | Licence named in the `.rpm` | `Proprietary` |
| `app.copyright` | Shown by macOS in *Get Info* | — |
| `app.categories` | Sections of the Linux applications menu | `"Utility"` |

Mistakes are reported before anything is built, in the file's own terms:

```text
werb: werb.rb: app.version must be three numbers, such as 1.2.0.
```

### Splash screen

```ruby
app.splash background: "#0b1020", color: "#ffffff", text: "Starting…"  # colours and text
app.splash html: "app/views/desktop/splash.html"                       # your own page
app.splash false                                                       # none
```

Without a splash the app is requested straight away: its first page appears a
little sooner, but the window is empty until then.

## Packaging

`werb build` assembles the runnable app; `werb dist` wraps it in the form each
system's users expect. Name other forms with flags — several at once is fine.

| System | Default | Also |
|---|---|---|
| macOS | `--dmg` — disk image with the app and an Applications shortcut | `--zip` |
| Windows | `--setup` — installer | `--zip` |
| Linux | `--deb` — Debian, Ubuntu | `--rpm`, `--tar`, `--zip` |

```bash
werb dist                        # this system, default package
werb dist linux --deb --tar      # two packages for Linux
werb dist windows --zip          # a folder to unzip instead of an installer
werb dist all                    # every system, each in its default form
```

**Windows installer.** Needs no administrator rights. Installs for the current
user, adds Start Menu and Desktop shortcuts, and registers the app under
*Installed apps* with a working Uninstall. The installer is the app's own
program carrying its files — Ruby like the rest, so there is no NSIS, WiX or
Inno Setup to install.

**Debian package.** Installs to `/opt/<app>`, adds a menu entry and icon, and
declares the libraries it needs so that `apt` fetches them. Written directly
from Ruby; `dpkg` is not required to build it.

**Disk image.** Uses macOS's own `hdiutil`, so it is made on a Mac. On other
systems a macOS app is zipped instead.

**RPM.** The one package that needs a tool: `rpmbuild`.

**Reproducible.** The same input gives byte-identical `.deb`, `.tar.gz` and
`.zip` files; timestamps come from `SOURCE_DATE_EPOCH`.

## How it works

```text
   werb.rb ──▶ werb dist ──▶  .dmg  ·  Setup.exe  ·  .deb
                                  │
                         ┌────────┴─────────┐
                         │   werb runtime   │   ~0.5 MB · Ruby compiled by Spinel
                         └────────┬─────────┘
                                  │  calls the operating system directly
                         ┌────────┴─────────┐
                         │   system webview │   WebKit · WebView2 · WebKitGTK
                         └────────┬─────────┘
                                  ▼
                            your web app
```

The runtime in `shell/` is ordinary Ruby that Spinel compiles to a native
program. It reaches each operating system through Spinel's foreign-function
interface, with no binding layer in another language:

| System | What the Ruby code talks to |
|---|---|
| macOS | The Objective-C runtime: Cocoa and WebKit |
| Windows | Win32 and COM: WebView2, the shortcut and registry services used by the installer |
| Linux | GTK 3 and WebKitGTK |

A packaged app can run in two ways:

- **Hosted** — the window shows your deployed app. None of your code, data or
  secrets ship inside it, and every deploy reaches every user at once. This is
  what `werb build` and `werb dist` produce.
- **Local** — the runtime starts your app's own server on a free port and shows
  that. This is what `werb dev` does while you work.

## Platforms

| System | Runtime | Webview | Verified in CI on |
|---|---|---|---|
| macOS, Apple Silicon | 0.47 MB | WebKit (built in) | macOS, Apple Silicon |
| macOS, Intel | 0.48 MB | WebKit (built in) | macOS, Intel |
| Windows 10 / 11, x64 | 0.47 MB + 0.2 MB loader | WebView2 | Windows Server |
| Linux, x86_64 | 0.53 MB | WebKitGTK 4.1 | Ubuntu 22.04 |
| Linux, arm64 | 0.60 MB | WebKitGTK 4.1 | Ubuntu 22.04 |

Every push runs each runtime on its own system and checks that a page appears,
then installs each package the way a user would — opens the disk image,
installs the `.deb`, runs Setup and Uninstall — and starts the installed app.

**What your users need**

- **macOS** 11 or later. Nothing to install.
- **Windows** 10 or 11 with WebView2 — part of Windows 11, and present on most
  Windows 10 machines through Edge.
- **Linux** with GTK 3 and WebKitGTK 4.1, glibc 2.35 or later (Ubuntu 22.04,
  Debian 12 and newer). The packages pull the libraries in by themselves.

## Status

Werb is young. What is not done yet:

- **Signing.** macOS builds get a local ad-hoc signature only; distributing
  them needs your own Developer ID and notarization. Windows shows a
  SmartScreen warning for the unsigned installer.
- The Windows `.exe` file has no icon of its own yet (its window, shortcuts
  and *Installed apps* entry do).
- No Windows ARM runtime, AppImage or Flatpak.
- Linux is verified under a virtual display rather than on a physical desktop.
- Passkeys and other native integrations are not exposed to the page yet.

## Development

```bash
bundle install
bundle exec rake test                              # the gem: settings, commands, packaging
bundle exec rake "smoke[shells/macos-arm64/werb]"  # a runtime: opens a page, checks it appeared
bundle exec rake packages                          # packages, installs and runs a sample app
```

The runtime's source is in `shell/`, about 1,400 lines of Ruby:

| File | Covers |
|---|---|
| `shell.rb` | Start-up, settings, the local server |
| `desktop_core.rb` | What every system shares |
| `desktop_macos.rb` | Cocoa and WebKit |
| `desktop_linux.rb` | GTK and WebKitGTK |
| `desktop_windows.rb` | Win32, COM and WebView2 |
| `setup_windows.rb` | The Windows installer and uninstaller |

Compiling it needs [Spinel](https://github.com/matz/spinel):

```bash
SPINEL=/path/to/spinel bundle exec rake shell
```

The program lands in `build/`. Point the gem at freshly built runtimes with
`WERB_SHELLS=/path/to/shells`.

On Windows the runtime loads Microsoft's `WebView2Loader.dll`, which ships
beside it under Microsoft's licence. It is the one file here that is not ours.

## License

MIT
