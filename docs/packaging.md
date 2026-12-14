[werb](../README.md) · [Getting started](getting-started.md) · [Configuration](configuration.md) · [Commands](commands.md) · **Packaging** · [Bundled apps](bundled.md) · [Signing](signing.md) · [Mobile](mobile.md) · [Benchmarks](benchmarks.md) · [How it works](how-it-works.md) · [Contributing](contributing.md)

# Packaging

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

**Phones.** `werb dist ios` makes an `.ipa`, `werb dist android` an `.apk`
(`--aab` for Google Play). See [Mobile](mobile.md).

---

← [Commands](commands.md) · [Bundled apps](bundled.md) →
