import test from 'node:test';
import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { observeFiles, withReadBudget } from '../src/adapters/observe-files.mjs';

test('concurrent platforms share a bounded read budget, including after read failures', async () => {
  let active = 0, peak = 0;
  const results = await Promise.allSettled(Array.from({ length: 20 }, (_, index) => withReadBudget(async buffer => {
    assert.equal(buffer.length, 512_000, 'Readers reuse small bounded blocks, not one multi-megabyte block per task');
    peak = Math.max(peak, ++active);
    await new Promise(r => setTimeout(r, 2));
    active--;
    if (index === 3) throw new Error('read failure');
    return index;
  })));
  assert.equal(peak, 2); assert.equal(active, 0);
  assert.equal(results.filter(r => r.status === 'fulfilled').length, 19);
  assert.equal(await withReadBudget(async () => 'recovered'), 'recovered');
});

test('quiet observers do no extra reads; notifications coalesce and refresh reconciles missed events', async () => {
  let notify, reads = 0, concurrent = 0, peak = 0, ready = true, closed = 0;
  const observer = await observeFiles({ paths: ['fixture'], interval: 10000,
    watchFactory: (_, __, callback) => { notify = callback; const watcher = new EventEmitter(); watcher.close = () => { closed++; }; return watcher; },
    scan: async () => { reads++; peak = Math.max(peak, ++concurrent); await new Promise(r => setTimeout(r, 5)); concurrent--; }, settled: () => ready });
  try {
    await new Promise(r => setTimeout(r, 100));
    assert.equal(reads, 1, 'No constant rereading while the file is unchanged');
    for (let i = 0; i < 100; i++) notify('change', 'fixture');
    await new Promise(r => setTimeout(r, 350));
    assert.equal(reads, 2, 'A burst should require one read');
    ready = false;
    assert.equal(await observer.refresh(), false, 'A partial tail cannot be reported as fresh');
    ready = true;
    assert.equal(await observer.refresh(), true, 'Explicit restore checks even without a file notification');
    assert.equal(peak, 1, 'File reads must never overlap');
    await observer();
    const stopped = reads; notify('change', 'fixture');
    await new Promise(r => setTimeout(r, 50));
    assert.equal(reads, stopped); assert.equal(closed, 1);
  } finally { await observer(); }
});

test('unavailable notifications retain bounded periodic reconciliation and cancel cleanly', async () => {
  let reads = 0;
  const observer = await observeFiles({ paths: ['missing'], interval: 30,
    watchFactory: () => { throw new Error('unsupported'); }, scan: async () => { reads++; } });
  await new Promise(r => setTimeout(r, 85));
  assert.ok(reads >= 2 && reads <= 4);
  await observer(); const stopped = reads;
  await new Promise(r => setTimeout(r, 50)); assert.equal(reads, stopped);
});
