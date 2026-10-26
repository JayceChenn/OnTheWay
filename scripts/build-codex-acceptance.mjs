import { skinSources, bundleSkins } from './skin-assets.mjs';
import { brandSources, bundleBrand } from './brand-assets.mjs';
import { mkdir, writeFile } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { resolve } from 'node:path';

const bundle = resolve('.ontheway/testing/OnTheWayCodexTest.app');
await mkdir(`${bundle}/Contents/MacOS`, { recursive: true });
await mkdir('.ontheway/swift-cache', { recursive: true });
const build = spawnSync('/usr/bin/xcrun', ['swiftc', '-D', 'UI_TEST', '-module-cache-path', '.ontheway/swift-cache', '-framework', 'AppKit', ...brandSources, ...skinSources, 'native/macos/AgentLifecycle.swift', 'native/macos/WindowPlacement.swift', 'native/macos/OnTheWay.swift', 'native/macos/Dashboard.swift', 'native/macos/CodexAcceptance.swift', '-o', `${bundle}/Contents/MacOS/OnTheWayCodexTest`], { stdio: 'inherit' });
if (build.status !== 0) process.exit(build.status || 1);
await writeFile(`${bundle}/Contents/Info.plist`, `<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>dev.ontheway.codex-test</string>
<key>CFBundleName</key><string>OnTheWayCodexTest</string>
<key>CFBundleExecutable</key><string>OnTheWayCodexTest</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>OnTheWay</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>`);
await bundleSkins(bundle);
await bundleBrand(bundle);
console.log(bundle);
