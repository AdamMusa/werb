[werb](../README.md) · [Getting started](getting-started.md) · [Configuration](configuration.md) · [Commands](commands.md) · [Packaging](packaging.md) · [Bundled apps](bundled.md) · [Signing](signing.md) · [Mobile](mobile.md) · [Benchmarks](benchmarks.md) · **How it works** · [Contributing](contributing.md)

# How it works

```text
   werb.rb ──▶ werb dist ──▶  .dmg  ·  Setup.exe  ·  .deb
                                  │
                         ┌────────┴─────────┐
                         │   werb runtime   │   ~0.26 MB · Ruby compiled by Spinel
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

- **Hosted.** The window shows your deployed app. None of your code, data or
  secrets ship inside it, and every deploy reaches every user at once. This is
  what `werb build` and `werb dist` produce.
- **Local.** The runtime starts your app's own server on a free port and shows
  that. This is what `werb dev` does while you work.

## Platforms

| System | Runtime | Webview | Verified in CI on |
|---|---|---|---|
| macOS, Apple Silicon | 0.26 MB | WebKit (built in) | macOS, Apple Silicon |
| macOS, Intel | 0.24 MB | WebKit (built in) | macOS, Intel |
| Windows 10 / 11, x64 | 0.45 MB + 0.2 MB loader | WebView2 | Windows Server |
| Linux, x86_64 | 0.28 MB | WebKitGTK 4.1 | Ubuntu 22.04 |
| Linux, arm64 | 0.29 MB | WebKitGTK 4.1 | Ubuntu 22.04 |

Every push runs each runtime on its own system and checks that a page appears,
then installs each package the way a user would (opens the disk image,
installs the `.deb`, runs Setup and Uninstall) and starts the installed app.

On Linux systems where WebKitGTK turns hardware acceleration off (such as
virtual machines or older graphics), the runtime disables GTK animations so
the window renders reliably; pages will see `prefers-reduced-motion: reduce`.

Phones: see [Mobile](mobile.md).

---

← [Benchmarks](benchmarks.md) · [Contributing](contributing.md) →
