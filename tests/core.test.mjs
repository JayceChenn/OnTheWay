import test from 'node:test';
import assert from 'node:assert/strict';
import { TaskStore, STALE_MS } from '../src/core/store.mjs';
import { validateEvent } from '../src/core/events.mjs';

let sequence = 0;
const event = (type, fields = {}) => ({ id: String(++sequence), source: 'codex', sessionId: 's1', at: 1000 + sequence, type, ...fields });
const plan = statuses => statuses.map((status, i) => ({ id: String(i), label: `步骤 ${i}`, status }));

test('unchanged snapshots reuse estimates but events, titles, samples and staleness invalidate them', () => {
  const store = new TaskStore();
  store.ingest(event('tool-end', { at: 100, toolId: 'first' }));
  const first = store.snapshot(100)[0];
  for (let i = 0; i < 10000; i++) assert.equal(store.snapshot(100 + i)[0], first);
  assert.equal(store.snapshotBuilds, 1);
  assert.equal(store.snapshot(100 + STALE_MS)[0], first);
  assert.equal(store.snapshot(101 + STALE_MS)[0].progress.stale, true);
  assert.equal(store.snapshot(100)[0].progress.stale, false);
  store.setTitle('codex', 's1', '新名称');
  assert.equal(store.snapshot(100)[0].title, '新名称');
  store.ingest(event('waiting', { at: 200 }));
  assert.equal(store.snapshot(200)[0].status, 'waiting');
  const waiting = store.snapshot(200)[0];
  store.ingest(event('tool-end', { sessionId: 'sample', at: 201, toolId: 'sample-tool' }));
  store.ingest(event('completed', { sessionId: 'sample', at: 202 }));
  assert.notEqual(store.snapshot(202)[0], waiting, 'New historical work samples must update live estimates');
  store.ingest(event('input', { at: 300 }));
  assert.equal(store.snapshot(300).find(t => t.sessionId === 's1').toolsDone, 0);
  store.clearSource('codex');
  assert.deepEqual(store.snapshot(400), []);
});

test('task order follows round start time, not activity or arrival order', () => {
  const store = new TaskStore();
  store.ingest(event('start', { sessionId: 'later', at: 200 }));
  store.ingest(event('start', { sessionId: 'earlier', at: 100 }));
  const order = () => store.snapshot().map(task => task.sessionId);
  assert.deepEqual(order(), ['earlier', 'later']);
  store.ingest(event('activity', { sessionId: 'later', at: 300 }));
  store.ingest(event('waiting', { sessionId: 'earlier', at: 400 }));
  store.ingest(event('plan', { sessionId: 'later', at: 500, plan: plan(['in_progress']) }));
  assert.deepEqual(order(), ['earlier', 'later']);
  store.ingest(event('input', { sessionId: 'earlier', at: 600 }));
  assert.deepEqual(order(), ['later', 'earlier']);
  store.ingest(event('start', { sessionId: 'a-tie', at: 200 }));
  assert.deepEqual(order(), ['a-tie', 'later', 'earlier']);
});

test('waiting and silence never advance progress; stale is not success', () => {
  const store = new TaskStore();
  store.ingest(event('start'));
  store.ingest(event('plan', { plan: plan(['completed', 'in_progress', 'pending']) }));
  store.ingest(event('waiting'));
  const before = store.snapshot(2000)[0];
  const after = store.snapshot(2000 + STALE_MS)[0];
  assert.equal(before.progress.percent, 42);
  assert.equal(after.progress.percent, 42);
  assert.equal(after.status, 'waiting');
  assert.equal(after.progress.stale, true);
});

test('tool events deduplicate; passive estimates stay explicitly uncertain and below completion', () => {
  const store = new TaskStore();
  store.ingest(event('tool-start', { toolId: 'a', tool: 'Read' }));
  store.ingest(event('tool-start', { toolId: 'b', tool: 'Bash' }));
  const end = event('tool-end', { toolId: 'a' });
  store.ingest(end); store.ingest(end);
  store.ingest(event('tool-end', { toolId: 'a' }));
  assert.equal(store.snapshot()[0].toolsDone, 1);
  assert.deepEqual(store.snapshot()[0].activeTools, ['Bash']);
  for (let i = 0; i < 500; i++) store.ingest(event('tool-end', { toolId: String(i) }));
  assert.ok(store.snapshot()[0].progress.percent <= 95);
  assert.equal(store.snapshot()[0].progress.confidence, 'low');
});

test('reported plan changes immediately update completion percentage', () => {
  const store = new TaskStore();
  store.ingest(event('plan', { plan: plan(['in_progress', 'pending', 'pending', 'pending']) }));
  assert.equal(store.snapshot()[0].progress.percent, 6);
  store.ingest(event('plan', { plan: plan(['completed', 'completed', 'in_progress', 'pending']) }));
  assert.equal(store.snapshot()[0].progress.percent, 56);
  store.ingest(event('plan', { plan: plan(['completed', 'completed', 'completed', 'completed']) }));
  assert.equal(store.snapshot()[0].progress.percent, 99);
  store.ingest(event('completed'));
  assert.equal(store.snapshot()[0].progress.percent, 100);
});

test('session isolation, reset on next turn, and late events do not finish new turns', () => {
  const store = new TaskStore();
  store.ingest(event('start', { turnId: 'a' }));
  store.ingest(event('plan', { turnId: 'a', plan: plan(['completed']) }));
  store.ingest(event('start', { turnId: 'b' }));
  store.ingest(event('completed', { turnId: 'a' }));
  store.ingest(event('failed', { sessionId: 's2' }));
  const s1 = store.snapshot().find(task => task.sessionId === 's1');
  assert.equal(s1.round, 2); assert.equal(s1.status, 'running'); assert.equal(s1.progress.percent, null);
  assert.equal(store.snapshot().find(task => task.sessionId === 's2').status, 'failed');
});

test('Stop is not verified completion, but continuation can resume it', () => {
  const store = new TaskStore();
  store.ingest(event('plan', { plan: plan(['completed', 'completed']) }));
  store.ingest(event('stopped'));
  assert.equal(store.snapshot()[0].progress.percent, 99);
  store.ingest(event('tool-start', { toolId: 'more' }));
  assert.equal(store.snapshot()[0].status, 'running');
  store.ingest(event('completed'));
  store.ingest(event('activity'));
  assert.equal(store.snapshot()[0].status, 'completed');
  assert.equal(store.snapshot()[0].progress.percent, 100);
});

test('scope expansion can lower the estimate and is disclosed', () => {
  const store = new TaskStore();
  store.ingest(event('plan', { plan: plan(['completed']) }));
  store.ingest(event('plan', { plan: plan(['completed', 'pending', 'pending']) }));
  assert.equal(store.snapshot()[0].progress.percent, 33);
  assert.equal(store.snapshot()[0].scopeChanged, true);
});

test('malformed events are rejected and unknown payload fields are discarded', () => {
  assert.throws(() => validateEvent(event('plan', { plan: [null] })));
  assert.throws(() => validateEvent(event('plan', { plan: [{ id: 'a', label: 'x', status: 'completed' }, { id: 'a', label: 'y', status: 'pending' }] })));
  assert.throws(() => validateEvent(event('start', { at: Infinity })));
  assert.throws(() => validateEvent(event('start', { source: 'unknown' })));
  assert.equal(validateEvent(event('start', { prompt: 'private' })).prompt, undefined);
});

test('memory is bounded and old events are ignored', () => {
  const store = new TaskStore({ limit: 2 });
  store.ingest(event('start', { sessionId: 'one' }));
  store.ingest(event('start', { sessionId: 'two' }));
  store.ingest(event('start', { sessionId: 'three' }));
  assert.equal(store.snapshot().length, 2);
  assert.equal(store.ingest(event('failed', { sessionId: 'three', at: 0 })), false);
});

test('long-running turns retain the exact completed-tool count with bounded bookkeeping', () => {
  const store = new TaskStore(); store.ingest(event('start'));
  for (let i = 0; i < 20000; i++) {
    store.ingest(event('tool-start', { toolId: `long-${i}`, tool: 'Read' }));
    store.ingest(event('tool-end', { toolId: `long-${i}` }));
  }
  const state = store.tasks.get('codex:s1');
  assert.equal(state.toolsDone, 20000); assert.equal(state.activeTools.size, 0);
  assert.ok(state.seen.size <= 2000 && state.finishedTools.size <= 2000 && state.history.length <= 12);
  store.ingest(event('stopped'));
  assert.equal(store.snapshot()[0].status, 'stopped');
  assert.equal(store.snapshot()[0].toolsDone, 20000);
});

test('three parallel long turns keep exact counts and bounded histories across 120000 tool events', () => {
  const store = new TaskStore();
  const sessions = ['translation', 'github', 'trading'];
  for (const sessionId of sessions) store.ingest(event('start', { sessionId }));
  for (let i = 0; i < 20000; i++) {
    for (const sessionId of sessions) {
      const toolId = `${sessionId}-${i}`;
      store.ingest(event('tool-start', { sessionId, toolId }));
      store.ingest(event('tool-end', { sessionId, toolId }));
    }
    if (i % 1000 === 0) {
      assert.deepEqual(store.snapshot().map(t => t.sessionId), sessions);
      for (const task of store.tasks.values()) {
        assert.equal(task.toolsDone, i + 1);
        assert.equal(task.activeTools.size, 0);
        assert.ok(task.seen.size <= 2000 && task.finishedTools.size <= 2000 && task.history.length <= 12);
      }
    }
  }
  for (const sessionId of sessions) store.ingest(event('stopped', { sessionId }));
  assert.equal(store.tasks.size, 3);
  assert.ok(store.snapshot().every(t => t.toolsDone === 20000 && t.status === 'stopped'));
});

test('title changes do not reactivate stopped tasks or reset activity timestamps', () => {
  const store = new TaskStore();
  store.ingest(event('start', { title: '旧标题' }));
  store.ingest(event('stopped'));
  const before = store.snapshot()[0];
  store.ingest(event('metadata', { title: '完整任务名称' }));
  const after = store.snapshot()[0];
  assert.equal(after.title, '完整任务名称');
  assert.equal(after.status, 'stopped');
  assert.equal(after.updatedAt, before.updatedAt);
  assert.deepEqual(after.history, before.history);
  store.setTitle('codex', 'missing', '不应生成新任务');
  assert.equal(store.snapshot().length, 1);
});

test('weighted plan uses reported partial completion and updates estimated total when scope grows', () => {
  const store = new TaskStore();
  store.ingest(event('plan', { plan: [
    {id:'a',label:'设计',status:'completed',weight:3},
    {id:'b',label:'实现',status:'in_progress',weight:7,completion:0.2},
  ] }));
  assert.equal(store.snapshot()[0].progress.percent, 44);
  assert.equal(store.snapshot()[0].progress.totalWork, 10);
  assert.equal(store.snapshot()[0].progress.completedWork, 4.4);
  store.ingest(event('plan', { plan: [
    {id:'a',label:'设计',status:'completed',weight:3},
    {id:'b',label:'实现',status:'in_progress',weight:7,completion:0.5},
    {id:'c',label:'新增验收',status:'pending',weight:10},
  ] }));
  assert.equal(store.snapshot()[0].progress.percent, 33);
  assert.equal(store.snapshot()[0].progress.totalWork, 20);
  assert.throws(() => validateEvent(event('plan', {plan:[{id:'a',label:'x',status:'pending',weight:0}]})));
  assert.throws(() => validateEvent(event('plan', {plan:[{id:'a',label:'x',status:'in_progress',completion:1.1}]})));
});

test('new input resets the work estimate and rejects reports for the previous question', () => {
  const store = new TaskStore();
  store.ingest(event('start', {turnId:'same-turn'}));
  store.ingest(event('plan', {inputVersion:1,plan:plan(['completed','in_progress'])}));
  assert.equal(store.snapshot()[0].progress.percent,63);
  store.ingest(event('input', {turnId:'same-turn'}));
  assert.equal(store.snapshot()[0].progress.percent,null);
  assert.equal(store.snapshot()[0].inputVersion,2);
  assert.equal(store.ingest(event('plan', {inputVersion:1,plan:plan(['completed'])})),false);
  store.ingest(event('plan', {inputVersion:2,plan:plan(['in_progress','pending','pending'])}));
  assert.equal(store.snapshot()[0].progress.percent,8);
  store.ingest(event('paused'));
  assert.equal(store.snapshot()[0].status,'paused');
  store.ingest(event('activity'));
  assert.equal(store.snapshot()[0].status,'running');
});
