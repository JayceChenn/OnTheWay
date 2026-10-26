import { mkdir, copyFile } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
export const brandSources = [`${root}native/macos/BrandLogo.swift`, `${root}native/macos/Localization.swift`];
export async function bundleBrand(bundle) {
  const output = `${root}.ontheway/branding`;
  await mkdir(output, { recursive: true });
  const run = (command, args) => {
    const result = spawnSync(command, args, { stdio: 'inherit' });
    if (result.error) throw result.error;
    if (result.status !== 0) throw new Error(`Brand asset generation failed: ${command}`);
  };
  run('/usr/bin/xcrun', ['swiftc', '-module-cache-path', `${root}.ontheway/swift-cache`, '-framework', 'AppKit', ...brandSources, `${root}scripts/GenerateBrandIcons.swift`, '-o', `${output}/generate-icons`]);
  run(`${output}/generate-icons`, [`${output}/OnTheWay.iconset`]);
  await copyFile(`${output}/OnTheWay.iconset/icon_128x128@2x.png`, `${root}web/brand-icon.png`);
  await copyFile(`${output}/OnTheWay.iconset/icon_32x32.png`, `${root}web/favicon.png`);
  run('/usr/bin/iconutil', ['-c', 'icns', `${output}/OnTheWay.iconset`, '-o', `${output}/OnTheWay.icns`]);
  await mkdir(`${bundle}/Contents/Resources`, { recursive: true });
  await copyFile(`${output}/OnTheWay.icns`, `${bundle}/Contents/Resources/OnTheWay.icns`);
}
