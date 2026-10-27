<div align="center">

[简体中文](README.md) · **English**

</div>

# OnTheWay progress Modes · v1

This directory contains native Mode definitions, rendering interfaces, examples and tests. Production Modes do not load webpages, remote resources, 3D models or third-party runtimes. They affect appearance, never task progress.

Milk Frog renders are bundled automatically and retain the upstream non-commercial terms. They are not Apache-2.0 assets. See [THIRD_PARTY_NOTICES](../THIRD_PARTY_NOTICES) and [LICENSE-Naiwa.md](assets/milkfrog/LICENSE-Naiwa.md).

## Built-in Modes

Select a Mode in the app or menu. Classic remains the default and can always be restored.

| Mode | Renderer | Appearance |
| --- | --- | --- |
| Classic | `classic` | Fine track with a subtle moving sheen |
| Pac-Man | `pacman` | Orange-red character at the muted red fill endpoint; dense yellow pellets move left ahead of it, without an empty track; a soft yellow halo pulses once per second at 100% |
| Rhythm | `dj` | Dense white 7-point bars; passed bars become fully colored and oscillate between 6.5 and 14 points, including during stalled progress or input requests |
| Flow | `flow` | Blue/cyan through purple/pink to pale gold, with stronger light effects as progress grows |
| Milk Frog | `milkfrog` | Offline-rendered 3D running character; holds its belly when progress stalls |
| DNA | `dna` | Rotating blue/orange double helix with tilting connecting bonds; gray dashes ahead of progress |
| ECG | `ecg` | Varied, fixed-shape green pulses move left; an unfilled black baseline remains ahead |

Selection persists and applies to all companions and the dashboard without resetting progress. Waiting/stale states freeze progress; Rhythm and ECG retain decorative movement, while other waiting-state animations stop. Completed tasks retain Classic sheen, Flow effects, Rhythm oscillation, Pac-Man halos, DNA rotation and ECG movement until removed by the app. Hidden windows stop animations; reduced-motion mode uses static rendering.

Decorative motion is not progress evidence: the percentage and fill boundary represent the estimate. Modes cannot change completion timing.

## Customize without compiling

1. Choose “Open custom Mode folder” from the Mode page/menu.
2. Add a compatible v1 JSON file. Start with [sunset-flow.json](examples/sunset-flow.json), changing its ID, name and colors.
3. Refresh the Mode list and select it. Refresh reads local definitions without restarting or recalculating progress; it cannot replace bundled image assets.

User files live in `~/Library/Application Support/OnTheWay/skins/`, outside the app. Replacing the app does not overwrite them. Built-in definitions come from `builtin/`.

```json
{
  "schemaVersion": 1,
  "id": "my-flow",
  "name": "My Flow",
  "renderer": "flow",
  "colors": ["#3847DC", "#8460FF", "#B37BFF", "#E0BAFF"],
  "trackLight": "#DFDDED",
  "trackDark": "#343145",
  "speed": 1,
  "spacing": 8
}
```

See [schema.json](schema.json). Required fields: `schemaVersion`, `id`, `name`, `renderer`, `colors`.

- `id`: lowercase initial letter; lowercase letters, digits and hyphens only; up to 48 characters. Must not duplicate another or built-in ID.
- `name`: 1–32 characters; no newlines or control characters.
- `colors`: 2–6 `#RRGGBB` values. Classic uses the first. Pac-Man uses character, pellets, and optionally completed-fill colors (otherwise a softened character color). Rhythm/Flow use the palette; DNA uses two strands; ECG uses the first color. Milk Frog uses the first for its track; character colors come from the rendered images. Missing images fall back to Classic.
- `trackLight` / `trackDark`: empty-track colors for light/dark appearance.
- `speed`: decorative animation multiplier, 0.25–2; does not change interpolation or task completion.
- `spacing`: pellet/bar spacing, 4–18 points. Built-in Pac-Man uses 6; Rhythm is capped at 192 bars. Other renderers ignore it.

Files are limited to 16 KiB, with up to 64 JSON files per directory. Unknown fields, malformed colors, unsupported versions/renderers are skipped with a message. JSON cannot run scripts or access external resources. A missing selected Mode falls back to Classic; restoring its file and refreshing can restore the selection. Schema changes require a new version rather than silently redefining v1.

## Add a renderer in source

The interface is in [ProgressSkin.swift](native/ProgressSkin.swift):

```swift
protocol ProgressSkinRendering: AnyObject {
    var layer: CALayer { get }
    var filledExtent: CGFloat { get }
    func render(in bounds: CGRect, state: ProgressSkinState)
    func stopAnimations()
}
```

1. Add a Swift file under `skins/native/`, implementing the protocol or extending `LayerProgressSkin`. The build collects these files automatically.
2. Register a unique key in `ProgressSkinRenderers.factories`.
3. Add the key to the schema's renderer list and write a compatible JSON definition in `builtin/` or the user's folder.
4. Run `npm run test:macos` and `npm run build:macos` at the project root. See the [development guide](../docs/design.en.md).

`state` contains `fraction` (0–1), `active`, `indeterminate`, `reducedMotion`, `dark`, and `advancing` (recent progress change). It never includes titles, conversation text, paths or tool parameters. `bounds` varies with available width; lane heights are normally 14 points, 24 for Pac-Man/DNA/ECG, and 30 for Milk Frog. `ProgressSkinDefinition.laneHeight` also informs task-row minimum sizing.

The fill endpoint must equal `track.minX + track.width * fraction`. Character lanes reserve half a character width at both ends; the character center follows that same endpoint at 0% and 100%. Do not move the character independently or cover labels.

Stop loops when `active == false` or reduced motion is requested. `stopAnimations()` must clear all child animations. Do not create polling/display timers: the app handles progress interpolation, and decoration uses bounded Core Animation layers. Reuse layers and avoid per-frame network/file access, audio, model calls or allocations.

## Assets, verification and resource use

The [native test suite](../native/macos/UITests.swift) and [SkinTests.swift](tests/SkinTests.swift) exercise definitions, storage/fallback, progress continuity, narrow/wide layouts, hidden/waiting states and reduced motion. Generated previews under `.ontheway/` use the real renderers.

Classic, Pac-Man, Rhythm and Flow are native drawings. Milk Frog uses an offline-rendered model: [source](source/README.md), [render tool](tools/render_milkfrog.py), and `assets/milkfrog/`. Reference videos/photos are not bundled. Contributors should include narrow/wide, light/dark and static-mode previews.

Milk Frog shares 25 decoded PNGs: 24 running frames over 0.8 seconds plus an idle frame. Basic RGBA data is about 6.25 MiB, with additional system-layer overhead; the set is not duplicated per task. No Blender or runtime 3D rendering is used. About three seconds without progress changes switches to idle; new progress resumes running. Waiting/paused states idle immediately. A one-shot expiry timer avoids a new polling loop. Changing PNGs requires rebuilding the app.

DNA caches a 32-point projection period and repeats it; ECG translates a fixed 87-point Bézier waveform left at 13 points/second without regenerating peaks. Tasks share geometry at matching heights; caches keep at most three heights. Progress changes the visible clipping region. Hidden/covered/reduced-motion states stop decoration; restoring uses current progress.

`python3 scripts/measure-skin-renderers.py` samples six Classic/DNA/ECG bars across visible, hidden and restored phases into `.ontheway/skin-resource-report.json`. This is a short isolated renderer measurement, not whole-app/GPU/WindowServer usage or proof of multi-day stability. See [performance notes](../docs/performance.en.md).
