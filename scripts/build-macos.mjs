import { skinSources, bundleSkins } from './skin-assets.mjs';
import { brandSources, bundleBrand } from './brand-assets.mjs';
import { mkdir, writeFile, readFile, access, copyFile } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { resolve, join } from 'node:path';
import { homedir } from 'node:os';
import { codexBuildPaths } from './build-configuration.mjs';
import { connectionPath } from '../src/connection.mjs';

if (process.platform !== 'darwin') throw new Error('Native floating panel currently supports macOS only');
const sessionIndex = process.argv.indexOf('--session');
const requestedSession = sessionIndex >= 0 ? resolve(process.argv[sessionIndex + 1] || '') : null;
const option = name => { const i = process.argv.indexOf(name); if (i < 0) return null; if (!process.argv[i + 1]) throw new Error(`Missing ${name}`); return resolve(process.argv[i + 1]); };
const root = fileURLToPath(new URL('../', import.meta.url));
const bundle = `${root}.ontheway/OnTheWay.app`;
let previous = {};
try { previous = JSON.parse(await readFile(`${bundle}/Contents/Resources/Configuration.json`, 'utf8')); }
catch (error) { if (error.code !== 'ENOENT') throw error; }
const requestedRoot = option('--codex-root');
const { sessionFile, codexRoot, codexIndex } = codexBuildPaths({ sessionFile: requestedSession, codexRoot: requestedRoot, codexIndex: option('--codex-index') }, previous, process.env.CODEX_HOME || join(homedir(), '.codex'));
if (requestedSession) await access(requestedSession);
if (requestedRoot) await access(requestedRoot);
await mkdir(`${bundle}/Contents/MacOS`, { recursive: true });
await mkdir(`${bundle}/Contents/Resources`, { recursive: true });
await mkdir(`${root}.ontheway/swift-cache`, { recursive: true });
const result = spawnSync('/usr/bin/xcrun', ['swiftc', '-module-cache-path', `${root}.ontheway/swift-cache`, '-framework', 'AppKit', ...brandSources, ...skinSources, `${root}native/macos/AgentLifecycle.swift`, `${root}native/macos/WindowPlacement.swift`, `${root}native/macos/OnTheWay.swift`, `${root}native/macos/Dashboard.swift`, '-o', `${bundle}/Contents/MacOS/OnTheWay`], { stdio: 'inherit' });
if (result.status !== 0) process.exit(result.status || 1);
await writeFile(`${bundle}/Contents/Info.plist`, `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.ontheway.local</string>
<key>CFBundleName</key><string>OnTheWay</string>
<key>CFBundleDisplayName</key><string>OnTheWay</string>
<key>CFBundleExecutable</key><string>OnTheWay</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>OnTheWay</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSUIElement</key><false/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>`);
await writeFile(`${bundle}/Contents/Resources/Configuration.json`, JSON.stringify({ node: process.execPath, server: `${root}src/server.mjs`, connectionFile: connectionPath, sessionFile, codexRoot, codexIndex }, null, 2));
await bundleSkins(bundle);
await bundleBrand(bundle);
const helper = `${bundle}/Contents/Library/LoginItems/OnTheWayLauncher.app`;
await mkdir(`${helper}/Contents/MacOS`, { recursive: true });
const helperBuild = spawnSync('/usr/bin/xcrun', ['swiftc', '-module-cache-path', `${root}.ontheway/swift-cache`, '-framework', 'AppKit', ...brandSources, `${root}native/macos/AgentLifecycle.swift`, `${root}native/macos/AgentLauncherMain.swift`, '-o', `${helper}/Contents/MacOS/OnTheWayLauncher`], { stdio: 'inherit' });
if (helperBuild.status !== 0) process.exit(helperBuild.status || 1);
await writeFile(`${helper}/Contents/Info.plist`, `<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.ontheway.launcher</string>
<key>CFBundleName</key><string>OnTheWayLauncher</string>
<key>CFBundleDisplayName</key><string>OnTheWay</string>
<key>CFBundleIconFile</key><string>OnTheWay</string>
<key>CFBundleExecutable</key><string>OnTheWayLauncher</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSBackgroundOnly</key><true/>
</dict></plist>`);
await mkdir(`${helper}/Contents/Resources`, { recursive: true });
await copyFile(`${bundle}/Contents/Resources/OnTheWay.icns`, `${helper}/Contents/Resources/OnTheWay.icns`);
for (const name of ['LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES']) {
  await copyFile(`${root}${name}`, `${helper}/Contents/Resources/${name}`);
}
// Signing only packages the optional helper; it does not register or enable it.
for (const app of [helper, bundle]) {
  const sign = spawnSync('/usr/bin/codesign', ['--force', '--sign', '-', app], { stdio: 'inherit' });
  if (sign.status !== 0) process.exit(sign.status || 1);
}
console.log(`已生成原生悬浮窗：${bundle}\n关闭旧 npm start 后打开此应用，它会自动启动本地服务。`);
