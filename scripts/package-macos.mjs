import { spawnSync } from 'node:child_process';
import { mkdtemp, cp, symlink, writeFile, readFile, readdir, rm } from 'node:fs/promises';
import { createHash } from 'node:crypto';
import { join } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';
import { verifyStandalone } from './test-standalone.mjs';
import { runtime } from './node-runtime.mjs';
import { readBuildInfo } from './build-info.mjs';

const root = fileURLToPath(new URL('../', import.meta.url));
const buildInfo = await readBuildInfo(root);
if (buildInfo.sourceDirty) throw new Error('Commit source changes before packaging a release');
const { version } = buildInfo;
const run = (command, args) => {
  const result = spawnSync(command, args, { cwd: root, stdio: 'inherit' });
  if (result.error || result.status !== 0) throw result.error || new Error(`${command} failed (${result.status})`);
};
run(process.execPath, ['scripts/build-macos.mjs', '--standalone']);
const app = join(root, 'dist/standalone/OnTheWay.app');
const testFiles = (await readdir(join(root, 'tests'))).filter(name => name.endsWith('.test.mjs')).sort().map(name => join(root, 'tests', name));
run(join(app, 'Contents/Resources/runtime/node'), ['--test', '--test-reporter=spec', ...testFiles]);
await verifyStandalone(app);
const bundledInfo = JSON.parse(await readFile(join(app, 'Contents/Resources/BuildInfo.json'), 'utf8'));
if (JSON.stringify(bundledInfo) !== JSON.stringify(buildInfo) || JSON.stringify(await readBuildInfo(root)) !== JSON.stringify(buildInfo)) {
  throw new Error('Source changed during packaging; rebuild from the intended commit');
}
const name = `OnTheWay-${version}-macOS-arm64`;
const zip = join(root, 'dist', `${name}.zip`), dmg = join(root, 'dist', `${name}.dmg`);
await rm(zip, { force: true });
run('/usr/bin/ditto', ['-c', '-k', '--sequesterRsrc', '--keepParent', app, zip]);
const stage = await mkdtemp(join(tmpdir(), 'ontheway-installer-'));
try {
  await cp(app, join(stage, 'OnTheWay.app'), { recursive: true });
  await symlink('/Applications', join(stage, 'Applications'));
  await writeFile(join(stage, '安装说明 Installation.txt'), `OnTheWay ${version} · Build ${buildInfo.buildNumber}
Source: ${buildInfo.sourceCommit || 'source archive (no Git metadata)'}

简体中文
Apple Silicon（M 系列），macOS ${runtime.minimumMacOS} 或更新版本。
先退出已有 OnTheWay，将 OnTheWay.app 拖入 Applications，弹出镜像后从应用程序打开。
运行时与七款 Mode 已包含，无需安装 Node.js 或源码。
首次打开由你确认共享授权；未授权不读取 Agent 任务，也不启用伴随启动。
升级时替换 App，不要删除用户配置。卸载前先关闭所有伴随启动选项，再退出并移除 App。
安装与使用：https://github.com/JayceChenn/OnTheWay/blob/main/docs/guide.md

English
Apple Silicon (M-series), macOS ${runtime.minimumMacOS} or later.
Quit any running copy, drag OnTheWay.app to Applications, eject this image, then open the installed app.
The runtime and all seven Modes are included. No Node.js or source checkout is required.
Confirm task sharing yourself on first launch. Unauthorized Agents are not read or enabled for companion launch.
To upgrade, replace the app and retain user settings. To uninstall, disable all launch-with-Agent options, quit, then remove the app.
Installation and usage: https://github.com/JayceChenn/OnTheWay/blob/main/docs/guide.en.md

This build is not notarized by Apple. ${process.env.ONTHEWAY_SIGN_IDENTITY ? 'A signing identity was requested.' : 'It uses an ad-hoc signature.'}
If macOS rejects it, stop and check the official release; do not disable system security.
若 macOS 拒绝此安装包，请停止并核对官方发行，不要关闭系统安全保护。

代码 Apache-2.0；奶蛙素材保留独立非商业条款。见随附许可证。
Code: Apache-2.0. Milk Frog assets retain separate non-commercial terms. See the included licenses.
`);
  for (const file of ['LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES']) await cp(join(root, file), join(stage, file));
  run('/usr/bin/hdiutil', ['create', '-volname', 'OnTheWay', '-srcfolder', stage, '-ov', '-format', 'UDZO', dmg]);
} finally { await rm(stage, { recursive: true, force: true }); }
const artifacts = [];
for (const path of [zip, dmg]) {
  const bytes = await readFile(path);
  artifacts.push({ file: path.split('/').at(-1), bytes: bytes.length, sha256: createHash('sha256').update(bytes).digest('hex') });
}
await writeFile(join(root, 'dist/SHA256SUMS'), artifacts.map(a => `${a.sha256}  ${a.file}\n`).join(''));
await writeFile(join(root, 'dist/release-manifest.json'), JSON.stringify({ ...buildInfo, architecture: 'arm64', minimumMacOS: runtime.minimumMacOS, runtime,
  signing: process.env.ONTHEWAY_SIGN_IDENTITY ? 'configured-identity' : 'ad-hoc', notarized: false, artifacts }, null, 2) + '\n');
console.log('Created independent test installers:', artifacts.map(a => a.file).join(', '));
