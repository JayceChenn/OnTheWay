<div align="center">

[简体中文](distribution.md) · **English**

</div>

# Standalone macOS distribution

## Scope

- Apple Silicon, macOS 13.5 or later.
- Node.js 26.12.1, the service, diagnostics and seven Modes are bundled.
- The Milk Frog model is not bundled; its 25 rendered images and upstream non-commercial license are. Apache-2.0 does not replace asset terms.
- Users need no Node.js, Homebrew, Xcode or source checkout.
- This is direct distribution outside the Mac App Store; final delivery follows the signing/notarization steps below.

## Building

Developers need macOS, Node.js 26.8.1+ and Xcode Command Line Tools:

```sh
npm run check
npm test
npm run test:macos
# Commit source changes before release packaging.
npm run package:macos
```

The first standalone build downloads the pinned official runtime from nodejs.org, checks its fixed SHA-256, then extracts it. Downloads are cached in `.ontheway/downloads/`. The installed app does not download runtimes or assets.

Outputs in ignored `dist/`:

- `standalone/OnTheWay.app`
- `OnTheWay-<version>-macOS-arm64.dmg`, with an Applications shortcut.
- `OnTheWay-<version>-macOS-arm64.zip`, containing the same app.
- `SHA256SUMS` and `release-manifest.json`, identifying the archives and build.

`npm run build:macos` still creates `.ontheway/OnTheWay.app` for development. Packaging does not overwrite that copy. No separate asset skin-pack interface has been added.

## Version and source identity

`package.json` is the single source for `version` (numeric `major.minor.patch`) and `buildNumber` (integer 1–9999). Increment the build number for a new distributed build. Both the main app and launch helper receive those values in `Info.plist` and `Contents/Resources/BuildInfo.json`.

`BuildInfo.json` and `release-manifest.json` record the source commit and whether the tree was dirty. Release packaging rejects uncommitted/untracked source changes and detects changes during build verification. Ignored local outputs are excluded. A source archive without Git records `sourceCommit` and `sourceDirty` as `null`; official draft/release artifacts should be built from a clean Git checkout. Development builds may be dirty and record that fact.

Build number and source identity are distinct from signature/notarization status. Signing or stapling changes bytes: regenerate archives and checksums afterward. The packaging script records `notarized: false`; it does not submit to Apple or claim notarization success.

## Paths and first use

Standalone `Configuration.json` contains only deployment type and schema version. The app and helper locate resources relative to the actual app location, without developer-specific absolute paths.

Connection and consent files are created under `~/Library/Application Support/OnTheWay/runtime/`. Other preferences and custom Modes retain their local storage locations. Agent paths resolve for the current user; the app does not copy the developer's conversations, tokens or consent.

The service binds only to `127.0.0.1` on a system-assigned port. A per-user connection file tells the native app where to connect. No Agent is read or enabled for companion launch before consent. See [installation and usage](guide.en.md).

## Relocation checks

```sh
npm run test:standalone
```

The verifier copies the app to a new path containing spaces, uses a fresh HOME with empty consent and a system-only PATH, then starts the bundled service. It checks:

- Runtime linkage to system libraries only and intact signatures after relocation.
- Matching main/helper version metadata; all Milk Frog images and licenses.
- A connection file with mode 0600 and no user state written into the app.
- Rejection of task events before consent; running/waiting after consent; clearing and stopping after revocation.

Native regressions separately test shared path resolution. These checks do not replace manual installation on a fresh Mac, other macOS versions, or final notarization testing. Intel is unsupported.

## Signing and notarization

After obtaining a Developer ID Application certificate, set `ONTHEWAY_SIGN_IDENTITY` to its certificate name. Builds sign the embedded Node runtime, launch helper and main app in that order, using Hardened Runtime. Only Node receives the JIT entitlement.

Do not commit private keys, Apple account passwords or notarization credentials. Complete Apple notarization, ticket stapling, final archive/checksum generation and validation before final distribution. Scripts do not upload to Apple/GitHub or change repository visibility automatically. See the [release checklist](release-checklist.en.md).
