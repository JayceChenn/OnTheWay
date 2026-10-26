import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, writeFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { startServer } from '../src/server.mjs';
import { readSharing, createSharingReader } from '../src/sharing.mjs';

test('sharing cache avoids repeated parsing and fails closed on metadata or read failure', async () => {
  let revision = 1, reads = 0, failure = false, readFailure = false;
  const reader = createSharingReader('unused', {
    statFile: async () => {
      if (failure) throw new Error('Access denied');
      return { isFile: () => true, dev: 1, ino: revision, size: 50, mtimeMs: revision, ctimeMs: revision };
    },
    read: async () => {
      reads++;
      if (readFailure) throw new Error('Read failed');
      return { version: 1, sources: revision === 1 ? ['codex'] : [], decided: true };
    },
  });
  for (let i = 0; i < 1000; i++) assert.deepEqual((await reader()).sources, ['codex']);
  assert.equal(reads, 1);
  revision++;
  assert.deepEqual((await reader()).sources, [], 'Atomic replacement revokes access immediately');
  failure = true;
  assert.equal((await reader()).decided, false);
  failure = false; revision = 1;
  assert.deepEqual((await reader()).sources, ['codex']);
  revision++; readFailure = true;
  assert.equal((await reader()).decided, false);
  readFailure = false;
  assert.equal((await reader()).decided, true, 'Retry after failed read');
});

async function fixture(t) {
  const dir = await mkdtemp(join(tmpdir(), 'ontheway-sharing-'));
  const path = join(dir, 'connection.json');
  const app = await startServer({ port: 0, path });
  t.after(async () => { await app.close(); await rm(dir, { recursive: true, force: true }); });
  return { dir, path, app, async consent(sources) {
    await writeFile(join(dir, 'sharing.json'), JSON.stringify({version:1,sources,decided:true}));
    await app.reloadSharing();
  }, async post(source) {
    return fetch(app.url+'/api/events',{method:'POST',headers:{'content-type':'application/json',authorization:`Bearer ${app.token}`},body:JSON.stringify({id:crypto.randomUUID(),source,sessionId:'s',turnId:'t',type:'start',at:Date.now(),title:'测试任务'})});
  } };
}

test('sharing defaults to deny, supports platform consent and clears tasks on revocation', async t => {
  const f = await fixture(t);
  assert.equal((await f.post('codex')).status,403);
  assert.deepEqual(await readSharing(join(f.dir,'missing.json')), {version:1,sources:[],decided:false});
  await f.consent(['codex']);
  assert.equal((await f.post('codex')).status,200);
  assert.equal((await f.post('claude')).status,403);
  assert.equal(f.app.store.snapshot().length,1);
  await f.consent([]);
  assert.equal(f.app.store.snapshot().length,0);
  assert.equal((await f.post('codex')).status,403);
  await writeFile(join(f.dir,'sharing.json'),'{corrupt');
  await f.app.reloadSharing();
  assert.equal((await f.post('codex')).status,403);
});


test('preselected platforms without a confirmed decision never authorize reading', async t => {
  const f = await fixture(t);
  for (const decided of [false, undefined]) {
    await writeFile(join(f.dir, 'sharing.json'), JSON.stringify({ version: 1, sources: ['codex', 'claude', 'deepseek'], decided }));
    await f.app.reloadSharing();
    assert.deepEqual((await readSharing(join(f.dir, 'sharing.json'))).sources, []);
    for (const source of ['codex', 'claude', 'deepseek']) assert.equal((await f.post(source)).status, 403);
  }
});
