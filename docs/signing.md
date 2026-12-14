[werb](../README.md) · [Getting started](getting-started.md) · [Configuration](configuration.md) · [Commands](commands.md) · [Packaging](packaging.md) · [Bundled apps](bundled.md) · **Signing** · [Mobile](mobile.md) · [Benchmarks](benchmarks.md) · [How it works](how-it-works.md) · [Contributing](contributing.md)

# Signing

On a Mac, werb finds your Apple signing itself. There is nothing to set.

| Command | Signed with |
|---|---|
| `werb build macos` | ad hoc: runs on your Mac |
| `werb dist macos` | the Developer ID in your keychain, hardened runtime and timestamp, the `.dmg` too |
| `werb build ios` | your development identity and a provisioning profile that covers `app.identifier` |
| `werb dist ios` | the App Store profile for `app.identifier` when your Mac has one, else ad hoc, else development |

`werb configure --check` says what it found. When the keychain has nothing
that fits, the app is still built, and werb says why it is not signed.

To choose yourself, or to have Apple notarize the macOS app so other Macs
open it without a warning:

```ruby
app.macos identity: "Developer ID Application: Your Company (TEAMID)"
app.macos notarize: "werb"   # once: xcrun notarytool store-credentials werb
app.ios team: "TEAMID"       # when your Mac has profiles of several teams
app.ios identity: "Apple Distribution: Your Company (TEAMID)", profile: "ios/app.mobileprovision"
app.macos sign: false        # or app.ios sign: false
```

`WERB_SIGN=off` makes werb look for nothing, for builds that must not touch
the keychain.

---

← [Bundled apps](bundled.md) · [Mobile](mobile.md) →
