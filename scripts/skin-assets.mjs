import { readdir, mkdir, cp } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const directory = fileURLToPath(new URL('../skins/', import.meta.url));
export const skinSources = (await readdir(join(directory, 'native')))
  .filter(name => name.endsWith('.swift')).sort().map(name => join(directory, 'native', name));

export async function bundleSkins(bundle, { appStore = false } = {}) {
  const resources = join(bundle, 'Contents', 'Resources');
  await mkdir(resources, { recursive: true });
  const modes = join(resources, 'Skins');
  if (appStore) {
    await mkdir(modes, { recursive: true });
    for (const name of ['00-classic', '01-pacman', '02-dj', '03-flow', '05-dna', '06-ecg']) {
      await cp(join(directory, 'builtin', name + '.json'), join(modes, name + '.json'));
    }
  } else {
    await cp(join(directory, 'builtin'), modes, { recursive: true });
    await cp(join(directory, 'assets'), join(resources, 'SkinAssets'), { recursive: true });
  }
  const root = join(directory, '..');
  for (const name of ['LICENSE', 'NOTICE']) await cp(join(root, name), join(resources, name));
  const notices = appStore ? join(root, 'appstore/THIRD_PARTY_NOTICES') : join(root, 'THIRD_PARTY_NOTICES');
  await cp(notices, join(resources, 'THIRD_PARTY_NOTICES'));
  const guide = appStore ? join(root, 'appstore/SkinGuide.md') : join(directory, 'README.md');
  await cp(guide, join(resources, 'SkinGuide.md'));
  await cp(join(directory, 'examples', 'sunset-flow.json'), join(resources, 'SkinExample.json'));
}
