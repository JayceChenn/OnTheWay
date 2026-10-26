// Synthetic records only; never reads personal conversations or invokes a model.
import { mkdtemp, open, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { performance } from 'node:perf_hooks';
import { watchCodexSession } from '../src/adapters/codex-session.mjs';
import { TaskStore } from '../src/core/store.mjs';

const megabytes = Number(process.argv[2] ?? 120);
if (!Number.isInteger(megabytes) || megabytes < 4 || megabytes > 256) throw new Error('Use 4–256 MB');
const directory = await mkdtemp(join(tmpdir(), 'ontheway-benchmark-'));
let stop;
try {
  const path = join(directory, 'rollout-benchmark.jsonl');
  const file = await open(path, 'w');
  const at = new Date().toISOString();
  const row = (type, payload) => JSON.stringify({ timestamp: at, type, payload }) + '\n';
  try {
    await file.write(row('session_meta', { id: 'benchmark', source: 'vscode' }));
    await file.write(row('event_msg', { type: 'task_started', turn_id: 'old' }));
    const padding = Buffer.from(row('response_item', { type: 'reasoning', summary: 'x'.repeat(999_900) }));
    for (let n = 0; n < megabytes; n++) await file.write(padding);
    await file.write(row('event_msg', { type: 'task_complete', turn_id: 'old' }));
  } finally { await file.close(); }
  const store = new TaskStore();
  let ready = false, earlyActive = false;
  const start = performance.now(), cpu = process.cpuUsage();
  let peakRSS = process.memoryUsage().rss;
  stop = await watchCodexSession(path, store, { onProgress: state => { ready = state.status === 'ready'; } });
  while (!ready) {
    if (performance.now() - start > 120_000) throw new Error('Startup timeout');
    if (store.snapshot().some(t => t.status === 'running')) earlyActive = true;
    peakRSS = Math.max(peakRSS, process.memoryUsage().rss);
    await new Promise(resolve => setTimeout(resolve, 10));
  }
  const elapsed = performance.now() - start, used = process.cpuUsage(cpu);
  if (earlyActive || store.snapshot()[0]?.status !== 'stopped') throw new Error('Historical running state escaped verification');
  console.log(JSON.stringify({ fixtureMB: megabytes, elapsedMs: Math.round(elapsed), cpuMs: Math.round((used.user + used.system) / 1000),
    peakSampledRSSMiB: Math.round(peakRSS / 1048576), finalStatus: store.snapshot()[0].status, earlyActive }, null, 2));
} finally { await stop?.(); await rm(directory, { recursive: true, force: true }); }
