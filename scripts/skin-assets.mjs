import { readdir, mkdir, cp } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';

const directory = fileURLToPath(new URL('../skins/', import.meta.url));
export const skinSources = (await readdir(join(directory, 'native')))
  .filter(name => name.endsWith('.swift')).sort().map(name => join(directory, 'native', name));

export async function bundleSkins(bundle) {
  const resources = join(bundle, 'Contents', 'Resources');
  await mkdir(resources, { recursive: true });
  await cp(join(directory, 'builtin'), join(resources, 'Skins'), { recursive: true });
  await cp(join(directory, 'assets'), join(resources, 'SkinAssets'), { recursive: true });
  for (const name of ['LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES']) {
    await cp(join(directory, '..', name), join(resources, name));
  }
  await cp(join(directory, 'README.md'), join(resources, 'SkinGuide.md'));
  await cp(join(directory, 'examples', 'sunset-flow.json'), join(resources, 'SkinExample.json'));
}
