[werb](../README.md) · **Getting started** · [Configuration](configuration.md) · [Commands](commands.md) · [Packaging](packaging.md) · [Bundled apps](bundled.md) · [Signing](signing.md) · [Mobile](mobile.md) · [Benchmarks](benchmarks.md) · [How it works](how-it-works.md) · [Contributing](contributing.md)

# Getting started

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
  build/macos-arm64/My App.app                    (0.2 MB)
  dist/My App-1.0.0-macos-arm64.dmg               (0.1 MB)
Packaged My App 1.0.0 for windows-x86_64, showing https://app.example.com
  build/windows-x86_64/My App                     (0.6 MB)
  dist/My App-1.0.0-windows-x86_64-setup.exe      (0.6 MB)
Packaged My App 1.0.0 for linux-x86_64, showing https://app.example.com
  build/linux-x86_64/my-app                       (0.3 MB)
  dist/my-app_1.0.0_amd64.deb                     (0.1 MB)
```

## Phones

The same `werb.rb` builds for iOS and Android (experimental):

```bash
werb dev ios              # in the iOS Simulator
werb build android        # an .apk, made with nothing installed but Ruby
werb dist ios android     # the releases: an .ipa and an .apk
```

See [Mobile](mobile.md).

## What your users need

- **macOS** 11 or later. Nothing to install.
- **Windows** 10 or 11 with WebView2, which is part of Windows 11 and present on most
  Windows 10 machines through Edge.
- **Linux** with GTK 3 and WebKitGTK 4.1, glibc 2.35 or later (Ubuntu 22.04,
  Debian 12 and newer). The packages pull the libraries in by themselves.

---

[Configuration](configuration.md) →
