import { spawnSync } from 'node:child_process';
import { mkdtemp, cp, symlink, writeFile, readFile, readdir, rm } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';
import { verifyStandalone } from './test-standalone.mjs';
import { runtime } from './node-runtime.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const { version } = JSON.parse(await readFile(join(root, 'package.json'), 'utf8'));
const run = (command, args) => {
  const result = spawnSync(command, args, { cwd: root, stdio: 'inherit' });
  if (result.error || result.status !== 0) throw result.error || new Error(`${command} failed (${result.status})`);
};
run(process.execPath, ['scripts/build-macos.mjs', '--standalone']);
const app = join(root, 'dist/standalone/OnTheWay.app');
const testFiles = (await readdir(join(root, 'tests'))).filter(name => name.endsWith('.test.mjs')).sort().map(name => join(root, 'tests', name));
run(join(app, 'Contents/Resources/runtime/node'), ['--test', '--test-reporter=spec', ...testFiles]);
await verifyStandalone(app);
const name = `OnTheWay-${version}-macOS-arm64`;
const zip = join(root, 'dist', `${name}.zip`), dmg = join(root, 'dist', `${name}.dmg`);
await rm(zip, { force: true });
run('/usr/bin/ditto', ['-c', '-k', '--sequesterRsrc', '--keepParent', app, zip]);
const stage = await mkdtemp(join(tmpdir(), 'ontheway-installer-'));
try {
  await cp(app, join(stage, 'OnTheWay.app'), { recursive: true });
  await symlink('/Applications', join(stage, 'Applications'));
  await writeFile(join(stage, '安装说明 Installation.txt'), `OnTheWay ${version}\n\nApple Silicon (M-series), macOS ${runtime.minimumMacOS} or later.\nDrag OnTheWay.app to Applications, then launch it. Node.js and all Mode resources are included.\n首次启动请确认任务共享授权；未授权不读取 Agent 任务，也不启用伴随启动。\n\nThis build is not notarized by Apple. ${process.env.ONTHEWAY_SIGN_IDENTITY ? 'Developer ID signing was requested.' : 'It uses a local ad-hoc signature, not a Developer ID signature.'}\nFor a trusted test download blocked by macOS, review System Settings > Privacy & Security; do not disable system protections.\n\n代码 Apache-2.0；奶蛙素材保留原非商业条款。见随附许可证。\n`);
  for (const file of ['LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES']) await cp(join(root, file), join(stage, file));
  run('/usr/bin/hdiutil', ['create', '-volname', 'OnTheWay', '-srcfolder', stage, '-ov', '-format', 'UDZO', dmg]);
} finally { await rm(stage, { recursive: true, force: true }); }
const artifacts = [];
for (const path of [zip, dmg]) {
  const bytes = await readFile(path);
  artifacts.push({ file: path.split('/').at(-1), bytes: bytes.length, sha256: createHash('sha256').update(bytes).digest('hex') });
}
await writeFile(join(root, 'dist/SHA256SUMS'), artifacts.map(a => `${a.sha256}  ${a.file}\n`).join(''));
await writeFile(join(root, 'dist/release-manifest.json'), JSON.stringify({ version, architecture: 'arm64', minimumMacOS: runtime.minimumMacOS, runtime,
  signing: process.env.ONTHEWAY_SIGN_IDENTITY ? 'configured-identity' : 'ad-hoc', notarized: false, artifacts }, null, 2) + '\n');
console.log('Created independent test installers:', artifacts.map(a => a.file).join(', '));
