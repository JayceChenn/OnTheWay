import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, mkdir, writeFile, appendFile, rm, rename } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { zstdCompressSync } from 'node:zlib';
import { DeepSeekDesktopParser, watchDeepSeekDesktop } from '../src/adapters/deepseek-desktop.mjs';
import { TaskStore } from '../src/core/store.mjs';
import { startServer } from '../src/server.mjs';

const id = 'session-11111111-1111-4111-8111-111111111111';
const baseTime = Date.now() - 10000;
const header = (extra = {}) => ({ type: 'session', version: 4, id, createdAt: baseTime, ...extra });
const event = (seq, type, data = {}) => ({ seq, type, data, time: baseTime + seq });
const frame = rows => zstdCompressSync(Buffer.from(rows.map(row => JSON.stringify(row) + '\n').join('')));
async function until(check) {
  for (let n = 0; n < 200; n++) { if (check()) return; await new Promise(r => setTimeout(r, 10)); }
  assert.fail('Expected task state was not observed');
}
async function fixture(t, rows) {
  const root = await mkdtemp(join(tmpdir(), 'otw-dsh-'));
  const folder = join(root, 'workspace', id); await mkdir(folder, { recursive: true });
  const path = join(folder, 'session.v4.jsonl.zstd');
  await writeFile(path, Buffer.concat(rows.map(row => frame([row]))));
  t.after(() => rm(root, { recursive: true, force: true }));
  return { root, path, folder };
}

test('v4 fields, title, tools, plans and overlapping waits are normalized without message text', () => {
  const parser = new DeepSeekDesktopParser(id), store = new TaskStore();
  const ingest = row => parser.parse(row).forEach(e => store.ingest(e));
  ingest(header()); ingest(event(1, 'session/title', { title: 'DSH 测试' })); ingest(event(2, 'turn/start', { turn: 1 }));
  ingest(event(3, 'tool/call', { name: 'read_file', callId: 'c', arguments: 'PRIVATE' }));
  ingest(event(4, 'tool/result', { message: { toolCallId: 'c', content: 'PRIVATE' } }));
  assert.equal(store.snapshot()[0].toolsDone, 1);
  ingest(event(5, 'todo/write', { todos: [{ content: 'PRIVATE', status: 'completed' }, { content: 'PRIVATE', status: 'pending' }] }));
  assert.equal(store.snapshot()[0].progress.percent, 50);
  ingest(event(6, 'tool/call', { name: 'ask_user_question', callId: 'q' }));
  ingest(event(7, 'approval/asked', { id: 'a' }));
  ingest(event(8, 'approval/decided', { id: 'a' }));
  assert.equal(store.snapshot()[0].status, 'waiting');
  ingest(event(9, 'tool/result', { message: { toolCallId: 'q' } }));
  assert.equal(store.snapshot()[0].status, 'running');
  assert.equal(store.snapshot()[0].title, 'DSH 测试');
  assert.ok(!JSON.stringify(store.snapshot()).includes('PRIVATE'));
  ingest(event(10, 'turn/end', { turn: 1, reason: { kind: 'completed' } }));
  assert.equal(store.snapshot()[0].status, 'stopped');
  ingest(event(11, 'turn/start', { turn: 2 }));
  assert.equal(store.snapshot()[0].round, 2);
  assert.equal(store.snapshot()[0].toolsDone, 0);
});

test('subagents, inherited parent history, invalid timestamps and unsupported headers are excluded', () => {
  for (const extra of [{ origin: 'subagent' }, { version: 5 }, { id: 'wrong' }]) {
    const parser = new DeepSeekDesktopParser(id); parser.parse(header(extra));
    assert.deepEqual(parser.parse(event(1, 'turn/start')), []);
  }
  const parser = new DeepSeekDesktopParser(id); parser.parse(header({ parentSession: 'parent', inheritedEventCount: 5 }));
  assert.deepEqual(parser.parse(event(1, 'turn/start')), []);
  assert.deepEqual(parser.parse({ ...event(6, 'turn/start'), time: Date.now() + 120000 }), []);
  assert.equal(parser.parse(event(6, 'turn/start'))[0].type, 'start');
  assert.deepEqual(parser.parse(event(6, 'turn/start')), []);
});

test('blocked turns remain paused, or waiting when an explicit question is outstanding', () => {
  const parser = new DeepSeekDesktopParser(id), store = new TaskStore();
  const ingest = row => parser.parse(row).forEach(e => store.ingest(e));
  ingest(header()); ingest(event(1, 'turn/start'));
  ingest(event(2, 'turn/end', { reason: { kind: 'blocked' } }));
  assert.equal(store.snapshot()[0].status, 'paused');
  ingest(event(3, 'turn/start'));
  ingest(event(4, 'tool/call', { name: 'ask_user_question', callId: 'q' }));
  ingest(event(5, 'turn/end', { reason: { kind: 'blocked' } }));
  assert.equal(store.snapshot()[0].status, 'waiting');
});

test('concatenated compressed frames resume, partial appends retry, deletion closes and no events arrive after stop', async t => {
  const f = await fixture(t, [header(), event(1, 'turn/start', { turn: 1 }), event(2, 'turn/end', { reason: { kind: 'completed' } })]);
  const store = new TaskStore();
  const readiness = []; store.loading = state => readiness.push(state);
  const stop = await watchDeepSeekDesktop({ root: f.root, interval: 10, readBytes: 35 }, store); t.after(stop);
  assert.equal(store.snapshot().length, 0, 'Do not expose history until the complete tail has replayed');
  assert.equal(readiness.at(-1).status, 'loading');
  await until(() => store.snapshot()[0]?.status === 'stopped');
  assert.equal(readiness.at(-1).status, 'ready');
  assert.equal(readiness.at(-1).progress, 1);
  const next = frame([event(3, 'turn/start', { turn: 2 }), event(4, 'tool/call', { name: 'read_file', callId: 'c' })]);
  await appendFile(f.path, next.subarray(0, next.length - 4));
  await new Promise(r => setTimeout(r, 60)); assert.equal(store.snapshot()[0].status, 'stopped');
  await appendFile(f.path, next.subarray(next.length - 4));
  await until(() => store.snapshot()[0]?.status === 'running');
  await appendFile(f.path, frame([event(5, 'tool/result', { message: { toolCallId: 'c' } })]));
  await until(() => store.snapshot()[0]?.toolsDone === 1);
  await rm(f.folder, { recursive: true }); await until(() => store.snapshot()[0]?.status === 'closed');
  await stop(); await mkdir(f.folder); await writeFile(f.path, frame([header(), event(20, 'turn/start')]));
  await new Promise(r => setTimeout(r, 40)); assert.equal(store.snapshot()[0].status, 'closed');
});

test('multiple sessions and replacement replay independently, including plaintext logs', async t => {
  const f = await fixture(t, [header(), event(1, 'turn/start')]);
  const second = 'session-22222222-2222-4222-8222-222222222222';
  const folder = join(f.root, 'workspace', second); await mkdir(folder);
  await writeFile(join(folder, 'session.v4.jsonl'), [header({ id: second }), event(2, 'turn/start'), event(3, 'approval/asked', { id: 'approval' })].map(r => JSON.stringify(r) + '\n').join(''));
  const store = new TaskStore(); const stop = await watchDeepSeekDesktop({ root: f.root, interval: 10 }, store); t.after(stop);
  assert.equal(store.snapshot().length, 2);
  assert.equal(store.snapshot().find(t => t.sessionId === second).status, 'waiting');
  await writeFile(f.path + '.replacement', frame([header(), event(8, 'turn/start'), event(9, 'turn/end', { reason: { kind: 'completed' } })]));
  await rename(f.path + '.replacement', f.path);
  await until(() => store.snapshot().find(t => t.sessionId === id)?.status === 'stopped');
  assert.equal(store.snapshot().find(t => t.sessionId === second).status, 'waiting');
});

test('server discovers DSH only after consent and stops on revocation', async t => {
  const f = await fixture(t, [header(), event(1, 'turn/start')]);
  const app = await startServer({ port: 0, path: join(f.root, 'connection.json'), deepseek: { root: f.root, interval: 10 } }); t.after(() => app.close());
  assert.equal(app.store.snapshot().length, 0);
  const sharing = join(f.root, 'sharing.json');
  await writeFile(sharing, JSON.stringify({ version: 1, decided: true, sources: ['deepseek'] })); await app.reloadSharing();
  assert.equal(app.store.snapshot()[0].source, 'deepseek');
  await writeFile(sharing, JSON.stringify({ version: 1, decided: true, sources: [] })); await app.reloadSharing();
  assert.equal(app.store.snapshot().length, 0);
  await appendFile(f.path, frame([event(2, 'turn/start')]));
  await new Promise(r => setTimeout(r, 40)); assert.equal(app.store.snapshot().length, 0);
});
