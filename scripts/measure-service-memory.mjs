// Offline comparison only: synthetic conversations, no user data or network.
import { mkdtemp, writeFile, appendFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawn } from 'node:child_process';
import assert from 'node:assert/strict';
import { watchCodexDirectory } from '../src/adapters/codex-discovery.mjs';
import { TaskStore } from '../src/core/store.mjs';

const record = (type, payload) => JSON.stringify({ timestamp: new Date().toISOString(), type, payload }) + '\n';
if (process.argv[2] === '--child') {
  const root = process.argv[3], store = new TaskStore();
  const started = performance.now(), cpu = process.cpuUsage();
  let peakRss = 0, ready = false;
  const sample = () => { peakRss = Math.max(peakRss, process.memoryUsage().rss); };
  const timer = setInterval(sample, 20);
  const stop = await watchCodexDirectory({ root }, {
    ingest: e => store.ingest(e), setTitle: (...args) => store.setTitle(...args),
    loading: s => { ready = s.status === 'ready'; },
  });
  try {
    while (!ready && performance.now() - started < 30000) await new Promise(r => setTimeout(r, 25));
    assert.equal(ready, true); assert.equal(store.snapshot().length, 24);
    assert.ok(store.snapshot().every(t => t.status === 'stopped'), 'Historical tasks must be verified as ended');
    const startupMs = performance.now() - started;
    // Several live rounds also check that reducing allocation space cannot lose events.
    for (let round = 0; round < 5; round++) {
      for (let i = 0; i < 24; i++) {
        await appendFile(join(root, `rollout-${i}.jsonl`),
          record('event_msg', { type: 'task_started', turn_id: `live-${round}` }) +
          record('response_item', { type: 'function_call', name: 'read', call_id: `call-${round}` }) +
          record('response_item', { type: 'function_call_output', call_id: `call-${round}`, output: 'synthetic' }));
      }
      assert.equal(await stop.refresh(), true);
      assert.ok(store.snapshot().every(t => t.status === 'running' && t.toolsDone === 1));
      sample();
    }
    const used = process.cpuUsage(cpu), memory = process.memoryUsage();
    console.log(JSON.stringify({ startupMs: Math.round(startupMs), cpuMs: Math.round((used.user + used.system) / 1000),
      peakRssMiB: +(peakRss / 1048576).toFixed(1), rssMiB: +(memory.rss / 1048576).toFixed(1), heapMiB: +(memory.heapUsed / 1048576).toFixed(1) }));
  } finally { clearInterval(timer); await stop(); }
} else {
  const root = await mkdtemp(join(tmpdir(), 'ontheway-memory-'));
  try {
    for (const flags of [[], ['--max-semi-space-size=4']]) {
      for (let i = 0; i < 24; i++) {
        let body = record('session_meta', { id: `synthetic-${i}`, cwd: '/fixture' }) + record('event_msg', { type: 'task_started', turn_id: 'history' });
        for (let row = 0; row < 128; row++) body += record('response_item', { type: 'function_call_output', call_id: `old-${row}`, output: 'x'.repeat(8000) });
        body += record('event_msg', { type: 'task_complete' });
        await writeFile(join(root, `rollout-${i}.jsonl`), body);
      }
      const result = await new Promise((resolve, reject) => {
        const child = spawn(process.execPath, [...flags, process.argv[1], '--child', root], { stdio: ['ignore', 'pipe', 'inherit'] });
        let output = ''; child.stdout.on('data', c => { output += c; });
        child.on('error', reject); child.on('exit', code => code === 0 ? resolve(JSON.parse(output)) : reject(new Error(`Probe exited ${code}`)));
      });
      console.log(JSON.stringify({ mode: flags.length ? 'small-young-generation' : 'default', ...result }));
    }
  } finally { await rm(root, { recursive: true, force: true }); }
}
