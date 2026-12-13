<div align="center">

# werb

**Your Rails app, as a desktop app. Written in Ruby, all the way down.**

No Electron. No Tauri. No Rust or C to install, read or write.<br>
One gem, three commands, and an app under half a megabyte.

`macOS` · `Windows` · `Linux`

</div>

---

```bash
bundle add werb
werb init --url https://app.example.com
werb dist all
```

```text
Packaged Demo App 1.0.0 for macos-arm64, showing https://app.example.com
  build/macos-arm64/Demo App.app                    (0.5 MB)
  dist/Demo App-1.0.0-macos-arm64.dmg               (0.3 MB)
Packaged Demo App 1.0.0 for windows-x86_64, showing https://app.example.com
  build/windows-x86_64/Demo App                     (0.6 MB)
  dist/Demo App-1.0.0-windows-x86_64-setup.exe      (0.6 MB)
Packaged Demo App 1.0.0 for linux-x86_64, showing https://app.example.com
  build/linux-x86_64/demo-app                       (0.5 MB)
  dist/demo-app_1.0.0_amd64.deb                     (0.3 MB)
```

A disk image for macOS, a Setup program for Windows and a Debian package for
Linux — all three made on one machine, with nothing installed but Ruby.

Your Rails app does not change. Same views, same CSS, same JavaScript, same Turbo.

## Why

|  | werb | Tauri | Electron |
|---|---|---|---|
| Language you work in | **Ruby** | Rust + JavaScript | JavaScript |
| Toolchain to install | **none** — shells ship in the gem | Rust, platform SDKs | Node |
| Config | **`config/werb.rb`** | `tauri.conf.json` | `package.json` + scripts |
| Bundles a browser | no — uses the one in the OS | no — uses the one in the OS | yes — Chromium |
| Build for all three systems from one machine | **yes** | no | partly |

### Measured

Same page, same Mac (Apple Silicon), smallest possible app in each tool.

| Shell | Program size |
|---|---|
| **werb** | **467 KB** |
| Hand-written Rust (wry + tao, no Tauri) | 845 KB |
| Tauri | 3,204 KB |

Time to first page is the same for all three, about 0.45 s: at that point the
operating system's web view is the cost, not the shell. Memory is the same story.

## On phones (experimental)

The same app on iOS and Android, on the `mobile` branch: a Ruby shell
compiled by Spinel, the system's own web view, nothing of your app inside.

```bash
werb dev ios              # in the iOS Simulator, served from this folder
werb build android        # an .apk, made with nothing installed but Ruby
```

Both show a page in the iOS Simulator and in an Android emulator. Signing
for real devices needs your Apple and Android keys, and one decision about
Android is open. [docs/mobile.md](docs/mobile.md) has all of it: how it
works, what was checked, what was not.

## How it works

```text
 config/werb.rb ──▶ werb dist ──▶  .dmg  ·  Setup.exe  ·  .deb
                                                      │
                                              ┌───────┴────────┐
                                              │  native shell  │  ~0.5 MB, compiled Ruby
                                              └───────┬────────┘
                                                      │ opens a window
                                              ┌───────┴────────┐
                                              │  OS web view   │  WebKit · WebView2 · WebKitGTK
                                              └───────┬────────┘
                                                      ▼
                                                your Rails app
```

The shell is Ruby source compiled to a native program by
[Spinel](https://github.com/matz/spinel). It talks to each operating system
directly from Ruby — the Objective-C runtime on macOS, Win32 and COM on Windows,
GTK on Linux. There is no C or Rust layer in between.

The compiled shells travel inside the gem, so building an app is only packaging:
copy the shell, write the settings, make the icon. That is why a Mac can build
the Windows and Linux apps too.

## Getting started

**1. Add the gem**

```bash
bundle add werb
```

**2. Create the config**

```bash
werb init --url https://app.example.com
```

This writes `config/werb.rb`, guessing the app's name from your Rails
application and picking up `public/icon.png` if it exists.

**3. Try it**

```bash
werb dev
```

Starts `bin/rails server` from this folder on a free port and opens it in a
desktop window. Closing the window stops the server.

**4. Build it**

```bash
werb build
```

The app itself lands in `build/`, ready to run.

**5. Package it**

```bash
werb dist
```

The file you hand to your users lands in `dist/`.

## Configuration

Everything about the desktop app lives in one file. It is plain Ruby, loaded on
its own without booting Rails — so it can read `ENV` or branch however you like.

```ruby
# config/werb.rb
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
  app.copyright   = "© 2026 Example Ltd"
end
```

| Setting | What it does | Default |
|---|---|---|
| `app.name` | Name of the app and its window | From `config/application.rb` |
| `app.url` | Address the app shows | — (needed to build) |
| `app.identifier` | Unique id, reverse-domain style | `com.example.<name>` |
| `app.version` | Version shown by the system and in package names | `1.0.0` |
| `app.window` | `width:` and `height:` of the window | — |
| `app.icon` | One PNG; becomes `.icns`, `.ico` and the Linux menu icon | `public/icon.png` |
| `app.splash` | Shown while the app loads | Icon and name |
| `app.description` | One line shown by installers and package managers | `<name> desktop app` |
| `app.publisher`, `app.email` | Publisher in the Windows installer; maintainer of the `.deb` | The app's name |
| `app.homepage` | Listed in the `.deb` | — |
| `app.copyright` | Shown in macOS's "Get Info" | — |
| `app.categories` | Sections of the Linux applications menu | `"Utility"` |
| `app.license` | Licence named in the `.rpm` | `Proprietary` |
| `app.icon macos:, windows:, linux:` | Your own `.icns`, `.ico` or `.png` for one system, used as it is | Made from `app.icon` |

### Splash

```ruby
app.splash background: "#0b1020", color: "#ffffff", text: "Starting…"  # colours and text
app.splash html: "app/views/desktop/splash.html"                       # your own page
app.splash false                                                       # none
```

Without a splash the app is requested straight away, which shows its first page
a little sooner but leaves the window empty until then.

## Commands

| Command | What it does |
|---|---|
| `werb init --url URL` | Write `config/werb.rb`. Also `--name NAME`, `--force`. |
| `werb dev` | Run this Rails app locally and open it in a desktop window. |
| `werb preview` | Open `app.url` in a desktop window, without building. |
| `werb build [macos] [windows] [linux]` | Assemble the app into `build/`. Default: this system. |
| `werb dist [macos] [windows] [linux]` | Build, then package for handing out, into `dist/`. |
| `werb build all` · `werb dist all` | Every system the gem has a shell for. |

`linux` picks one processor — your machine's if there is a shell for it. Name
`linux-x86_64` or `linux-arm64` to choose, or use `all` for both.

## Packages

`werb dist` makes each system's usual download. Name others with flags; several
at once is fine.

| System | Default | Also |
|---|---|---|
| macOS | `--dmg` — disk image with the app and an Applications shortcut | `--zip` |
| Windows | `--setup` — an installer | `--zip` |
| Linux | `--deb` — Debian and Ubuntu package | `--tar` (`.tar.gz`), `--zip` |

```bash
werb dist linux --deb --tar     # both, for Linux
werb dist windows --zip         # a folder to unzip instead of an installer
werb dist all                   # every system, each in its default form
```

**The Windows installer** needs no administrator rights. It installs for the
current user, adds Start Menu and Desktop shortcuts, and lists the app under
*Installed apps* with a working Uninstall. It is the app's own program carrying
its files — written in Ruby like the rest, so no NSIS, WiX or Inno Setup.

**The `.deb`** installs to `/opt/<app>`, adds a menu entry and icon, and declares
the system libraries it needs so `apt` fetches them.

**The `.dmg`** can only be made on a Mac (it uses macOS's own `hdiutil`); on
other systems a macOS app is zipped instead.

## Two ways to run

**Hosted** — the app shows your deployed site. Nothing of your code, data or
secrets ships inside it, and every deploy reaches every user at once.
This is what `werb build` and `werb dist` produce.

**Embedded** — the shell starts `bin/rails server` itself and shows it.
This is what `werb dev` does while you work.

## Platforms

| System | Shell size | Web view | Tested on |
|---|---|---|---|
| macOS, Apple Silicon | 0.47 MB | WebKit (built in) | macOS, in CI |
| Windows 10/11, x64 | 0.47 MB + 0.2 MB loader | WebView2 | Windows Server, in CI |
| Linux, x86_64 | 0.53 MB | WebKitGTK 4.1 | Ubuntu 22.04, in CI |
| Linux, arm64 | 0.60 MB | WebKitGTK 4.1 | Ubuntu 22.04, in CI |

Every push runs each shell on its own system and checks that a page appears,
then installs each package the way a user would and starts the installed app.

**What your users need**

- **macOS** 11 or later. Nothing to install.
- **Windows** 10 or 11 with WebView2 — part of Windows 11, and present on most
  Windows 10 machines through Edge.
- **Linux** with GTK 3 and WebKitGTK 4.1, glibc 2.35 or later (Ubuntu 22.04,
  Debian 12 and newer). The `.deb` pulls the libraries in by itself.

## Status

Early. What is not done yet:

- Apps are not signed. macOS builds get a local ad-hoc signature only, so
  sharing them needs your own Developer ID and notarization; Windows will show
  a SmartScreen warning for the installer.
- The Windows `.exe` file carries no icon of its own yet (its window, shortcuts
  and *Installed apps* entry do).
- No Intel macOS or Windows ARM shell.
- The Linux tests run under a virtual display, not on a physical desktop.
- No `.rpm` or AppImage yet.

## Working on werb

Everything in this repository is Ruby, and a test keeps it that way.

```bash
bundle install
bundle exec rake test                              # the gem: settings and packaging
bundle exec rake "smoke[shells/macos-arm64/werb]"  # a shell: opens a page, checks it appeared
```

The shell's source is in `shell/`, about 1,200 lines:

| File | Covers |
|---|---|
| `shell.rb` | Start-up, settings, the local Rails server |
| `desktop_core.rb` | What every system shares |
| `desktop_macos.rb` | Cocoa and WebKit |
| `desktop_linux.rb` | GTK and WebKitGTK |
| `desktop_windows.rb` | Win32, COM and WebView2 |

To compile it you need [Spinel](https://github.com/matz/spinel):

```bash
SPINEL=/path/to/spinel bundle exec rake shell
```

The program lands in `build/`. Point the gem at freshly built shells with
`WERB_SHELLS=/path/to/shells`.

On Windows the shell loads Microsoft's `WebView2Loader.dll`, which ships beside
it under Microsoft's licence. It is the one file here that is not ours.

## License

MIT
