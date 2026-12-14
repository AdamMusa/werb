[werb](../README.md) · [Getting started](getting-started.md) · [Configuration](configuration.md) · [Commands](commands.md) · [Packaging](packaging.md) · [Bundled apps](bundled.md) · [Signing](signing.md) · [Mobile](mobile.md) · [Benchmarks](benchmarks.md) · [How it works](how-it-works.md) · **Contributing**

# Contributing

## Vision

werb does one thing: it bundles one web app into one native app.

- **One app, one window.** werb is not a browser. No tabs, no address bar,
  no bookmarks. Your app brings its own navigation.
- **Small and fast first.** A quarter of a megabyte and a quick start are the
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

On Windows the runtime loads Microsoft's `WebView2Loader.dll`, which ships
beside it under Microsoft's licence. It is the one file here that is not ours.

---

← [How it works](how-it-works.md)
