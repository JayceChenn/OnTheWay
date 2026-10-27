<div align="center">

[简体中文](design.md) · **English**

</div>

# Architecture and development

OnTheWay is a local macOS task-progress tool. It observes the current conversation turn and estimates progress from available plans, state and tool activity. Percentages do not prove that work has passed independent review. No extra model calls are made.

## Data flow

```text
Authorized local Agent records → Platform adapters → Normalized events → TaskStore
                                                                           ↓
                                            Local HTTP snapshots / SSE → Native UI
```

- `src/adapters/`: local record adapters and file observation for Codex, Claude desktop Code and DeepSeek Harness.
- `src/core/`: event validation, turn state, estimation and bounded history.
- `src/server.mjs`: loopback-only local service.
- `native/macos/`: AppKit dashboard, menu, companion windows, attachment and lifecycle.
- `skins/`: production Modes, extension interfaces, assets and rendering tests; see the [Mode guide](../skins/README.en.md).
- `integrations/`: optional hooks and DeepSeek plugin. Passive desktop monitoring does not require Agent reports.
- `web/`: local diagnostics, not the product's primary interface.

## Consent and local configuration

Reading is denied without confirmed sharing consent. Platform observation starts only after a user confirms that platform in the consent dialog or Settings. Revocation stops observation and removes that platform's tasks.

Agent selection and launch-with-Agent remain off before authorization. Initial consent enables both for authorized platforms only; later explicit choices to disable them are respected. Revocation also disables the platform's selection and companion launch.

First launch displays consent; preselection alone is not consent. Declining saves that choice and disables companion launch. Later manual launches do not repeatedly ask. If a legacy launch helper starts an unauthorized app, the app disables that setting and requests consent again. The helper also checks confirmed sharing consent on every Agent launch; missing, corrupt or unconfirmed consent cannot trigger it.

Development builds use ignored `.ontheway/` files for connection information, configuration, builds and reports. Standalone builds keep runtime connection and sharing files in `~/Library/Application Support/OnTheWay/runtime/`. Native preferences, launch settings and custom Modes are local user state. Do not distribute tokens or personal configuration.

## Display and lifecycle

The dashboard groups tasks by platform; companions stay outside Agent windows. Tasks appear in arrival order unless manually reordered. Saved ordering never makes finished tasks reappear.

Startup checks current tasks before revealing the list. Completed and failed tasks disappear after a brief hold; waiting tasks have a blue input label. Titles, percentages and controls adapt to space. Manual resizing stops at the minimum size; insufficient outside space may hide the companion, which returns on the same edge when space becomes available.

Closing the dashboard or hiding companions does not stop monitoring. Hidden/covered windows reduce UI polling and suspend decorative animations; restoration uses the current snapshot. Modes affect appearance only, not estimation.

## Build and verification

Development requires macOS, Xcode Command Line Tools and Node.js 26.8.1 or later:

```sh
npm run check
npm test
npm run test:macos
npm run build:macos
```

Native tests need an interactive desktop session. `.ontheway/OnTheWay.app` is a development build with local paths. `npm run package:macos` creates the relocatable distribution with a bundled runtime; see the [distribution guide](distribution.en.md).

`CodexAcceptance.swift` and `scripts/build-codex-acceptance.mjs` create isolated regression apps on demand, not product installers. Historical manual test apps and design previews are archived.

See [performance verification](performance.en.md). Host record formats can change; synthetic records do not replace compatibility checks with real Agent versions.
