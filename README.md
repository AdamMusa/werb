<div align="center">

# werb

**Ship your web app as a native app.**

A cross-platform webview runtime in pure Ruby. Half a megabyte, no Electron, no Rust.

Werb takes any web app (Rails, Sinatra, Hanami, Django, Laravel, Phoenix,
Next.js, whatever serves your pages) and makes it a native app for macOS,
Windows and Linux. Its runtime is Ruby source compiled
ahead of time by [Spinel](https://github.com/matz/spinel), and it renders with
the web view each operating system already has.

[Install](#install) · [Quick start](#quick-start) · [Benchmarks](#benchmarks) · [Configuration](#configuration) · [Packaging](#packaging) · [Bundled apps](#bundled-apps-offline) · [How it works](#how-it-works)

</div>

---

## Install

```bash
gem install werb
```

Or add it to your app's Gemfile:

```bash
bundle add werb
```

Then get this computer ready to build, once:

```bash
werb configure
```

## All of it

This is everything you write to make your web app a desktop app:

```ruby
# werb.rb
Werb.configure do |app|
  app.name = "My App"
  app.url  = "https://myapp.com"
end
```

And everything you run:

```bash
werb dev     # see it in a desktop window
werb dist    # get the installer to hand out
```

There is nothing else to learn. No new language, no API to call from your
pages, no project to restructure. Your app keeps its routes, views, CSS and
JavaScript exactly as they are; werb puts a native window around it and
packages the result. Everything further down this page is optional.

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
werb configure
werb new my_app
cd my_app
bundle install
werb dev
```

**An app you already have**, in any language or framework

```bash
bundle add werb
werb configure   # once per computer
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

### werb against the rest, at a glance

| Compared with | werb is smaller | werb builds faster | werb starts faster | werb uses less memory |
|---|---:|---:|---:|---:|
| Electron | **564×** | **14×** | **1.53×** | **1.48×** |
| Ruflet | **177×** | **450×** ¹ | **1.46×** | **1.41×** |
| Flutter | **83×** | **265×** | **1.42×** | **1.11×** |
| Tauri 2 | **6.9×** | **556×** | **1.12×** | **1.03×** |
| Rust (wry + tao) | **1.6×** | **132×** | **1.30×** | **1.04×** |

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
| **werb** | **0.47 MB** | baseline | **0.24 MB** | none | Ruby |
| Rust (wry + tao) | 0.72 MB | 1.6× larger | 0.35 MB | none | Rust, Xcode tools |
| Tauri 2 | 3.2 MB | 6.9× larger | 1.3 MB | none | Rust, Node, Xcode tools |
| Flutter | 38.8 MB | 83× larger | 15.5 MB | Flutter's own rendering engine | Flutter SDK, Xcode |
| Ruflet | 82.5 MB | 177× larger | 32.3 MB | Flutter's engine and a Ruby runtime | Ruby, Flutter SDK, Xcode, CocoaPods |
| Electron | 263.6 MB | 564× larger | 119.2 MB | a whole browser (Chromium) and Node | Node |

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

Full method, raw numbers and every caveat: [benchmarks/RESULTS.md](benchmarks/RESULTS.md).
The harness is [benchmarks/harness.rb](benchmarks/harness.rb).

## Commands

| Command | What it does |
|---|---|
| `werb new NAME` | Create a new app, ready to run: a small Sinatra app with its `werb.rb`. |
| `werb init` | Add werb to the app in this folder. Rails, Sinatra and other Ruby frameworks are set up for you; for anything else, add one `app.server` line. Options: `--url`, `--name`, `--force`. |
| `werb dev` | Start the app on this computer and open it in a desktop window. |
| `werb preview` | Open the deployed address (`app.url`) in a desktop window, without building. |
| `werb configure` | Set everything up and get this computer ready to build. `--check` only reports. |
| `werb build [SYSTEMS]` | Assemble the app into `build/`. |
| `werb dist [SYSTEMS] [PACKAGES]` | Build, then package for distribution into `dist/`. |

`SYSTEMS` is any of `macos`, `windows`, `linux`, or `all`; none means the system
you are on. A processor can be named too: `linux-arm64`, `macos-x86_64`.

### `werb configure`

Sets everything up and gets this computer ready to build. Run it once:

```bash
werb configure
```

It installs Spinel under `~/.werb`, compiles werb's runtime for this
computer, and then reports what is ready:

```text
Spinel (compiles werb's Ruby runtime to a native program):
  ready: ~/.werb/spinel/spinel
Runtimes (the compiled program inside every app):
  macos-arm64      ready: shipped with the gem, 456 KB
  windows-x86_64   ready: shipped with the gem, 457 KB
  linux-x86_64     ready: shipped with the gem, 522 KB
  …
Packages `werb dist` can make here:
  macOS   .dmg           ready: uses hdiutil
  Windows setup          ready: made by werb itself
  Linux   .deb           ready: made by werb itself
  Linux   .rpm           not available: install rpm
Settings:
  config/werb.rb  ready: My App 1.0.0

This computer is ready: `werb dev`, `werb build`, `werb dist`.
```

`werb configure --check` prints the report without setting anything up.

### Any language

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
| `app.url` | Address the packaged app shows | none (required to build, unless the app is bundled) |
| `app.server` | Command `werb dev` runs to start the app; `%{port}` is filled in. A bundled app starts with it too | Detected by `werb init` |
| `app.bundle` | Ship the app itself, with its server, interpreter, dependencies and database: see [Bundled apps](#bundled-apps-offline) | off |
| `app.setup` | Bundled apps: command run after installing and after each new version | The framework's own migration command for Rails, Hanami, Django and Laravel, else none |
| `app.identifier` | Unique id, reverse-domain style | `com.example.<name>` |
| `app.version` | Three numbers, shown by the system and in file names | `1.0.0` |
| `app.window` | `width:` and `height:` | 1100 × 760 |
| `app.icon` | One PNG, converted to `.icns`, `.ico` and the Linux menu icon | `public/icon.png` |
| `app.icon macos:, windows:, linux:` | Your own `.icns`, `.ico` or `.png` for one system, used as it is | Made from `app.icon` |
| `app.splash` | Shown while the app loads | Icon and name |
| `app.description` | One line for installers and package managers | `<name> desktop app` |
| `app.publisher`, `app.email` | Publisher in the Windows installer; maintainer of Linux packages | The app's name |
| `app.homepage` | Listed in Linux packages | none |
| `app.license` | Licence named in the `.rpm` | `Proprietary` |
| `app.copyright` | Shown by macOS in *Get Info* | none |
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
system's users expect. Name other forms with flags; several at once is fine.

| System | Default | Also |
|---|---|---|
| macOS | `--dmg`: disk image with the app and an Applications shortcut | `--zip` |
| Windows | `--setup`: installer | `--zip` |
| Linux | `--deb`: Debian, Ubuntu | `--rpm`, `--tar`, `--zip` |

```bash
werb dist                        # this system, default package
werb dist linux --deb --tar      # two packages for Linux
werb dist windows --zip          # a folder to unzip instead of an installer
werb dist all                    # every system, each in its default form
```

**Windows installer.** Needs no administrator rights. Installs for the current
user, adds Start Menu and Desktop shortcuts, and registers the app under
*Installed apps* with a working Uninstall. The installer is the app's own
program carrying its files. It is Ruby like the rest, so there is no NSIS, WiX or
Inno Setup to install.

**Debian package.** Installs to `/opt/<app>`, adds a menu entry and icon, and
declares the libraries it needs so that `apt` fetches them. Written directly
from Ruby; `dpkg` is not required to build it.

**Disk image.** Uses macOS's own `hdiutil`, so it is made on a Mac. On other
systems a macOS app is zipped instead.

**RPM.** The one package that needs a tool: `rpmbuild`.

**Reproducible.** The same input gives byte-identical `.deb`, `.tar.gz` and
`.zip` files; timestamps come from `SOURCE_DATE_EPOCH`.

## Bundled apps (offline)

A hosted app is a window on your server. A bundled app *is* the app: one
package holding your web app, its server, the interpreter that runs it, its
dependencies and its database. It installs like any other app and runs with
no network and nothing else installed. One line asks for it:

```ruby
app.bundle true
```

werb works out what runs the app from the app itself: the first word of
`app.server` is traced to its interpreter (through a script's first line, a
virtual environment, a version manager's shim), and where there is no
command, from the project's own files. It then asks that interpreter where it
lives, copies it, and lets the project's own tool bring in the dependencies.
Ruby, Python, PHP and Node are known; [any other](#any-other-language) can be
described in `werb.rb` in the same words.

**Sinatra, or any Rack app**

```ruby
# werb.rb
Werb.configure do |app|
  app.name = "Notes"
  app.bundle true
  app.server = "bundle exec rackup -o 127.0.0.1 -p %{port}"
  app.setup  = "bundle exec ruby setup.rb"   # optional: create or migrate the database
end
```

```ruby
# wherever the app opens its database
DB = SQLite3::Database.new(File.join(ENV.fetch("WERB_DATA", __dir__), "notes.sqlite3"))
```

**Rails**

```ruby
# config/werb.rb
Werb.configure do |app|
  app.name = "Notes"
  app.bundle true
end
```

```yaml
# config/database.yml: the production database goes in the user's data folder
production:
  primary:
    <<: *default
    database: <%= File.join(ENV.fetch("WERB_DATA", "storage"), "production.sqlite3") %>
```

```ruby
# config/environments/production.rb: the app is served on the user's own computer, over http
config.assume_ssl = ENV["WERB_DATA"].nil?
config.force_ssl  = ENV["WERB_DATA"].nil?
```

Give the other production databases of a Rails 8 app (`cache`, `queue`,
`cable`) the same `WERB_DATA` line, and `config/storage.yml` too if you use
Active Storage on disk. `werb build` refuses to go on while `database.yml` or
`force_ssl` are still set for a server, and says what to write. Rails starts
with `bin/rails server -b 127.0.0.1 -p %{port}` and is set up with
`bin/rails db:prepare`. Assets are precompiled into the package.

**Hanami**

```ruby
# config/werb.rb
Werb.configure do |app|
  app.name = "Notes"
  app.bundle true
end
```

Nothing in the app needs editing. A Hanami app reads its database's place
from `DATABASE_URL`, so werb sets that to a SQLite file in the user's data
folder and `HANAMI_ENV` to `production`. It starts with
`bundle exec puma -C config/puma.rb -b tcp://127.0.0.1:%{port}`, is set up
with `bundle exec hanami db migrate --no-dump`, and leaves the `cli` gem
group (Hanami's generators) out with `development` and `test`.

**Django**

```ruby
# werb.rb
Werb.configure do |app|
  app.name = "Notes"
  app.bundle true
end
```

```python
# mysite/settings.py
SECRET_KEY = os.environ.get("WERB_SECRET", "only-for-development")
DEBUG = "WERB_DATA" not in os.environ
ALLOWED_HOSTS = ["127.0.0.1", "localhost"]
DATABASES = {"default": {"ENGINE": "django.db.backends.sqlite3",
                         "NAME": Path(os.environ.get("WERB_DATA", BASE_DIR)) / "db.sqlite3"}}
```

The Python is the one the project uses: `.venv/bin/python` if the project has
a virtual environment, else `python3`; either way the real installation
behind it is what gets copied. Dependencies come from `requirements.txt`
(`pip install --target`, into the package). With gunicorn among them the app
starts with `python -m gunicorn <project>.wsgi --bind 127.0.0.1:%{port} --threads 4`,
without it with Django's own `runserver --noreload`; it is set up with
`python manage.py migrate --noinput`. `werb build` refuses to go on while
`settings.py` does not mention `WERB_DATA`.

**Laravel**

```ruby
# werb.rb
Werb.configure do |app|
  app.name = "Notes"
  app.bundle true
end
```

Nothing in the app needs editing: Laravel takes its settings from the
environment, and werb sets them. The database is SQLite in the user's data
folder (`DB_DATABASE`), `APP_KEY` is each user's own, and everything Laravel
writes (`storage`, its caches, compiled views) goes to the data folder
(`LARAVEL_STORAGE_PATH` and the `APP_*_CACHE` variables). Dependencies come
from `composer install --no-dev`. It runs on PHP's own server with Laravel's
routing, in one process, and is set up with `php artisan migrate --force`.
The `.env` file stays out of the package.

**Node**

```ruby
# werb.rb
Werb.configure do |app|
  app.name = "Notes"
  app.bundle true
  app.setup = "node migrate.js"   # optional
end
```

```js
// the server listens where it is told, and keeps its data where it is told
server.listen(Number(process.env.PORT), process.env.HOST);
const db = new DatabaseSync(path.join(process.env.WERB_DATA || __dirname, "notes.db"));
```

With no `app.server` the app starts with `node .` (what `package.json` names
as `main`), with `HOST=127.0.0.1`, `PORT` and `NODE_ENV=production` set.
Dependencies come from `npm ci --omit=dev` when there is a
`package-lock.json`.

Then, as always:

```bash
werb dist
```

```text
Packaged Notes 1.0.0 for macos-arm64, with the app and what runs it inside
  build/macos-arm64/Notes.app            (37.8 MB)
  dist/Notes-1.0.0-macos-arm64.dmg       (13.9 MB)
```

`app.server` and `app.setup` replace the commands above (`app.setup = false`
for none). A command you write must name `%{port}` and `127.0.0.1`, so that
nothing else on the network can reach the server.

### Any other language

Everything werb knows about a language is a description: a table of plain
values in [`lib/werb/runtimes.rb`](lib/werb/runtimes.rb). The code that
bundles and the program that starts the server name no language at all (a
test keeps it so). The same words work in `werb.rb`, so an app in a language
werb has never heard of is bundled by describing it:

```ruby
python = `python3 -c "import sys; print(sys.base_prefix)"`.strip

Werb.configure do |app|
  app.name = "Notes"
  app.bundle runtime: python,                                # the interpreter's folder on this computer
             exclude: ["lib/python*/test", "**/__pycache__"],  # what of it to leave behind
             path: ["runtime/bin"],                          # where its programs are, inside the package
             env: { "PYTHONHOME" => "%{runtime}", "NOTES_DB" => "%{data}/notes.db" },
             unset: ["PYTHONPATH", "VIRTUAL_ENV"]
  app.server = "python3 server.py --host 127.0.0.1 --port %{port}"
  app.setup  = "python3 migrate.py"
end
```

When `runtime:` is given, nothing werb knows is added: that is the whole
description. Without it, what you give is laid over the description werb
found (more to `exclude`, another `env` entry, your own `install`).

| Word | Says |
|---|---|
| `runtime` | The interpreter's folder on this computer, carried into the package as `runtime/` |
| `include`, `exclude` | What of that folder is carried, and what is not (`*` within a name, `**` across folders) |
| `carry` | Other folders to carry: place in the package => folder on this computer |
| `copy`, `write` | A file under a second name; a file with the text you give |
| `path` | Folders of the package that hold programs. The first word of a command is looked for there |
| `install` | Commands run in the copy of the app to bring its dependencies in (`install_env`, `install_unset`: their environment) |
| `cache` | Folders of the app that `install` fills, kept between builds |
| `prune` | What is removed from the copy of the app afterwards |
| `env`, `unset` | The server's environment: what is set, and what a developer's terminal may have set and must go |
| `folders` | Folders made in the user's data folder |
| `program`, `probe`, `tools` | Where the interpreter is, questions put to it (`%{name}` is the answer), and other tools the install step uses |
| `checks`, `notes` | What the app's own files must say, and what to tell the developer |
| `rules`, `platforms` | Settings that apply when the project has certain files or lines, or on one system |

In any value, `%{root}` is the installed package, `%{app}` and `%{runtime}`
its two folders, `%{data}` the user's data folder (`%{data_url}` as an address
writes it), `%{port}` the port, `%{version}` the app's version, and
`%{secret}` and `%{key}` a secret of 128 and of 32 characters made for each
user on first start.

Whatever the language, the same work is done on what was carried: every
program and library is found (Mach-O on macOS, ELF on Linux), each library it
loads from outside the system is brought into the package and the reference
rewritten to be relative, scripts that name their interpreter by a folder of
your computer are pointed at the one in the package, everything is signed on
macOS, and the build fails if anything still refers to a place outside the
package and the system.

### What goes in

| In the package | Where it comes from |
|---|---|
| `app/` | Your app's folder, without what the ignore list names, and with its dependencies where its own tool puts them (`vendor/bundle`, `python_modules`, `vendor`, `node_modules`). Nothing is installed on your computer |
| `runtime/` | The interpreter the project uses, copied from your computer |
| `libs/` | Shared libraries the interpreter and the dependencies load (OpenSSL, ICU, libyaml and the like) |
| `werb-serve` | Half a megabyte: starts the server, stops it, and knows no language |
| The runtime | The same half megabyte as a hosted app |

Left out by default: `.git`, `.github`, `.bundle`, `log`, `tmp`, `test`,
`spec`, `coverage`, `node_modules`, `storage`, `vendor/bundle`, the build and
dist folders, SQLite files (`*.sqlite3`, `*.sqlite`), `.env` files,
`config/master.key` and `config/credentials/*.key`, and for each language its
own (virtual environments and `__pycache__`, Composer's `vendor`, which the
install step makes again). Add your own, written as in a `.gitignore`:

```ruby
app.bundle ignore: ["docs", "*.psd", "/design"]              # more to leave out
app.bundle without: ["development", "test", "staging"]       # Ruby: gem groups to leave out
```

Everything in the package can be read by whoever installs it. Do not ship a
secret that guards something on your servers.

### The user's data

The installed app is read-only, and is replaced whole by each new version. So
whatever the app writes belongs in the user's own data folder, which the
server is given as `WERB_DATA`:

| System | `WERB_DATA` |
|---|---|
| macOS | `~/Library/Application Support/<app.identifier>` |
| Linux | `$XDG_DATA_HOME/<app.identifier>`, normally `~/.local/share/<app.identifier>` |
| Windows | `%LOCALAPPDATA%\<app.identifier>` |

Installing a newer version leaves that folder alone, so the data stays.
`app.setup` is how the database catches up: it runs before the server on the
first start after installing, and again on the first start of each new
`app.version` (with `WERB_VERSION` set, and `WERB_PREVIOUS_VERSION` when there
was one). If it fails the app shows why and does not start, and it runs again
next time.

The same folder holds `server.log` (what the server printed since it last
started), `secret` (made once, private to the user) and `version`.

### How it runs

When the app is opened, the runtime picks a free port and starts
`werb-serve`, a second small program compiled from Ruby like the runtime
itself. It sets the environment, runs the setup command if the version is
new, and starts your server command with the interpreter inside the package.
The window shows the splash until the port answers, and then the app. When
the window closes, or the app is quit or killed outright, `werb-serve` stops
the server and everything the server started; a server never outlives its
window. If the server stops before it answers, the window shows the end of
its log and where the log is.

Every server is given:

| Variable | Value |
|---|---|
| `WERB_DATA` | The user's data folder |
| `PORT`, `WERB_PORT` | The port to listen on (also `%{port}` in `app.server`) |
| `WERB_SECRET` | 128 random characters, made on first start and kept in the data folder |
| `WERB_VERSION`, `WERB_ROOT` | `app.version`, and where the app is installed |

and each kind of app what it expects besides: `RAILS_ENV`, `RACK_ENV`,
`APP_ENV`, `HANAMI_ENV` and `NODE_ENV` as `production`, `SECRET_KEY_BASE`,
Laravel's `APP_KEY`, `DATABASE_URL` for Hanami, `DB_DATABASE` for Laravel,
`HOST=127.0.0.1` for Node, and the variables that keep each interpreter to
the package (`PYTHONHOME`, `PHPRC`, `GEM_HOME` and the like).

### Size

An interpreter and its library are tens of megabytes before any of your code,
so this mode is far from the half megabyte of a hosted app. Measured on an
Apple M2 with Homebrew's interpreters, the same notes page in each:

| App | Interpreter | Installed | `.dmg` | First page |
|---|---|---:|---:|---:|
| Sinatra 4.2 | Ruby 4.0 | 38 MB | 14.7 MB | 0.4 s |
| Hanami 3.0, as `hanami new` makes it (no assets) | Ruby 4.0 | 69 MB | 22.3 MB | 0.9 s |
| Rails 8.1, as `rails new` makes it | Ruby 4.0 | 97 MB | 32.2 MB | 1.3 s (3.3 s on the very first start) |
| Django 6.1 with gunicorn | Python 3.14 | 62 MB | 20.1 MB | 0.5 s (2.4 s on the very first start) |
| Laravel 13 | PHP 8.5 | 115 MB | 38.7 MB | 0.5 s |
| Node's own http and sqlite | Node 26 | 123 MB | 37.9 MB | 0.4 s |
| Python's own http.server and sqlite3, described in `werb.rb` | Python 3.14 | 39 MB | 13.8 MB | 0.4 s |

Homebrew's Node and PHP are built against many shared libraries (ICU alone is
33 MB), which all travel; an interpreter built as one program is smaller. On
Linux and Windows in CI, the Sinatra app with Ruby 3.4 is a 13 MB `.deb` and a
14 MB Setup, and the Node app a 39 MB `.deb`.

### Limits

- **Desktop only**: macOS, Windows and Linux.
- **Built on the system it is for.** The package carries the interpreter and
  the compiled dependencies of the computer that builds it, so a macOS app is
  built on a Mac, a Windows app on Windows, a Linux app on Linux, each for
  its own processor. Hosted apps still build for every system from one
  machine. To cover all three, build in CI: this repository's own workflow
  does (`bundled-build` in `.github/workflows/ci.yml`).
- **What has been tried.** Ruby on all three systems. Python, PHP and Node
  on macOS with Homebrew's builds, and Node on Linux as well. Python and PHP
  on Linux, and anything but Ruby on Windows, are described but have not
  been run: expect to adjust the description. An interpreter installed by a
  Linux distribution's own packages keeps its parts in shared places
  (`/usr`), which Ruby's description refuses.
- **The interpreter must be able to run from another folder.** Python, Node
  and PHP find their own library from where they are; Ruby needs to be told
  (`RUBYLIB`), which its description does. A PHP extension built as a
  separate file and switched on in your own `php.ini` is carried, but not
  switched on: say so in `write`.
- **SQLite** is the database this is made for: one file in `WERB_DATA`. A
  database that needs its own server is not bundled.
- **Libraries opened by name at run time are not seen.** werb follows what
  every program is linked to. A dependency that looks a library up only when
  it runs (ruby-vips looking for libvips, for example) will find it on your
  computer and not on your user's.
- **The app runs on systems as new as the one that built it.** On Linux the
  C library is the system's own; on macOS an interpreter was built for a
  macOS version and up (Homebrew's, for the one you are on). Build on the
  oldest release you support.
- **macOS needs Apple's command line tools** on the build machine (`otool`,
  `install_name_tool`, `codesign`).
- **Windows Setup unpacks with the `tar` that is part of Windows 10 and 11**,
  shows no progress while it does, and installs under a path of some length:
  a dependency with very long file paths can pass Windows' 260 character limit.
- **Signing is ad hoc**, as for hosted apps: every program inside is signed
  and the app verifies (`codesign --verify --deep --strict`), but handing it
  to others needs your Developer ID and notarization.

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

An app can run in three ways:

- **Hosted.** The window shows your deployed app. None of your code, data or
  secrets ship inside it, and every deploy reaches every user at once. This is
  what `werb build` and `werb dist` produce.
- **Bundled.** The package holds the app itself, the interpreter that runs
  it and its dependencies, and the runtime has `werb-serve` start that server
  on the user's computer. This is what `werb build` and `werb dist` produce
  with `app.bundle true`: see [Bundled apps](#bundled-apps-offline).
- **Local.** The runtime starts your app's own server on a free port and shows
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
then installs each package the way a user would (opens the disk image,
installs the `.deb`, runs Setup and Uninstall) and starts the installed app.

**What your users need**

- **macOS** 11 or later. Nothing to install.
- **Windows** 10 or 11 with WebView2, which is part of Windows 11 and present on most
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

| Way of shipping | macOS | Linux | Windows |
|---|---|---|---|
| Hosted (`app.url`) | Verified in CI | Verified in CI | Verified in CI |
| Bundled (`app.bundle`) | Verified in CI | Verified in CI | Verified in CI |

Bundled apps are new. "Verified" means that CI builds a Sinatra and SQLite
app on that system (Apple Silicon and Intel Macs, x86_64 and arm64 Linux,
x64 Windows), installs the package on a second machine that was given no
Ruby of ours, and checks that the page appears, that a record survives
quitting, a kill and an upgrade from 1.0.0 to 1.1.0, and that no server is
left running. A Node app goes through the same on Linux and macOS. Rails,
Hanami, Django and Laravel have been taken through the same steps on macOS
only.

## Vision

werb does one thing: it bundles one web app into one native app.

- **One app, one window.** werb is not a browser. No tabs, no address bar,
  no bookmarks. Your app brings its own navigation.
- **Small and fast first.** Half a megabyte and a quick start are the
  point. A feature that costs size, memory or start-up time has to earn it.
- **Ruby all the way down.** The runtime, the packaging and the installers
  are Ruby, compiled with Spinel. No C, Rust, Swift, Kotlin or JavaScript
  in the project.
- **The same everywhere.** What works on one system should work on the
  others. A feature for only one system is the exception.
- **Nothing to learn.** One `werb.rb`, a handful of commands, and your web
  app unchanged.
- **Any web app.** Rails, Sinatra, Django, Laravel, Node: if it answers on
  a URL, werb ships it.

## Contributing

Contributions are very welcome, as long as they fit the vision above. Bug
fixes, a missing platform behaviour, smaller or faster runtimes, better
packaging and clearer docs all do. If you are unsure whether an idea fits,
open an issue first and ask before writing the code.

A few practical notes:

- Source is Ruby only, and `bundle exec rake test` must pass.
- Do not include compiled runtimes (`shells/`) in a pull request. They are
  rebuilt by the project's own workflow after merging.
- If a change makes the runtime bigger or heavier, say by how much.

## Development

```bash
bundle install
bundle exec rake test                              # the gem: settings, commands, packaging
bundle exec rake "smoke[shells/macos-arm64/werb]"  # a runtime: opens a page, checks it appeared
bundle exec rake packages                          # packages, installs and runs a sample app
bundle exec rake bundled:packages bundled:journey  # the same for a bundled app: installs 1.0.0, uses it, upgrades to 1.1.0
bundle exec rake bundled:node                      # a Node app through the same engine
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

`werb configure` compiles it for this computer.

A bundled app adds `serve.rb` (with `serve_windows.rb`), compiled to a
second program, `werb-serve`, which starts and stops the app's server. What
each language needs is data, in `lib/werb/runtimes.rb`; `lib/werb/plan.rb`
works out which description fits a project and `lib/werb/bundle.rb` carries
it out.

On Windows the runtime loads Microsoft's `WebView2Loader.dll`, which ships
beside it under Microsoft's licence. It is the one file here that is not ours.

## License

MIT
