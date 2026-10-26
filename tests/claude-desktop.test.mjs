import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, mkdir, writeFile, appendFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { ClaudeDesktopParser, watchClaudeDesktop } from '../src/adapters/claude-desktop.mjs';
import { TaskStore } from '../src/core/store.mjs';
import { startServer } from '../src/server.mjs';

const cliSessionId = '11111111-1111-1111-1111-111111111111';
const sessionId = 'local_22222222-2222-2222-2222-222222222222';
const time = Date.now() - 10_000;
const meta = { sessionId, cliSessionId, title: '桌面测试任务', cwd: '/test', lastActivityAt: time, latestUserFrameAt: time };
const record = (type, n, fields = {}) => ({ type, sessionId: cliSessionId, entrypoint: 'claude-desktop', isSidechain: false, timestamp: new Date(time + n).toISOString(), ...fields });
const input = n => record('user', n, { message: { role: 'user', content: 'PRIVATE INPUT' } });
const call = n => record('assistant', n, { message: { stop_reason: 'tool_use', content: [{ type: 'tool_use', id: `tool${n}`, name: 'Read', input: { path: 'PRIVATE PATH' } }] } });
const result = n => record('user', n + 1, { message: { content: [{ type: 'tool_result', tool_use_id: `tool${n}`, content: 'PRIVATE RESULT' }] } });
const done = n => record('assistant', n, { message: { stop_reason: 'end_turn', content: [{ type: 'text', text: 'PRIVATE ANSWER' }] } });
const lines = rows => rows.map(x => JSON.stringify(x)).join('\n') + '\n';
async function eventually(check) {
  for (let i = 0; i < 100; i++) { if (await check()) return; await new Promise(resolve => setTimeout(resolve, 20)); }
  assert.fail('Observer did not reach the expected state');
}
async function fixture(t, records = []) {
  const dir = await mkdtemp(join(tmpdir(), 'ontheway-claude-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const root = join(dir, 'sessions'), projects = join(dir, 'projects');
  await mkdir(join(root, 'org', 'account'), { recursive: true });
  await mkdir(join(projects, '-test'), { recursive: true });
  const metadata = join(root, 'org', 'account', `${sessionId}.json`);
  const transcript = join(projects, '-test', `${cliSessionId}.jsonl`);
  await writeFile(metadata, JSON.stringify(meta));
  await writeFile(transcript, lines(records));
  return { dir, root, projects, metadata, transcript, interval: 20 };
}

test('desktop parser filters terminal/sidechain data and keeps no message or tool content', () => {
  const parser = new ClaudeDesktopParser(meta), store = new TaskStore();
  assert.deepEqual(parser.parse({ ...input(0), entrypoint: 'cli' }, 0), []);
  assert.deepEqual(parser.parse({ ...input(0), isSidechain: true }, 0), []);
  assert.deepEqual(parser.parse({ ...input(0), sessionId: 'other' }, 0), []);
  const events = [input(0), call(1), result(1)].flatMap((r, i) => parser.parse(r, i));
  events.forEach(e => store.ingest(e));
  assert.equal(store.snapshot()[0].toolsDone, 1);
  assert.ok(store.snapshot()[0].progress.percent > 0);
  assert.doesNotMatch(JSON.stringify(events), /PRIVATE/);
  assert.equal(store.snapshot()[0].inputVersion, 1, 'Tool results must not start a new question');
  parser.parse(done(4), 4).forEach(e => store.ingest(e));
  assert.equal(store.snapshot()[0].status, 'stopped');
  parser.parse(input(5), 5).forEach(e => store.ingest(e));
  assert.equal(store.snapshot()[0].toolsDone, 0);
  assert.equal(store.snapshot()[0].inputVersion, 2);
});

test('waiting, anonymous plans, failure and stop hooks retain their distinct meanings', () => {
  const parser = new ClaudeDesktopParser(meta);
  parser.parse(input(0), 0);
  const waiting = parser.parse(record('assistant', 1, { message: { content: [{ type: 'tool_use', id: 'ask', name: 'AskUserQuestion', input: { questions: ['PRIVATE'] } }] } }), 1);
  assert.equal(waiting.at(-1).type, 'waiting');
  const plan = parser.parse(record('assistant', 2, { message: { content: [{ type: 'tool_use', id: 'todo', name: 'TodoWrite', input: { todos: [{ content: 'PRIVATE', status: 'completed' }] } }] } }), 2);
  assert.deepEqual(plan.at(-1).plan, [{ id: '0', label: '步骤 1', status: 'completed' }]);
  assert.doesNotMatch(JSON.stringify(plan), /PRIVATE/);
  assert.equal(parser.parse(record('assistant', 3, { isApiErrorMessage: true, message: { content: [{ type: 'text', text: 'PRIVATE' }], stop_reason: 'end_turn' } }), 3).at(-1).type, 'failed');
  assert.equal(parser.parse(record('system', 4, { subtype: 'stop_hook_summary' }), 4).at(-1).type, 'stopped');
  assert.deepEqual(parser.parse(record('system', 5, { subtype: 'stop_hook_summary', preventedContinuation: true }), 5), []);
});

test('watcher loads only desktop-indexed sessions and follows new rounds, partial lines, waiting and archive', async t => {
  const f = await fixture(t, [input(0), call(1), result(1), done(4)]), store = new TaskStore();
  const readiness = []; store.loading = state => readiness.push(state);
  const stop = await watchClaudeDesktop(f, store); t.after(stop);
  assert.equal(readiness.at(-1).status, 'ready');
  assert.equal(readiness.at(-1).progress, 1);
  assert.equal(store.snapshot().length, 1);
  assert.equal(store.snapshot()[0].status, 'stopped', 'Historical completed task must not be running');
  await writeFile(join(f.projects, '-test', '33333333-3333-3333-3333-333333333333.jsonl'), lines([input(5)]));
  const next = lines([input(5), call(6), result(6)]);
  await appendFile(f.transcript, next.slice(0, next.length - 4));
  await eventually(() => store.snapshot()[0]?.inputVersion === 2);
  assert.equal(store.snapshot()[0].toolsDone, 0);
  await appendFile(f.transcript, next.slice(-4));
  await eventually(() => store.snapshot()[0]?.toolsDone === 1);
  assert.equal(store.snapshot().length, 1);
  await writeFile(f.metadata, JSON.stringify({ ...meta, lastActivityAt: time + 8, interruptedAwaitingPerson: true }));
  await eventually(() => store.snapshot()[0]?.status === 'waiting');
  await appendFile(f.transcript, lines([done(9)]));
  await writeFile(f.metadata, JSON.stringify({ ...meta, lastActivityAt: time + 10, interruptedAwaitingPerson: false }));
  await eventually(() => store.snapshot()[0]?.status === 'stopped');
  await writeFile(f.metadata, JSON.stringify({ ...meta, isArchived: true }));
  await eventually(() => store.snapshot()[0]?.status === 'closed');
  assert.doesNotMatch(JSON.stringify(store.snapshot()), /PRIVATE/);
});

test('desktop observation requires sharing consent and revocation clears and stops it', async t => {
  const f = await fixture(t, [input(0), call(1), result(1)]);
  const path = join(f.dir, 'connection.json'), sharing = join(f.dir, 'sharing.json');
  const app = await startServer({ port: 0, path, claude: f }); t.after(() => app.close());
  assert.deepEqual(app.store.snapshot(), []);
  await writeFile(sharing, JSON.stringify({ version: 1, sources: ['claude'], decided: true }));
  await app.reloadSharing();
  assert.equal(app.store.snapshot()[0].title, meta.title);
  await writeFile(sharing, JSON.stringify({ version: 1, sources: [], decided: true }));
  await app.reloadSharing();
  await appendFile(f.transcript, lines([input(5)]));
  assert.deepEqual(app.store.snapshot(), []);
});

test('truncated/replaced transcript resets its cursor without losing the new input to duplicate offsets', async t => {
  const f = await fixture(t, [input(0), call(1), result(1), done(4)]), store = new TaskStore();
  const stop = await watchClaudeDesktop(f, store); t.after(stop);
  await writeFile(f.transcript, lines([input(20)]));
  await eventually(() => store.snapshot()[0]?.status === 'running');
  assert.equal(store.snapshot()[0].toolsDone, 0);
  assert.equal(store.snapshot()[0].inputVersion, 2);
});
