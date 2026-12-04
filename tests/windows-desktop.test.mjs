import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, mkdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { randomUUID } from 'node:crypto';
import { zstdCompressSync } from 'node:zlib';
import { join } from 'node:path';
import { serve, visibleTasks } from '../native/windows/service.mjs';

const task = (status, inputVersion = 1) => ({ source: 'codex', key: '1', title: 'Translate', status, inputVersion,
  progress: { percent: 52, confidence: 'low', stale: false } });
const feed = (tasks, status = 'ready') => ({ tasks, sources: { codex: { status } } });

test('Windows dashboard and companions share only verified rows; terminal history never flashes', () => {
  let rows = visibleTasks(feed([task('stopped')]), new Map(), 0);
  assert.equal(rows.size, 0);
  rows = visibleTasks(feed([task('running')], 'loading'), rows, 50);
  assert.equal(rows.size, 0);
  rows = visibleTasks(feed([task('waiting')]), rows, 100);
  assert.equal(rows.get('1').percent, 52);
  rows = visibleTasks(feed([task('stopped')]), rows, 200);
  assert.equal(rows.get('1').percent, 100);
  rows = visibleTasks(feed([task('stopped')]), rows, 5100);
  assert.equal(rows.get('1').until, 5200);
  assert.equal(visibleTasks(feed([task('stopped')]), rows, 5200).size, 0);
  assert.equal(visibleTasks(feed([task('failed', 2)]), rows, 250).size, 0);
  assert.equal(visibleTasks(feed([], 'disabled'), rows, 250).size, 0);
});

test('Windows service ignores unapproved Agents and withdraws access to a live session', async () => {
  const home = await mkdtemp(join(tmpdir(), 'OnTheWay Windows '));
  const dir = join(home, 'preferences'), codex = join(home, '.custom-codex');
  let app;
  try {
    await mkdir(dir);
    await mkdir(join(codex, 'sessions'), { recursive: true });
    const record = (type, payload) => JSON.stringify({ timestamp: new Date().toISOString(), type, payload }) + '\n';
    await writeFile(join(codex, 'sessions', 'rollout-desktop.jsonl'), record('session_meta', { id: 'test-desktop' })
      + record('event_msg', { type: 'task_started', turn_id: 'a' }));
    app = await serve(dir, { home, env: { CODEX_HOME: codex, APPDATA: join(home, 'roaming') } });
    const snapshot = () => fetch(app.url + '/api/tasks?refresh=1').then(r => r.json());
    assert.equal((await snapshot()).sources.codex.status, 'disabled');
    const share = async sources => {
      await writeFile(join(dir, 'sharing.json'), JSON.stringify({ version: 1, decided: true, sources }));
      await app.reloadSharing();
    };
    await share(['codex']);
    assert.equal((await snapshot()).tasks[0].status, 'running');
    await share([]);
    const result = await snapshot();
    assert.equal(result.sources.codex.status, 'disabled');
    assert.deepEqual(result.tasks, []);
  } finally {
    try { if (app) await app.close(); } finally { await rm(home, { recursive: true, force: true }); }
  }
});

test('Windows package paths feed parallel Claude MSIX and DSH sessions into their own companion groups', async t => {
  const home = await mkdtemp(join(tmpdir(), 'otw-agent-home-'));
  t.after(() => rm(home, { recursive: true, force: true }));
  const local = join(home, 'AppData', 'Local'), roaming = join(home, 'AppData', 'Roaming');
  const appData = join(local, 'OnTheWay');
  const cwd = join(home, 'demo'), project = cwd.replace(/[^a-zA-Z0-9]/g, '-');
  const metadata = join(local, 'Packages', 'Claude_pzs8sxrjxfjjc', 'LocalCache', 'Roaming', 'Claude', 'claude-code-sessions', 'org', 'account');
  const customClaude = join(home, 'Data with spaces', 'Claude');
  const transcript = join(customClaude, 'projects', project);
  const dshHome = join(home, 'Agent data', 'DSH');
  await mkdir(join(roaming, 'Claude', 'claude-code-sessions'), { recursive: true });
  await Promise.all([appData, metadata, transcript].map(dir => mkdir(dir, { recursive: true })));
  await writeFile(join(appData, 'sharing.json'), JSON.stringify({ version: 1, decided: true, sources: ['claude', 'deepseek'] }));
  const now = Date.now() - 1000;
  for (let i = 0; i < 3; i++) {
    const cliSessionId = randomUUID(), sessionId = 'local_' + randomUUID();
    await writeFile(join(metadata, sessionId + '.json'), JSON.stringify({
      sessionId, cliSessionId, title: 'Sample ' + i, cwd, lastActivityAt: now, latestUserFrameAt: now,
      interruptedAwaitingPerson: i === 1,
    }));
    const message = { type: 'user', sessionId: cliSessionId, entrypoint: 'claude-desktop', isSidechain: false,
      timestamp: new Date(now).toISOString(), message: { role: 'user', content: 'Sample' } };
    await writeFile(join(transcript, cliSessionId + '.jsonl'), JSON.stringify(message) + '\n');
    const id = 'session-' + randomUUID(), dir = join(i === 1 ? dshHome : join(home, '.dsh'), 'sessions', 'workspace', id);
    await mkdir(dir, { recursive: true });
    const records = [{ type: 'session', version: 4, id, createdAt: now },
      { seq: 1, type: 'turn/start', time: now + 1, data: { turn: 1 } }];
    if (i === 1) records.push({ seq: 2, type: 'approval/asked', time: now + 2, data: { id: 'sample-approval' } });
    await writeFile(join(dir, 'session.v4.jsonl.zstd'), zstdCompressSync(Buffer.from(records.map(r => JSON.stringify(r)).join('\n') + '\n')));
  }
  const service = await serve(appData, { home, env: { LOCALAPPDATA: local, APPDATA: roaming, DSH_HOME: dshHome, CLAUDE_CONFIG_DIR: customClaude } });
  try {
    const snapshot = await (await fetch(service.url + '/api/tasks?refresh=1')).json();
    const rows = [...visibleTasks(snapshot, new Map(), Date.now()).values()];
    for (const id of ['claude', 'deepseek']) {
      assert.deepEqual(rows.filter(r => r.source === id).map(r => r.status).sort(), ['running', 'running', 'waiting']);
    }
  } finally { await service.close(); }
});

test('Windows discovers relocated roots after launch and merges duplicate task IDs', async t => {
  const root = await mkdtemp(join(tmpdir(), 'OnTheWay paths '));
  t.after(() => rm(root, { recursive: true, force: true }));
  const home = join(root, 'Another User'), data = join(root, 'preferences');
  const preferred = join(root, 'Custom Agent Data', 'Codex');
  await mkdir(data, { recursive: true });
  await writeFile(join(data, 'sharing.json'), JSON.stringify({ version: 1, decided: true, sources: ['codex'] }));
  const service = await serve(data, { home, env: { CODEX_HOME: preferred } });
  try {
    const tasks = async () => (await (await fetch(service.url + '/api/tasks?refresh=1')).json()).tasks;
    const fallback = join(home, '.codex', 'sessions'), custom = join(preferred, 'sessions');
    const record = (type, payload, at) => JSON.stringify({ timestamp: new Date(at).toISOString(), type, payload }) + '\n';
    const now = Date.now() - 3000;
    const live = id => record('session_meta', { id }, now) + record('event_msg', { type: 'task_started', turn_id: id }, now);
    await mkdir(fallback, { recursive: true });
    await writeFile(join(fallback, 'rollout-first.jsonl'), live('first'));
    assert.deepEqual((await tasks()).map(t => t.sessionId), ['first']);
    await mkdir(custom, { recursive: true });
    assert.equal((await tasks()).length, 1, 'an empty preferred location cannot mask the fallback');
    await writeFile(join(custom, 'rollout-copy.jsonl'), live('first') + record('event_msg', { type: 'task_complete', turn_id: 'first' }, now + 1000));
    await writeFile(join(custom, 'rollout-second.jsonl'), live('second'));
    const found = await tasks();
    assert.equal(found.length, 2);
    assert.equal(found.find(t => t.sessionId === 'first').status, 'stopped');
    assert.equal(found.find(t => t.sessionId === 'second').status, 'running');
    await rm(custom, { recursive: true });
    assert.equal((await tasks()).find(t => t.sessionId === 'first').status, 'stopped', 'an older duplicate cannot revive the completed turn');
    await writeFile(join(data, 'sharing.json'), JSON.stringify({ version: 1, decided: true, sources: [] }));
    await service.reloadSharing();
    assert.deepEqual(await tasks(), []);
  } finally { await service.close(); }
});
