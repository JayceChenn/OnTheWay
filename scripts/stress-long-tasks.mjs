// Offline diagnostic only. Simulated time is not a substitute for a multi-day soak.
// --expose-gc measures retained JS memory; production never forces GC.
import assert from 'node:assert/strict';
import { TaskStore, estimate } from '../src/core/store.mjs';

if (!global.gc) throw new Error('Run with node --expose-gc scripts/stress-long-tasks.mjs');
const store = new TaskStore();
const names = ['翻译课件', 'GitHub开源项目分析', '自动化交易策略终端构建'];
const expected = [0, 0, 0];
const start = Date.now() - 10 * 86400000;
let sequence = 0, now = start;
const emit = (index, type, fields = {}) => store.ingest({ id: String(++sequence), source: 'codex', sessionId: String(index), at: now, type, ...fields });
names.forEach((title, index) => emit(index, 'start', { title }));
const samples = [];
const cpuStart = process.cpuUsage(), wallStart = performance.now();
for (let day = 0; day < 10; day++) {
  for (let step = 0; step < 10000; step++) {
    const index = step % 3;
    now = start + day * 86400000 + step * 8640;
    const toolId = `${day}:${step}`;
    emit(index, 'tool-start', { toolId, tool: 'Read' });
    emit(index, 'tool-end', { toolId }); expected[index]++;
    if (step % 997 === 0) emit(index, 'waiting');
    const snapshot = store.snapshot(now);
    snapshot.forEach(task => {
      assert.equal(task.toolsDone, expected[Number(task.sessionId)]);
      assert.deepEqual(task.progress, estimate(store.tasks.get(task.key), now, store.workSamples.get('codex')));
    });
    const builds = store.snapshotBuilds;
    for (let poll = 0; poll < 5; poll++) store.snapshot(now);
    assert.equal(store.snapshotBuilds, builds, 'Unchanged polls cannot rebuild estimates');
  }
  for (const task of store.tasks.values()) {
    assert.ok(task.seen.size <= 2000 && task.finishedTools.size <= 2000 && task.history.length <= 12);
    assert.equal(task.activeTools.size, 0);
  }
  global.gc();
  const memory = process.memoryUsage();
  samples.push({ simulatedDay: day + 1, heapMiB: +(memory.heapUsed / 1048576).toFixed(2), rssMiB: +(memory.rss / 1048576).toFixed(2) });
}
const retained = samples.slice(2).map(s => s.heapMiB);
assert.ok(Math.max(...retained) - Math.min(...retained) < 8, 'Retained heap must plateau after warm-up');
names.forEach((_, index) => emit(index, 'completed'));
assert.ok(store.snapshot(now).every(t => t.progress.percent === 100));
store.clearSource('codex');
assert.equal(store.snapshot(now).length, 0);
const cpu = process.cpuUsage(cpuStart);
console.log(JSON.stringify({ events: sequence, simulatedDays: 10, actualSeconds: +((performance.now() - wallStart) / 1000).toFixed(2), cpuSeconds: +((cpu.user + cpu.system) / 1e6).toFixed(2), samples, retainedHeapSpreadMiB: +(Math.max(...retained) - Math.min(...retained)).toFixed(2) }, null, 2));
