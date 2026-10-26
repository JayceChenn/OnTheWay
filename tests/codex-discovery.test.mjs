import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, writeFile, appendFile, rm, utimes } from 'node:fs/promises';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { readTitles, watchCodexDirectory } from '../src/adapters/codex-discovery.mjs';
import { TaskStore } from '../src/core/store.mjs';

const session = (id, source = 'vscode') => [
  { type: 'session_meta', payload: { id, source } },
  { type: 'event_msg', timestamp: new Date().toISOString(), payload: { type: 'task_started', turn_id: id } },
].map(row => JSON.stringify(row)).join('\n') + '\n';

async function until(predicate) {
  const deadline = Date.now() + 2000;
  while (!predicate()) {
    if (Date.now() > deadline) throw new Error('Session discovery did not catch up');
    await new Promise(resolve => setTimeout(resolve, 10));
  }
}

test('metadata cache stays bounded while quiet live sessions remain observed', async () => {
  const root = await mkdtemp(join(tmpdir(), 'ontheway-cache-'));
  let close;
  try {
    const path = join(root, 'rollout-long.jsonl');
    await writeFile(path, session('long'));
    const store = new TaskStore();
    close = await watchCodexDirectory({ root, limit: 1, scanInterval: 60000, metadataCacheLimit: 3 }, store);
    const old = new Date(Date.now() - 3 * 86400000); await utimes(path, old, old);
    for (let i = 0; i < 12; i++) {
      await writeFile(join(root, `rollout-done-${i}.jsonl`), session(`done-${i}`) + JSON.stringify({ type: 'event_msg', timestamp: new Date().toISOString(), payload: { type: 'task_complete', turn_id: `done-${i}` } }) + '\n');
      await close.refresh();
      assert.ok(close.diagnostics().metadataEntries <= 3);
    }
    assert.equal(store.snapshot().find(t => t.sessionId === 'long').status, 'running');
    await appendFile(path, JSON.stringify({ type: 'event_msg', timestamp: new Date().toISOString(), payload: { type: 'task_complete', turn_id: 'long' } }) + '\n');
    await close.refresh();
    assert.equal(store.snapshot().find(t => t.sessionId === 'long').status, 'stopped');
    await close();
    assert.deepEqual(close.diagnostics(), { watchedSessions: 0, metadataEntries: 0 });
  } finally { await close?.(); await rm(root, { recursive: true, force: true }); }
});

test('quiet multi-day sessions survive restart and deletion is reconciled on explicit restore', async () => {
  const root = await mkdtemp(join(tmpdir(), 'ontheway-long-running-'));
  const path = join(root, 'rollout-long.jsonl');
  const store = new TaskStore(); let close;
  try {
    await writeFile(path, session('long-running'));
    const old = new Date(Date.now() - 3 * 86400000); await utimes(path, old, old);
    close = await watchCodexDirectory({ root, scanInterval: 10000 }, store);
    assert.equal(store.snapshot()[0].status, 'running', 'Do not assume quiet means finished');
    assert.equal(await close.refresh(), true);
    await rm(path);
    assert.equal(await close.refresh(), true);
    assert.equal(store.snapshot()[0].status, 'closed');
  } finally { await close?.(); await rm(root, { recursive: true, force: true }); }
});

test('internal reviews do not consume user session slots and newly created tasks are discovered', async () => {
  const root = await mkdtemp(join(tmpdir(), 'ontheway-concurrent-'));
  let close;
  try {
    await writeFile(join(root, 'rollout-user-one.jsonl'), session('user-one'));
    for (let i = 0; i < 40; i++) await writeFile(join(root, `rollout-review-${i}.jsonl`), session(`review-${i}`, { subagent: { other: 'guardian' } }));
    const store = new TaskStore();
    close = await watchCodexDirectory({ root, scanInterval: 10, limit: 2 }, store);
    assert.deepEqual(store.snapshot().map(t => t.sessionId), ['user-one']);
    const path = join(root, 'rollout-user-two.jsonl');
    const contents = session('user-two');
    await writeFile(path, contents.slice(0, 12));
    await new Promise(resolve => setTimeout(resolve, 30));
    assert.equal(store.snapshot().length, 1);
    await appendFile(path, contents.slice(12));
    await until(() => store.snapshot().length === 2);
    assert.deepEqual(store.snapshot().map(t => t.sessionId).sort(), ['user-one', 'user-two']);
  } finally { await close?.(); await rm(root, { recursive: true, force: true }); }
});

test('explicit directory discovery isolates concurrent sessions and reads their latest titles', async () => {
  const root = await mkdtemp(join(tmpdir(), 'ontheway-discovery-'));
  let close;
  try {
    const index = join(root, 'index.jsonl');
    await writeFile(index, [
      JSON.stringify({ id: 'one', thread_name: '旧标题' }),
      JSON.stringify({ id: 'one', thread_name: '设计桌面悬浮窗' }),
      JSON.stringify({ id: 'two', thread_name: '添加并行任务测试' }),
      '{partial',
    ].join('\n'));
    assert.equal((await readTitles(index)).get('one'), '设计桌面悬浮窗');
    for (const id of ['one', 'two']) {
      const records = [
        { type: 'session_meta', payload: { id, cwd: '/example/project' } },
        { type: 'event_msg', timestamp: new Date().toISOString(), payload: { type: 'task_started', turn_id: id } },
      ];
      await writeFile(join(root, `rollout-${id}.jsonl`), records.map(row => JSON.stringify(row)).join('\n') + '\n');
    }
    const store = new TaskStore();
    close = await watchCodexDirectory({ root, index }, store);
    assert.equal(store.snapshot().length, 2);
    assert.equal(store.snapshot().find(task => task.sessionId === 'one').title, '设计桌面悬浮窗');
    assert.equal(store.snapshot().find(task => task.sessionId === 'two').title, '添加并行任务测试');
  } finally {
    await close?.();
    await rm(root, { recursive: true, force: true });
  }
});
