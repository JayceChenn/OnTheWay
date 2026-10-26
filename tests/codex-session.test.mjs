import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, writeFile, appendFile, rm } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { CodexSessionParser, watchCodexSession } from '../src/adapters/codex-session.mjs';
import { TaskStore } from '../src/core/store.mjs';

const record = (type, payload) => ({ type, timestamp: '2026-10-23T10:00:00Z', payload });
const meta = record('session_meta', { id: 'current-session', cwd: '/private/OnTheWay', base_instructions: 'SECRET' });
test('async questions stay waiting until the UI reply; confirmation retains progress', () => {
  const parser = new CodexSessionParser();
  const store = new TaskStore();
  let offset = 0;
  const ingest = (type, payload) => { for (const event of parser.parse(record(type, payload), offset++)) store.ingest(event); };
  parser.parse(meta, offset++);
  ingest('event_msg', { type: 'task_started', turn_id: 'turn' });
  ingest('response_item', { type: 'function_call', name: 'exec', call_id: 'work' });
  ingest('response_item', { type: 'function_call_output', call_id: 'work', output: 'SECRET' });
  const before = store.snapshot()[0];
  ingest('response_item', { type: 'function_call', name: 'request_user_input_async', call_id: 'question' });
  for (const payload of [
    { type: 'function_call_output', call_id: 'question', output: '{"accepted":true}' },
    { type: 'message', role: 'assistant', phase: 'commentary' },
    { type: 'function_call', name: 'sleep', call_id: 'wait' },
    { type: 'function_call_output', call_id: 'wait' },
    { type: 'message', role: 'assistant', phase: 'final' },
  ]) {
    ingest('response_item', payload);
    assert.equal(store.snapshot()[0].status, 'waiting');
    assert.equal(store.snapshot()[0].toolsDone, before.toolsDone);
  }
  ingest('response_item', { type: 'message', role: 'user', content: [{ type: 'input_text', text: '<send_user_message_question_reply>\n' + JSON.stringify([{ questionItemId: JSON.stringify(['request_user_input_async', 'question', 0]), answer: 'SECRET' }]) + '\n</send_user_message_question_reply>' }] });
  const after = store.snapshot()[0];
  assert.equal(after.status, 'running');
  assert.equal(after.toolsDone, before.toolsDone);
  assert.equal(after.inputVersion, before.inputVersion);
  assert.equal(after.startedAt, before.startedAt);
  assert.ok(!JSON.stringify(after).includes('SECRET'));
  ingest('response_item', { type: 'message', role: 'user', content: [{ type: 'input_text', text: 'New task' }] });
  assert.equal(store.snapshot()[0].toolsDone, 0);
  assert.equal(store.snapshot()[0].inputVersion, before.inputVersion + 1);
});
test('internal subagent records never become standalone user tasks; ordinary forks remain visible', () => {
  const parser = new CodexSessionParser();
  parser.parse(record('session_meta', { id: 'review', source: { subagent: { other: 'guardian' } } }), 0);
  assert.deepEqual(parser.parse(record('event_msg', { type: 'task_started', turn_id: 'review-turn' }), 10), []);
  assert.deepEqual(parser.parse(record('response_item', { type: 'function_call', name: 'exec', call_id: 'c' }), 20), []);
  parser.parse(record('session_meta', { id: 'fork', source: 'vscode', parent_thread_id: 'parent' }), 0);
  assert.equal(parser.parse(record('event_msg', { type: 'task_started', turn_id: 'fork-turn' }), 30)[0].sessionId, 'fork');
});
test('local session parser observes task lifecycle without copying private contents', () => {
  const parser = new CodexSessionParser();
  assert.deepEqual(parser.parse(meta, 0), []);
  const start = parser.parse(record('event_msg', { type: 'task_started', turn_id: 'turn-1' }), 10)[0];
  assert.equal(start.title, 'OnTheWay · 当前任务');
  assert.equal(start.turnId, 'turn-1');
  const call = parser.parse(record('response_item', { type: 'function_call', name: 'exec_command', call_id: 'call-1', arguments: 'SECRET' }), 20)[0];
  assert.equal(call.type, 'tool-start');
  const output = parser.parse(record('response_item', { type: 'function_call_output', call_id: 'call-1', output: 'SECRET' }), 30)[0];
  assert.equal(output.tool, 'exec_command');
  assert.ok(!JSON.stringify([start, call, output]).includes('SECRET'));
  assert.deepEqual(parser.parse(record('response_item', { type: 'reasoning', summary: 'SECRET' }), 35), []);
  assert.equal(parser.parse(record('event_msg', { type: 'item_completed', item: { type: 'AgentMessage', phase: 'final', content: 'SECRET' } }), 40)[0].type, 'stopped');
});

test('selected session watcher follows appended records and buffers incomplete lines', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'ontheway-rollout-'));
  const path = join(dir, 'selected.jsonl');
  const start = record('event_msg', { type: 'task_started', turn_id: 'turn' });
  await writeFile(path, `${JSON.stringify(meta)}\n${JSON.stringify(start)}\n`);
  const store = new TaskStore();
  const stop = await watchCodexSession(path, store, { interval: 10 });
  try {
    assert.equal(store.snapshot()[0].status, 'running');
    const line = JSON.stringify(record('event_msg', { type: 'turn_aborted', turn_id: 'turn' }));
    await appendFile(path, line.slice(0, 20));
    await new Promise(resolve => setTimeout(resolve, 30));
    assert.equal(store.snapshot()[0].status, 'running');
    await appendFile(path, line.slice(20) + '\n');
    await new Promise((resolve, reject) => {
      const deadline = setTimeout(() => { clearInterval(timer); reject(new Error('Watcher did not observe appended event')); }, 1000);
      const timer = setInterval(() => { if (store.snapshot()[0].status === 'interrupted') { clearTimeout(deadline); clearInterval(timer); resolve(); } }, 10);
    });
  } finally { await stop(); await rm(dir, { recursive: true, force: true }); }
});

test('startup buffers a multi-chunk historical turn until its final record, then follows live input', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'ontheway-bootstrap-'));
  const path = join(dir, 'large.jsonl');
  const lines = [meta, record('event_msg', { type: 'task_started', turn_id: 'old' })];
  const padding = record('response_item', { type: 'reasoning', summary: 'x'.repeat(500_000) });
  lines.push(padding, padding, padding, padding, padding);
  const end = JSON.stringify(record('event_msg', { type: 'task_complete' }));
  await writeFile(path, lines.map(JSON.stringify).join('\n') + '\n' + end.slice(0, -2));
  const store = new TaskStore();
  const states = [];
  const stop = await watchCodexSession(path, store, { interval: 10, onProgress: s => states.push(s) });
  try {
    assert.equal(store.snapshot().length, 0, 'The first read block must not expose the old running state');
    await new Promise(resolve => setTimeout(resolve, 60));
    assert.equal(store.snapshot().length, 0, 'An incomplete final row remains unverified');
    assert.equal(states.at(-1).status, 'loading');
    await appendFile(path, end.slice(-2) + '\n');
    const until = async condition => {
      const deadline = Date.now() + 2000;
      while (!condition()) {
        if (Date.now() > deadline) throw new Error('Bootstrap did not finish');
        await new Promise(resolve => setTimeout(resolve, 10));
      }
    };
    await until(() => states.at(-1).status === 'ready');
    assert.equal(store.snapshot()[0].status, 'stopped');
    await appendFile(path, JSON.stringify(record('event_msg', { type: 'task_started', turn_id: 'new' })) + '\n');
    await until(() => store.snapshot()[0]?.status === 'running');
    assert.equal(store.snapshot()[0].turnId, 'new');
  } finally { await stop(); await rm(dir, { recursive: true, force: true }); }
});

test('backlog catches up without live-poll delays and includes a stop appended during startup', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'ontheway-catchup-'));
  const path = join(dir, 'large.jsonl');
  const padding = record('response_item', { type: 'reasoning', summary: 'x'.repeat(500_000) });
  const lines = [meta, record('event_msg', { type: 'task_started', turn_id: 'old' }), ...Array(16).fill(padding)];
  await writeFile(path, lines.map(JSON.stringify).join('\n') + '\n');
  const store = new TaskStore(), states = [];
  const started = Date.now();
  const stop = await watchCodexSession(path, store, { interval: 4000, onProgress: state => states.push(state) });
  try {
    assert.equal(store.snapshot().length, 0);
    // The reader already captured an earlier file size; this stop must still be read.
    await appendFile(path, JSON.stringify(record('event_msg', { type: 'task_complete', turn_id: 'old' })) + '\n');
    while (states.at(-1)?.status !== 'ready') {
      assert.equal(store.snapshot().length, 0, 'No intermediate historical activity may escape');
      assert.ok(Date.now() - started < 2000, 'Backlog must not wait for the 4s live poll');
      await new Promise(resolve => setTimeout(resolve, 10));
    }
    assert.equal(store.snapshot()[0].status, 'stopped');
    await stop();
    const count = states.length;
    await appendFile(path, JSON.stringify(record('event_msg', { type: 'task_started', turn_id: 'new' })) + '\n');
    await new Promise(resolve => setTimeout(resolve, 60));
    assert.equal(states.length, count, 'Stopping must cancel catch-up and live timers');
  } finally { await stop(); await rm(dir, { recursive: true, force: true }); }
});

test('an incomplete tail remains hidden and returns to low-frequency polling', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'ontheway-partial-'));
  const path = join(dir, 'partial.jsonl');
  const padding = record('response_item', { type: 'reasoning', summary: 'x'.repeat(500_000) });
  await writeFile(path, [meta, record('event_msg', { type: 'task_started' }), ...Array(6).fill(padding)].map(JSON.stringify).join('\n') + '\n{"type":');
  const store = new TaskStore(), states = [];
  const stop = await watchCodexSession(path, store, { interval: 2000, onProgress: state => states.push(state) });
  try {
    await new Promise(resolve => setTimeout(resolve, 200));
    assert.equal(store.snapshot().length, 0);
    assert.equal(states.at(-1).status, 'loading');
    const count = states.length;
    await new Promise(resolve => setTimeout(resolve, 150));
    assert.equal(states.length, count, 'A partial tail must not keep the fast catch-up timer spinning');
  } finally { await stop(); await rm(dir, { recursive: true, force: true }); }
});

test('shared read buffers never mix incomplete records from different conversations', async () => {
  const dir = await mkdtemp(join(tmpdir(), 'ontheway-buffer-isolation-'));
  const store = new TaskStore(), stops = [], tails = [];
  try {
    for (const id of ['first', 'second']) {
      const path = join(dir, id + '.jsonl');
      const end = JSON.stringify(record('event_msg', { type: 'task_complete', turn_id: id, padding: id.repeat(1000) })) + '\n';
      await writeFile(path, [record('session_meta', { id }), record('event_msg', { type: 'task_started', turn_id: id })].map(JSON.stringify).join('\n') + '\n' + end.slice(0, -20));
      stops.push(await watchCodexSession(path, store, { interval: 5000 }));
      tails.push([path, end.slice(-20)]);
    }
    assert.equal(store.snapshot().length, 0);
    for (const [path, tail] of tails) await appendFile(path, tail);
    assert.deepEqual(await Promise.all(stops.map(stop => stop.refresh())), [true, true]);
    assert.deepEqual(store.snapshot().map(t => [t.sessionId, t.status]).sort(), [['first', 'stopped'], ['second', 'stopped']]);
  } finally { await Promise.all(stops.map(stop => stop())); await rm(dir, { recursive: true, force: true }); }
});
