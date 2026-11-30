import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, readFile, readdir, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { bundleSkins } from '../scripts/skin-assets.mjs';

test('application resources include the license and author notice unchanged', async t => {
  const root = await mkdtemp(join(tmpdir(), 'ontheway-distribution-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  await bundleSkins(root);
  for (const name of ['LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES']) {
    const actual = await readFile(join(root, 'Contents', 'Resources', name), 'utf8');
    const expected = await readFile(new URL(`../${name}`, import.meta.url), 'utf8');
    assert.equal(actual, expected);
  }
  const spriteLicense = await readFile(join(root, 'Contents', 'Resources', 'SkinAssets', 'milkfrog', 'LICENSE-Naiwa.md'), 'utf8');
  assert.equal(spriteLicense, await readFile(new URL('../skins/assets/milkfrog/LICENSE-Naiwa.md', import.meta.url), 'utf8'));
  for (const name of ['idle.png', ...Array.from({ length: 24 }, (_, i) => `run-${String(i).padStart(2, '0')}.png`)]) {
    const bytes = await readFile(join(root, 'Contents', 'Resources', 'SkinAssets', 'milkfrog', name));
    assert.equal(bytes.subarray(1, 4).toString(), 'PNG');
  }
  const notice = await readFile(join(root, 'Contents', 'Resources', 'NOTICE'), 'utf8');
  assert.match(notice, /Copyright 2026 0xJayceChen/);
});


test('store distribution includes only the six native Modes and no character artwork', async t => {
  const root = await mkdtemp(join(tmpdir(), 'ontheway-store-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  await bundleSkins(root, { appStore: true });
  const resources = join(root, 'Contents', 'Resources');
  const modes = await readdir(join(resources, 'Skins'));
  assert.deepEqual(modes.sort(), ['00-classic', '01-pacman', '02-dj', '03-flow', '05-dna', '06-ecg'].map(n => n + '.json'));
  assert.ok(!(await readdir(resources)).includes('SkinAssets'));
  assert.match(await readFile(join(resources, 'THIRD_PARTY_NOTICES'), 'utf8'), /LICENSE-Node/);
});
