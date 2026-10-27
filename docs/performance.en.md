<div align="center">

[简体中文](performance.md) · **English**

</div>

# Performance verification

Correct task state and evidence-based estimates take priority over reducing reads, allocation and drawing. Short measurements cannot prove that days of operation are leak-free or promise identical CPU/memory usage across devices.

## Measurement tools

Run these commands from the repository root:

| Command | Scope |
| --- | --- |
| `node scripts/benchmark-startup.mjs 120` | Startup reads with synthetic sessions |
| `node scripts/measure-service-memory.mjs` | Local-service memory |
| `node --expose-gc scripts/stress-long-tasks.mjs` | Data-structure bounds under many events and simulated elapsed time, not actual multi-day operation |
| `python3 scripts/measure-resources.py MAIN_PID BACKEND_PID` | About 15 seconds of read-only sampling of the specified native and service processes |
| `python3 scripts/measure-skin-renderers.py` | Isolated renderer usage across visible, hidden and restored phases |

For process sampling, 100% CPU means one fully occupied core; RSS is reported in MiB. Renderer-only measurements exclude the full app, GPU and WindowServer and must not be presented as total product usage.

## Parallel Codex regression

```sh
node scripts/build-codex-acceptance.mjs
node scripts/test-codex-parallel.mjs
```

Isolated synthetic logs exercise tasks lasting 20, 30 and 45 seconds, including waiting, resuming, completion holds and native task rows. They do not submit work to a real Agent or call models. Generated test apps and reports live in ignored `.ontheway/` and must not be committed.

## Long-running checks

Track update latency, waiting/completion states, stable ordering and memory trends together. Compare dashboard-visible, companion-visible, minimized, covered and restored phases; record task count and Mode. Distinguish stable warmed-up caches from continuing growth. Keep measurement duration, environment, process scope and sampling method with every result.

Historical local reports/screenshots are outside the source tree. New reports are evidence for their tested version and environment, not fixed cross-device resource promises.
