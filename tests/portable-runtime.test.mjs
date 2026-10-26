import test from 'node:test';
import assert from 'node:assert/strict';
import { execFile, spawn } from 'node:child_process';
import { promisify } from 'node:util';
import { fileURLToPath } from 'node:url';
import { mkdtemp, symlink, readFile, rm } from 'node:fs/promises';
import { once } from 'node:events';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { verifyRuntimeArchive } from '../scripts/node-runtime.mjs';

const exec = promisify(execFile);
test('connection configuration supports an external per-user location without changing development defaults', async () => {
  const module = new URL('../src/connection.mjs', import.meta.url);
  const script = `import {connectionPath} from ${JSON.stringify(module.href)}; console.log(connectionPath)`;
  const env = { ...process.env }; delete env.ONTHEWAY_CONNECTION_FILE;
  const development = await exec(process.execPath, ['--input-type=module', '-e', script], { env });
  assert.equal(development.stdout.trim(), fileURLToPath(new URL('../.ontheway/connection.json', import.meta.url)));
  const path = join(tmpdir(), 'Fresh User', 'connection.json');
  const portable = await exec(process.execPath, ['--input-type=module', '-e', script], { env: { ...env, ONTHEWAY_CONNECTION_FILE: path } });
  assert.equal(portable.stdout.trim(), path);
});
test('runtime packaging rejects an archive whose checksum does not match the pinned release', () => {
  assert.throws(() => verifyRuntimeArchive(Buffer.from('not a Node release')), /checksum mismatch/);
});

test('CLI starts through a symlink and writes only to the configured user location', async t => {
  const dir = await mkdtemp(join(tmpdir(), 'ontheway-cli-link-'));
  t.after(() => rm(dir, { recursive: true, force: true }));
  const entry = join(dir, 'server-alias.mjs');
  await symlink(fileURLToPath(new URL('../src/server.mjs', import.meta.url)), entry);
  const connection = join(dir, 'runtime', 'connection.json');
  const child = spawn(process.execPath, [entry], { cwd: '/', env: { ...process.env, HOME: dir, ONTHEWAY_PORT: '0', ONTHEWAY_CONNECTION_FILE: connection }, stdio: 'ignore' });
  const exit = once(child, 'exit');
  t.after(async () => {
    if (child.exitCode === null) { child.kill('SIGTERM'); await exit; }
  });
  let data;
  for (let i = 0; i < 50; i++) {
    assert.equal(child.exitCode, null, 'CLI must not silently skip startup through an alias');
    try { data = JSON.parse(await readFile(connection, 'utf8')); break; } catch { await new Promise(resolve => setTimeout(resolve, 40)); }
  }
  assert.ok(data);
  const response = await fetch(`${data.url}/api/tasks`);
  assert.equal(response.status, 200);
  assert.deepEqual((await response.json()).tasks, []);
});
