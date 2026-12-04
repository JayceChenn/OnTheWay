import assert from 'node:assert/strict';
import { appendFile, mkdir, mkdtemp, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { parseSelection, startPreview } from '../native/windows/preview.mjs';

test('Windows preview requires an explicit selection of known agents', async () => {
  assert.deepEqual(parseSelection('   '), []);
  assert.deepEqual(parseSelection('Codex, claude codex'), ['codex', 'claude']);
  assert.throws(() => parseSelection('codex other'));
  await assert.rejects(startPreview([]), /Select an Agent/);
});

test('portable preview discovers a permitted session, observes completion and clears its session directory', async () => {
  const home = await mkdtemp(join(tmpdir(), 'OnTheWay preview '));
  const env = { LOCALAPPDATA: join(home, 'Local App Data'), CODEX_HOME: join(home, 'Custom Codex') };
  const root = join(env.CODEX_HOME, 'sessions');
  let app;
  try {
    await mkdir(root, { recursive: true });
    const path = join(root, 'rollout-preview.jsonl');
    const row = (type, payload) => JSON.stringify({ timestamp: new Date().toISOString(), type, payload }) + '\n';
    await writeFile(path, row('session_meta', { id: 'preview' }) + row('event_msg', { type: 'task_started', turn_id: 'one' }));
    app = await startPreview(['codex'], { home, env });
    const snapshot = () => fetch(app.url + '/api/tasks?refresh=1').then(r => r.json());
    assert.equal((await fetch(app.url)).status, 200);
    const first = await snapshot();
    assert.equal(first.sources.claude.status, 'disabled');
    assert.equal(first.sources.deepseek.status, 'disabled');
    assert.equal(first.tasks[0].status, 'running');
    await appendFile(path, row('event_msg', { type: 'task_complete', turn_id: 'one' }));
    assert.equal((await snapshot()).tasks[0].status, 'stopped');
  } finally {
    try {
      if (app) {
        await app.close();
        assert.deepEqual(await readdir(join(env.LOCALAPPDATA, 'OnTheWay Preview', 'runtime')), []);
      }
    } finally { await rm(home, { recursive: true, force: true }); }
  }
});
