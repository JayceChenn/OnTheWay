import { mkdir, readFile, writeFile, copyFile, chmod, rm } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';
import { join } from 'node:path';

// Official, pinned runtime. Update version and checksum together after testing.
export const runtime = Object.freeze({
  version: '26.12.1', arch: 'arm64', minimumMacOS: '13.5',
  sha256: '1901d539912c02afa10d1cc126943a8855a7eedebe830119463470db5e6c59e8',
});
export function verifyRuntimeArchive(bytes) {
  if (createHash('sha256').update(bytes).digest('hex') !== runtime.sha256) throw new Error('Node runtime checksum mismatch');
}
export async function bundleNode(root, resources) {
  if (process.arch !== runtime.arch) throw new Error('This release target currently supports Apple Silicon builds only');
  const name = `node-v${runtime.version}-darwin-${runtime.arch}`;
  const cache = join(root, '.ontheway', 'downloads');
  const archive = join(cache, `${name}.tar.gz`);
  await mkdir(cache, { recursive: true });
  let bytes;
  try { bytes = await readFile(archive); }
  catch (error) {
    if (error.code !== 'ENOENT') throw error;
    const response = await fetch(`https://nodejs.org/dist/v${runtime.version}/${name}.tar.gz`, { signal: AbortSignal.timeout(120_000) });
    if (!response.ok) throw new Error(`Node download failed: ${response.status}`);
    bytes = Buffer.from(await response.arrayBuffer());
    verifyRuntimeArchive(bytes);
    await writeFile(archive, bytes);
  }
  verifyRuntimeArchive(bytes);
  const extracted = join(cache, name);
  await rm(extracted, { recursive: true, force: true });
  const tar = spawnSync('/usr/bin/tar', ['-xzf', archive, '-C', cache, `${name}/bin/node`, `${name}/LICENSE`], { stdio: 'inherit' });
  if (tar.status !== 0) throw new Error('Node extraction failed');
  const node = join(extracted, 'bin', 'node');
  const dependencies = spawnSync('/usr/bin/otool', ['-L', node], { encoding: 'utf8' });
  if (dependencies.status !== 0) throw new Error('Cannot inspect bundled runtime dependencies');
  for (const line of dependencies.stdout.trim().split('\n').slice(1)) {
    const dependency = line.trim().split(' ')[0];
    if (!dependency.startsWith('/usr/lib/') && !dependency.startsWith('/System/Library/')) throw new Error(`Non-system runtime dependency: ${dependency}`);
  }
  const check = spawnSync(node, ['-e', "if(typeof require('node:zlib').zstdDecompress !== 'function') process.exit(1)"], { stdio: 'inherit' });
  if (check.status !== 0) throw new Error('Bundled Node does not support the DSH decompressor');
  const destination = join(resources, 'runtime');
  await mkdir(destination, { recursive: true });
  await copyFile(node, join(destination, 'node'));
  await chmod(join(destination, 'node'), 0o755);
  await copyFile(join(extracted, 'LICENSE'), join(destination, 'LICENSE-Node.txt'));
  await writeFile(join(destination, 'manifest.json'), JSON.stringify(runtime, null, 2) + '\n');
}
