[werb](../README.md) · [Getting started](getting-started.md) · [Configuration](configuration.md) · **Commands** · [Packaging](packaging.md) · [Bundled apps](bundled.md) · [Signing](signing.md) · [Mobile](mobile.md) · [Benchmarks](benchmarks.md) · [How it works](how-it-works.md) · [Contributing](contributing.md)

# Commands

| Command | What it does |
|---|---|
| `werb new NAME` | Create a new app, ready to run: a small Sinatra app with its `werb.rb`. |
| `werb init` | Add werb to the app in this folder. Rails, Sinatra and other Ruby frameworks are set up for you; for anything else, add one `app.server` line. Options: `--url`, `--name`, `--force`. |
| `werb dev` | Start the app on this computer and open it in a desktop window. |
| `werb preview` | Open the deployed address (`app.url`) in a desktop window, without building. |
| `werb configure` | Set everything up and get this computer ready to build. `--check` only reports. |
| `werb build [SYSTEMS]` | Assemble the app into `build/`. |
| `werb dist [SYSTEMS] [PACKAGES]` | Build, then package for distribution into `dist/`. |

`SYSTEMS` is any of `macos`, `windows`, `linux`, `ios`, `android`, or `all`
(every desktop system); none means the system you are on. A processor can be named too: `linux-arm64`, `macos-x86_64`.

## `werb configure`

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
  macos-arm64      ready: shipped with the gem, 250 KB
  windows-x86_64   ready: shipped with the gem, 439 KB
  linux-x86_64     ready: shipped with the gem, 275 KB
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

---

← [Configuration](configuration.md) · [Packaging](packaging.md) →
