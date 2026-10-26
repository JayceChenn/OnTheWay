import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, writeFile, appendFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { request } from 'node:http';
import { createApp, startServer } from '../src/server.mjs';
import { sendEvents, readConnection } from '../src/connection.mjs';
import { apply } from '../integrations/deepseek/index.mjs';

async function fixture(t) {
  const app = createApp({ isAllowed: () => true });
  await new Promise(resolve => app.server.listen(0, '127.0.0.1', resolve));
  t.after(() => app.close());
  return { ...app, url: `http://127.0.0.1:${app.server.address().port}` };
}

test('restore reads the latest stop directly and hides an incomplete new turn', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'ontheway-restore-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  await writeFile(join(dir, 'sharing.json'), JSON.stringify({ version: 1, sources: ['codex'], decided: true }));
  const path = join(dir, 'rollout-live.jsonl');
  const row = (type, payload) => JSON.stringify({ type, timestamp: new Date().toISOString(), payload }) + '\n';
  await writeFile(path, row('session_meta', { id: 'live' }) + row('event_msg', { type: 'task_started', turn_id: 'one' }));
  const app = await startServer({ port: 0, path: join(dir, 'connection.json'), codex: { selected: path } });
  t.after(() => app.close());
  const controller = new AbortController(); t.after(() => controller.abort());
  const stream = await fetch(app.url + '/api/stream', { signal: controller.signal });
  const reader = stream.body.getReader(); await reader.read();
  const deadline = setTimeout(() => controller.abort(), 1500);
  await appendFile(path, row('event_msg', { type: 'task_complete', turn_id: 'one' }));
  try {
    const pushed = new TextDecoder().decode((await reader.read()).value);
    assert.equal(JSON.parse(pushed.slice(6)).tasks[0].status, 'stopped', 'A hidden viewer receives the stop without waiting for its next poll');
  } finally { clearTimeout(deadline); controller.abort(); }
  let data = await (await fetch(app.url + '/api/tasks?refresh=1')).json();
  assert.equal(data.sources.codex.status, 'ready');
  assert.equal(data.tasks[0].status, 'stopped', 'Restore must not return the cached running row');
  const next = row('event_msg', { type: 'task_started', turn_id: 'two' });
  await appendFile(path, next.slice(0, -3));
  data = await (await fetch(app.url + '/api/tasks?refresh=1')).json();
  assert.equal(data.sources.codex.status, 'loading'); assert.equal(data.tasks.length, 0);
  await appendFile(path, next.slice(-3));
  data = await (await fetch(app.url + '/api/tasks?refresh=1')).json();
  assert.equal(data.sources.codex.status, 'ready'); assert.equal(data.tasks[0].turnId, 'two');
});

test('authenticated events reach snapshot and SSE; cross-origin and unauthenticated writes fail', async t => {
  const app = await fixture(t);
  const body = JSON.stringify({ id: '1', type: 'start', source: 'codex', sessionId: 's', title: '中文任务', at: Date.now() });
  const write = headers => fetch(`${app.url}/api/events`, { method: 'POST', headers: { 'content-type': 'application/json', ...headers }, body });
  assert.equal((await write({})).status, 401);
  assert.equal((await write({ origin: 'https://example.com', authorization: `Bearer ${app.token}` })).status, 403);
  assert.equal((await write({ authorization: `Bearer ${app.token}` })).status, 200);
  const snapshot = await (await fetch(`${app.url}/api/tasks`)).json();
  assert.equal(snapshot.tasks[0].title, '中文任务');
  const controller = new AbortController();
  const response = await fetch(`${app.url}/api/stream`, { signal: controller.signal });
  const reader = response.body.getReader();
  const first = await reader.read();
  assert.match(new TextDecoder().decode(first.value), /中文任务/);
  await sendEvents([{ id: '2', type: 'waiting', source: 'codex', sessionId: 's', at: Date.now() }], app);
  assert.match(new TextDecoder().decode((await reader.read()).value), /waiting/);
  controller.abort();
  // fetch may normalize Host; use the raw HTTP client to exercise rebinding protection.
  const hostileHostStatus = await new Promise((resolve, reject) => {
    const req = request(`${app.url}/api/tasks`, { headers: { host: 'evil.example' } }, response => { response.resume(); resolve(response.statusCode); });
    req.on('error', reject); req.end();
  });
  assert.equal(hostileHostStatus, 403);
});

test('validation rejects corrupt payloads and assets have a restrictive CSP', async t => {
  const app = await fixture(t);
  const response = await fetch(`${app.url}/api/events`, { method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${app.token}` }, body: '{invalid' });
  assert.equal(response.status, 400);
  const page = await fetch(app.url);
  assert.match(page.headers.get('content-security-policy'), /frame-ancestors 'none'/);
  const html = await page.text();
  assert.match(html, /OnTheWay/);
  assert.match(html, /rel="icon"[^>]+href="\/favicon.png"/);
  assert.match(html, /<img src="\/brand-icon.png"/);
  for (const [path, size] of [['brand-icon.png', 256], ['favicon.png', 32]]) {
    const icon = await fetch(`${app.url}/${path}`);
    assert.equal(icon.status, 200);
    assert.equal(icon.headers.get('content-type'), 'image/png');
    const data = Buffer.from(await icon.arrayBuffer());
    assert.deepEqual(data.subarray(0, 8), Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]));
    assert.equal(data.readUInt32BE(16), size);
    assert.equal(data.readUInt32BE(20), size);
  }
  assert.equal((await fetch(`${app.url}/missing`)).status, 404);
});

test('HTTP and SSE hide unverified startup tasks independently for each source', async t => {
  const sources = { codex: { status: 'loading', progress: 0.5 }, claude: { status: 'ready', progress: 1 } };
  const app = createApp({ getSources: () => sources });
  await new Promise(resolve => app.server.listen(0, '127.0.0.1', resolve));
  t.after(() => app.close());
  const url = `http://127.0.0.1:${app.server.address().port}`;
  for (const source of ['codex', 'claude']) app.store.ingest({ source, sessionId: source, id: source, type: 'start', at: Date.now() });
  let result = await (await fetch(url + '/api/tasks')).json();
  assert.deepEqual(result.tasks.map(t => t.source), ['claude']);
  assert.equal(result.sources.codex.status, 'loading');
  const controller = new AbortController();
  const stream = await fetch(url + '/api/stream', { signal: controller.signal });
  const reader = stream.body.getReader();
  const first = new TextDecoder().decode((await reader.read()).value);
  assert.deepEqual(JSON.parse(first.slice(6)).tasks.map(t => t.source), ['claude']);
  controller.abort();
  sources.codex = { status: 'error', progress: 0 };
  result = await (await fetch(url + '/api/tasks')).json();
  assert.equal(result.tasks.length, 1);
  sources.codex = { status: 'ready', progress: 1 };
  result = await (await fetch(url + '/api/tasks')).json();
  assert.equal(result.tasks.length, 2);
});

test('connection lifecycle and DeepSeek plugin forwarding work end to end', async t => {
  const directory = await mkdtemp(join(tmpdir(), 'ontheway-test-'));
  const path = join(directory, 'connection.json');
  await writeFile(join(directory, "sharing.json"), JSON.stringify({ version: 1, sources: ["deepseek"], decided: true }));
  const app = await startServer({ port: 0, path, deepseek: { root: join(directory, 'sessions') } });
  t.after(async () => { await app.close(); await rm(directory, { recursive: true, force: true }); });
  const connection = await readConnection(path);
  assert.equal(connection.url, app.url);
  const handlers = new Map();
  apply({ on: (name, handler) => handlers.set(name, handler) }, { connectionFile: path });
  const handle = handlers.get('session/event');
  const session = { id: 'dsh' };
  assert.equal(handle(session, { type: 'turn/start', seq: 1, data: { turn: 1 } }), undefined);
  handle(session, { type: 'todo/write', seq: 2, data: { todos: [{ content: 'PRIVATE', status: 'in_progress' }] } });
  handle(session, { type: 'turn/end', seq: 3, data: { turn: 1, reason: { kind: 'completed' } } });
  await new Promise((resolve, reject) => {
    const timeout = setTimeout(() => { clearInterval(poll); reject(new Error('Plugin did not forward events')); }, 3000);
    const poll = setInterval(() => { if (app.store.snapshot()[0]?.status === 'stopped') { clearTimeout(timeout); clearInterval(poll); resolve(); } }, 20);
  });
  const task = app.store.snapshot()[0];
  assert.equal(task.plan.length, 1); assert.equal(task.plan[0].label, '步骤 1');
  handlers.get('dispose')();
  handle(session, { type: 'turn/start', seq: 4, data: { turn: 2 } });
  assert.equal(app.store.snapshot()[0].round, 1);
  assert.ok((await readFile(path, 'utf8')).includes('127.0.0.1'));
});
