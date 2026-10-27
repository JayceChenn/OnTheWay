import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, writeFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { execFileSync } from 'node:child_process';
import { readBuildInfo, validateVersion } from '../scripts/build-info.mjs';

test('version metadata rejects unsafe or unsupported plist version values', () => {
  assert.deepEqual(validateVersion({ version: '0.1.0', buildNumber: 2 }), { version: '0.1.0', buildNumber: '2' });
  for (const version of ['1.0', '1.0.0-beta', '<string>', '01.0.0', '1.100.0']) {
    assert.throws(() => validateVersion({ version, buildNumber: 2 }));
  }
  for (const buildNumber of [undefined, 0, -1, 1.5, '2', 10000]) {
    assert.throws(() => validateVersion({ version: '0.1.0', buildNumber }));
  }
});

test('provenance distinguishes source archives, clean commits, and changed or untracked source', async t => {
  const root = await mkdtemp(join(tmpdir(), 'ontheway-build-info-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  await writeFile(join(root, 'package.json'), JSON.stringify({ version: '0.1.0', buildNumber: 2 }));
  assert.equal((await readBuildInfo(root)).sourceCommit, null);
  assert.equal((await readBuildInfo(root)).sourceDirty, null);
  const git = (...args) => execFileSync('git', ['-C', root, ...args], { encoding: 'utf8' }).trim();
  git('init', '-q');
  git('add', 'package.json');
  git('-c', 'user.name=Build Test', '-c', 'user.email=build@example.invalid', '-c', 'commit.gpgsign=false', 'commit', '-qm', 'fixture');
  const clean = await readBuildInfo(root);
  assert.equal(clean.sourceCommit, git('rev-parse', 'HEAD'));
  assert.equal(clean.sourceDirty, false);
  await writeFile(join(root, 'new-source.mjs'), '// untracked source');
  assert.equal((await readBuildInfo(root)).sourceDirty, true);
  await rm(join(root, 'new-source.mjs'));
  await writeFile(join(root, 'package.json'), JSON.stringify({ version: '0.1.0', buildNumber: 3 }));
  assert.equal((await readBuildInfo(root)).sourceDirty, true);
});
