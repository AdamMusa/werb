[werb](../README.md) · [Getting started](getting-started.md) · **Configuration** · [Commands](commands.md) · [Packaging](packaging.md) · [Bundled apps](bundled.md) · [Signing](signing.md) · [Mobile](mobile.md) · [Benchmarks](benchmarks.md) · [How it works](how-it-works.md) · [Contributing](contributing.md)

# Configuration

Everything about the desktop app lives in one Ruby file: `config/werb.rb` in a
Rails app, `werb.rb` at the top of any other. It is loaded on its own, without
booting your app, so it can read `ENV` or branch however you like.

```ruby
Werb.configure do |app|
  app.name       = "Alkimist"
  app.url        = "https://app.example.com"
  app.identifier = "com.example.alkimist"
  app.version    = "1.0.0"

  app.window width: 1200, height: 800, min_width: 800, min_height: 500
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
| `app.url` | Address the packaged app shows | none (required to build) |
| `app.server` | Command `werb dev` runs to start the app; `%{port}` is filled in | Detected by `werb init` |
| `app.identifier` | Unique id, reverse-domain style | `com.example.<name>` |
| `app.version` | Three numbers, shown by the system and in file names | `1.0.0` |
| `app.window` | Initial `width:` and `height:` | 1100 × 760 |
| `app.window` | Optional `min_width:`, `min_height:` and `maximized: true` for desktop windows | System minimum, unmaximized |
| `app.window` | Optional `autoplay: true` to allow media playback without a user gesture | System policy |
| `app.icon` | One PNG, converted to `.icns`, `.ico` and the Linux menu icon | `public/icon.png` |
| `app.icon macos:, windows:, linux:` | Your own `.icns`, `.ico` or `.png` for one system, used as it is | Made from `app.icon` |
| `app.splash` | Shown while the app loads | Icon and name |
| `app.description` | One line for installers and package managers | `<name> desktop app` |
| `app.publisher`, `app.email` | Publisher in the Windows installer; maintainer of Linux packages | The app's name |
| `app.homepage` | Listed in Linux packages | none |
| `app.license` | Licence named in the `.rpm` | `Proprietary` |
| `app.copyright` | Shown by macOS in *Get Info* | none |
| `app.macos minimum_version:` | Minimum macOS version (`LSMinimumSystemVersion` in `Info.plist`, `"11.0"` or higher) | `"11.0"` |
| `app.categories` | Sections of the Linux applications menu | `"Utility"` |
| `app.linux depends:` | Extra Debian package dependencies added to `.deb` `Depends:`, such as `["ffmpeg", "libc6 (>= 2.38)"]` | none |

Mistakes are reported before anything is built, in the file's own terms:

```text
werb: werb.rb: app.version must be three numbers, such as 1.2.0.
```

## Window

Set either minimum or both, in logical pixels. The minimum applies to the
page area, excluding the title bar and borders. If the starting size is
smaller, the window opens at the minimum. Omit a minimum to leave that
dimension up to the system.

Set `maximized: true` to open the desktop window filling the screen's usable
area while keeping the title bar, Dock or taskbar, and menu bar. Unmaximizing
returns to `width:` and `height:`.

Set `autoplay: true` to allow audio and video playback without a prior user
gesture across macOS, Windows and Linux desktop web views (note: elevated
Windows processes ignore `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS`).

## Splash screen

```ruby
app.splash background: "#0b1020", color: "#ffffff", text: "Starting…"  # colours and text
app.splash html: "app/views/desktop/splash.html"                       # your own page
app.splash false                                                       # none
```

Without a splash the app is requested straight away: its first page appears a
little sooner, but the window is empty until then.

## Any language

Werb is written in Ruby, but the app it wraps does not have to be. The
runtime shows a web address in a native window, so anything that serves
pages works. Tell `werb dev` how to start yours:

```ruby
app.server = "python manage.py runserver 127.0.0.1:%{port}"   # Django
app.server = "php artisan serve --host=127.0.0.1 --port=%{port}"   # Laravel
app.server = "npm run dev -- --port %{port}"                  # Node
```

The developer needs Ruby installed to run the `werb` command. The people who
use the finished app need nothing.

## Phones

The settings for iOS and Android (`app.mobile`, `app.permissions`, `app.ios`, `app.android`) are on the [Mobile](mobile.md) page; signing settings are on [Signing](signing.md).

---

← [Getting started](getting-started.md) · [Commands](commands.md) →
