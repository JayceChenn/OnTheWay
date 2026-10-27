import assert from 'node:assert/strict';
import { cp, mkdtemp, mkdir, readFile, writeFile, stat, access, rm } from 'node:fs/promises';
import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { join, resolve } from 'node:path';
import { tmpdir } from 'node:os';
import { createHash } from 'node:crypto';
import { fileURLToPath } from 'node:url';

export async function verifyStandalone(source = resolve('dist/standalone/OnTheWay.app')) {
  const temporary = await mkdtemp(join(tmpdir(), 'ontheway-portability-'));
  const app = join(temporary, 'Moved Applications', 'OnTheWay.app');
  const home = join(temporary, 'Fresh User');
  const resources = join(app, 'Contents', 'Resources');
  const connection = join(home, 'Library/Application Support/OnTheWay/runtime/connection.json');
  let child, exited;
  try {
    await cp(source, app, { recursive: true });
    await mkdir(home, { recursive: true });
    const config = JSON.parse(await readFile(join(resources, 'Configuration.json'), 'utf8'));
    assert.deepEqual(config, { deployment: 'bundled', schemaVersion: 1 });
    const info = JSON.parse(await readFile(join(resources, 'BuildInfo.json'), 'utf8'));
    const helper = join(app, 'Contents/Library/LoginItems/OnTheWayLauncher.app');
    assert.deepEqual(JSON.parse(await readFile(join(helper, 'Contents/Resources/BuildInfo.json'), 'utf8')), info);
    for (const bundle of [app, helper]) {
      for (const [key, expected] of [['CFBundleShortVersionString', info.version], ['CFBundleVersion', info.buildNumber]]) {
        const value = spawnSync('/usr/libexec/PlistBuddy', ['-c', `Print :${key}`, join(bundle, 'Contents/Info.plist')], { encoding: 'utf8' });
        assert.equal(value.status, 0, value.stderr);
        assert.equal(value.stdout.trim(), expected);
      }
    }
    for (const name of ['LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES', 'runtime/LICENSE-Node.txt', 'SkinAssets/milkfrog/LICENSE-Naiwa.md']) {
      assert.ok((await stat(join(resources, name))).size > 0);
    }
    for (const name of ['idle.png', ...Array.from({ length: 24 }, (_, i) => `run-${String(i).padStart(2, '0')}.png`)]) {
      assert.ok((await stat(join(resources, 'SkinAssets/milkfrog', name))).size > 0);
    }
    const node = join(resources, 'runtime/node');
    const linkage = spawnSync('/usr/bin/otool', ['-L', node], { encoding: 'utf8' });
    assert.equal(linkage.status, 0);
    assert.ok(linkage.stdout.split('\n').slice(1).filter(Boolean).every(line => /^\s+\/(usr\/lib|System\/Library)\//.test(line)));
    const verify = spawnSync('/usr/bin/codesign', ['--verify', '--deep', '--strict', app], { encoding: 'utf8' });
    assert.equal(verify.status, 0, verify.stderr);
    const nodeVersion = spawnSync(node, ['--version'], { encoding: 'utf8' });
    assert.equal(nodeVersion.status, 0);
    const env = { HOME: home, TMPDIR: temporary, PATH: '/usr/bin:/bin', LANG: 'en_US.UTF-8',
      ONTHEWAY_PORT: '0', ONTHEWAY_CONNECTION_FILE: connection };
    child = spawn(node, [join(resources, 'service/src/server.mjs'), '--codex-root', join(home, '.codex/sessions')], { env, cwd: '/', stdio: ['ignore', 'ignore', 'pipe'] });
    let errorOutput = ''; child.stderr.on('data', data => { errorOutput = (errorOutput + data).slice(-1000); });
    exited = once(child, 'exit');
    let connectionInfo;
    for (let i = 0; i < 100; i++) {
      if (child.exitCode !== null) throw new Error(`Bundled service exited: ${errorOutput}`);
      try { connectionInfo = JSON.parse(await readFile(connection, 'utf8')); break; } catch { await new Promise(resolve => setTimeout(resolve, 50)); }
    }
    assert.ok(connectionInfo, 'Fresh-user service must start using bundled Node');
    assert.equal(new URL(connectionInfo.url).hostname, '127.0.0.1');
    assert.equal((await stat(connection)).mode & 0o777, 0o600);
    const getTasks = () => fetch(`${connectionInfo.url}/api/tasks`, { signal: AbortSignal.timeout(2000) }).then(r => r.json());
    const first = await getTasks();
    assert.deepEqual(first.tasks, []);
    assert.ok(Object.values(first.sources).every(source => source.status === 'disabled'));
    const post = type => fetch(`${connectionInfo.url}/api/events`, { method: 'POST', signal: AbortSignal.timeout(2000),
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${connectionInfo.token}` },
      body: JSON.stringify({ id: crypto.randomUUID(), source: 'codex', sessionId: 'portable-test', type, at: Date.now(), title: 'Installation check' }) });
    assert.equal((await post('start')).status, 403);
    const sharing = join(home, 'Library/Application Support/OnTheWay/runtime/sharing.json');
    await writeFile(sharing, JSON.stringify({ version: 1, sources: ['codex'], decided: true }), { mode: 0o600 });
    for (let i = 0; i < 40; i++) {
      if ((await getTasks()).sources.codex.status === 'ready') break;
      await new Promise(resolve => setTimeout(resolve, 100));
    }
    assert.equal((await post('start')).status, 200);
    assert.ok((await getTasks()).tasks.some(task => task.status === 'running'));
    assert.equal((await post('waiting')).status, 200);
    assert.ok((await getTasks()).tasks.some(task => task.status === 'waiting'));
    await writeFile(sharing, JSON.stringify({ version: 1, sources: [], decided: true }));
    for (let i = 0; i < 40; i++) {
      if ((await getTasks()).sources.codex.status === 'disabled') break;
      await new Promise(resolve => setTimeout(resolve, 100));
    }
    assert.deepEqual((await getTasks()).tasks, []);
    assert.equal((await post('start')).status, 403);
    await assert.rejects(access(join(resources, 'service/.ontheway')));
    const digest = createHash('sha256').update(await readFile(node)).digest('hex');
    console.log(`Standalone relocation/fresh-user/consent checks passed (${nodeVersion.stdout.trim()}, runtime ${digest.slice(0, 12)}).`);
  } finally {
    if (child && child.exitCode === null) {
      child.kill('SIGTERM');
      const timer = setTimeout(() => child.kill('SIGKILL'), 5000);
      try { await exited; } finally { clearTimeout(timer); }
    }
    await rm(temporary, { recursive: true, force: true });
  }
}
if (process.argv[1] === fileURLToPath(import.meta.url)) await verifyStandalone(process.argv[2] && resolve(process.argv[2]));
