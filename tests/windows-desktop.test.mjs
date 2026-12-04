import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, mkdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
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
