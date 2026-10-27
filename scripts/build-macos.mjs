import { bundleNode, runtime } from './node-runtime.mjs';
import { skinSources, bundleSkins } from './skin-assets.mjs';
import { brandSources, bundleBrand } from './brand-assets.mjs';
import { mkdir, writeFile, readFile, access, copyFile, cp, rm } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { resolve, join } from 'node:path';
import { homedir } from 'node:os';
import { codexBuildPaths } from './build-configuration.mjs';
import { connectionPath } from '../src/connection.mjs';
import { readBuildInfo } from './build-info.mjs';

if (process.platform !== 'darwin') throw new Error('Native floating panel currently supports macOS only');
const sessionIndex = process.argv.indexOf('--session');
const requestedSession = sessionIndex >= 0 ? resolve(process.argv[sessionIndex + 1] || '') : null;
const option = name => { const i = process.argv.indexOf(name); if (i < 0) return null; if (!process.argv[i + 1]) throw new Error(`Missing ${name}`); return resolve(process.argv[i + 1]); };
const root = fileURLToPath(new URL('../', import.meta.url));
const buildInfo = await readBuildInfo(root);
const standalone = process.argv.includes('--standalone');
const bundle = standalone ? `${root}dist/standalone/OnTheWay.app` : `${root}.ontheway/OnTheWay.app`;
if (standalone) {
  if (process.arch !== 'arm64') throw new Error('Standalone release currently targets Apple Silicon');
  if (['--session', '--codex-root', '--codex-index'].some(flag => process.argv.includes(flag))) throw new Error('Standalone builds cannot embed personal discovery paths');
  await rm(bundle, { recursive: true, force: true });
}
const releaseFlags = standalone ? ['-O', '-target', `arm64-apple-macos${runtime.minimumMacOS}`, '-file-prefix-map', `${root}=/OnTheWay/`] : [];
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
const result = spawnSync('/usr/bin/xcrun', ['swiftc', ...releaseFlags, '-module-cache-path', `${root}.ontheway/swift-cache`, '-framework', 'AppKit', ...brandSources, ...skinSources, `${root}native/macos/AgentLifecycle.swift`, `${root}native/macos/WindowPlacement.swift`, `${root}native/macos/OnTheWay.swift`, `${root}native/macos/Dashboard.swift`, '-o', `${bundle}/Contents/MacOS/OnTheWay`], { stdio: 'inherit' });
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
<key>CFBundleVersion</key><string>${buildInfo.buildNumber}</string>
<key>CFBundleShortVersionString</key><string>${buildInfo.version}</string>
${standalone ? `<key>LSMinimumSystemVersion</key><string>${runtime.minimumMacOS}</string>` : ''}
<key>LSUIElement</key><false/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>`);
await writeFile(`${bundle}/Contents/Resources/Configuration.json`, JSON.stringify(standalone ? { deployment: 'bundled', schemaVersion: 1 } : { node: process.execPath, server: `${root}src/server.mjs`, connectionFile: connectionPath, sessionFile, codexRoot, codexIndex }, null, 2));
if (standalone) {
  const resources = `${bundle}/Contents/Resources`;
  await bundleNode(root, resources);
  for (const directory of ['src', 'web', 'integrations']) {
    await cp(`${root}${directory}`, `${resources}/service/${directory}`, { recursive: true });
  }
}
await bundleSkins(bundle);
await bundleBrand(bundle);
await writeFile(`${bundle}/Contents/Resources/BuildInfo.json`, JSON.stringify(buildInfo, null, 2) + '\n');
const helper = `${bundle}/Contents/Library/LoginItems/OnTheWayLauncher.app`;
await mkdir(`${helper}/Contents/MacOS`, { recursive: true });
const helperBuild = spawnSync('/usr/bin/xcrun', ['swiftc', ...releaseFlags, '-module-cache-path', `${root}.ontheway/swift-cache`, '-framework', 'AppKit', ...brandSources, `${root}native/macos/AgentLifecycle.swift`, `${root}native/macos/AgentLauncherMain.swift`, '-o', `${helper}/Contents/MacOS/OnTheWayLauncher`], { stdio: 'inherit' });
if (helperBuild.status !== 0) process.exit(helperBuild.status || 1);
await writeFile(`${helper}/Contents/Info.plist`, `<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.ontheway.launcher</string>
<key>CFBundleName</key><string>OnTheWayLauncher</string>
<key>CFBundleDisplayName</key><string>OnTheWay</string>
<key>CFBundleIconFile</key><string>OnTheWay</string>
<key>CFBundleExecutable</key><string>OnTheWayLauncher</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>${buildInfo.buildNumber}</string>
<key>CFBundleShortVersionString</key><string>${buildInfo.version}</string>
<key>LSBackgroundOnly</key><true/>
</dict></plist>`);
await mkdir(`${helper}/Contents/Resources`, { recursive: true });
await copyFile(`${bundle}/Contents/Resources/BuildInfo.json`, `${helper}/Contents/Resources/BuildInfo.json`);
await copyFile(`${bundle}/Contents/Resources/OnTheWay.icns`, `${helper}/Contents/Resources/OnTheWay.icns`);
for (const name of ['LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES']) {
  await copyFile(`${root}${name}`, `${helper}/Contents/Resources/${name}`);
}
// Signing does not register the helper or grant task sharing.
const identity = process.env.ONTHEWAY_SIGN_IDENTITY || '-';
const signed = identity !== '-';
const signTargets = [...(standalone ? [`${bundle}/Contents/Resources/runtime/node`] : []), helper, bundle];
for (const app of signTargets) {
  const options = signed ? ['--timestamp', '--options', 'runtime'] : [];
  if (signed && app.endsWith('/runtime/node')) options.push('--entitlements', `${root}native/macos/Node.entitlements`);
  const sign = spawnSync('/usr/bin/codesign', ['--force', '--sign', identity, ...options, app], { stdio: 'inherit' });
  if (sign.status !== 0) process.exit(sign.status || 1);
}
console.log(`已生成${standalone ? "独立版" : "开发版"}：${bundle}`);
