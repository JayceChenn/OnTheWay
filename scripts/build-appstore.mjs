import { bundleNode, runtime } from './node-runtime.mjs';
import { skinSources, bundleSkins } from './skin-assets.mjs';
import { brandSources, bundleBrand } from './brand-assets.mjs';
import { readBuildInfo } from './build-info.mjs';
import { mkdir, writeFile, copyFile, cp, rm, mkdtemp } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { join } from 'node:path';
import { tmpdir } from 'node:os';

// Mac App Store build. Independent of build-macos.mjs / package-macos.mjs: own output
// folder, bundle IDs, -D APPSTORE, sandbox entitlements and an installer .pkg.
//
// Local test (ad-hoc, sandboxed):  node scripts/build-appstore.mjs
// Release (requires full Xcode):
//   ONTHEWAY_TEAM_ID=ABCDE12345
//   ONTHEWAY_APPSTORE_SIGN_IDENTITY="Apple Distribution: …"
//   ONTHEWAY_APPSTORE_INSTALLER_IDENTITY="3rd Party Mac Developer Installer: …"
//   ONTHEWAY_APPSTORE_PROFILE=…/OnTheWay.provisionprofile
//   ONTHEWAY_APPSTORE_LAUNCHER_PROFILE=…/OnTheWayLauncher.provisionprofile

if (process.platform !== 'darwin' || process.arch !== 'arm64') throw new Error('App Store builds currently target Apple Silicon macOS');
const root = fileURLToPath(new URL('../', import.meta.url));
const buildInfo = await readBuildInfo(root);
const env = process.env;
const identity = env.ONTHEWAY_APPSTORE_SIGN_IDENTITY || '-';
const release = identity !== '-';
const teamID = env.ONTHEWAY_TEAM_ID || (release ? '' : 'LOCALTEST0');
if (!/^[A-Z0-9]{10}$/.test(teamID)) throw new Error('Set ONTHEWAY_TEAM_ID to your 10-character Apple Team ID');
if (release && (!env.ONTHEWAY_APPSTORE_PROFILE || !env.ONTHEWAY_APPSTORE_LAUNCHER_PROFILE)) throw new Error('Release builds need both provisioning profiles');
if (release && buildInfo.sourceDirty) throw new Error('Commit source changes before building an App Store release');

const ids = { main: 'dev.ontheway.mac', launcher: 'dev.ontheway.mac.launcher' };
const group = `${teamID}.dev.ontheway.mac`;
const output = join(root, 'dist/appstore');
const bundle = join(output, 'OnTheWay.app');
const resources = join(bundle, 'Contents/Resources');
const helper = join(bundle, 'Contents/Library/LoginItems/OnTheWayLauncher.app');

const run = (command, args, options = {}) => {
  const result = spawnSync(command, args, { stdio: 'inherit', ...options });
  if (result.error || result.status !== 0) throw result.error || new Error(`${command} ${args[0] ?? ''} failed (${result.status})`);
  return result;
};
const read = (command, args) => {
  const result = spawnSync(command, args, { encoding: 'utf8' });
  return result.status === 0 ? result.stdout.trim() : null;
};

// App Store Connect rejects uploads without toolchain metadata (ITMS-90534).
const xcode = read('/usr/bin/xcodebuild', ['-version']);
if (release && !xcode) throw new Error('Install Xcode and select it with xcode-select; Command Line Tools alone cannot produce an uploadable build');
const toolchain = xcode ? {
  DTXcode: xcode.match(/Xcode (\d+)\.(\d+)(?:\.(\d+))?/).slice(1).map((v, i) => i === 0 ? v.padStart(2, '0') : (v || '0')).join('').padEnd(4, '0').slice(0, 4),
  DTXcodeBuild: xcode.match(/Build version (\S+)/)[1],
  DTSDKName: `macosx${read('/usr/bin/xcrun', ['--sdk', 'macosx', '--show-sdk-version'])}`,
  DTSDKBuild: read('/usr/bin/xcrun', ['--sdk', 'macosx', '--show-sdk-build-version']),
  DTPlatformName: 'macosx',
  DTPlatformVersion: read('/usr/bin/xcrun', ['--sdk', 'macosx', '--show-sdk-version']),
  DTPlatformBuild: read('/usr/bin/xcrun', ['--sdk', 'macosx', '--show-sdk-build-version']),
  DTCompiler: 'com.apple.compilers.llvm.clang.1_0',
  BuildMachineOSBuild: read('/usr/bin/sw_vers', ['-buildVersion']),
} : {};

const plist = entries => `<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
${Object.entries(entries).map(([key, value]) => `<key>${key}</key>${
    typeof value === 'boolean' ? `<${value}/>`
    : Array.isArray(value) ? `<array>${value.map(v => `<string>${v}</string>`).join('')}</array>`
    : `<string>${value}</string>`}`).join('\n')}
</dict></plist>
`;
const infoPlist = (id, name, executable, extra) => plist({
  CFBundleIdentifier: id, CFBundleName: name, CFBundleDisplayName: 'OnTheWay', CFBundleExecutable: executable,
  CFBundlePackageType: 'APPL', CFBundleIconFile: 'OnTheWay', CFBundleInfoDictionaryVersion: '6.0',
  CFBundleVersion: String(buildInfo.buildNumber), CFBundleShortVersionString: buildInfo.version,
  LSMinimumSystemVersion: runtime.minimumMacOS, NSHighResolutionCapable: true, OnTheWayAppGroup: group,
  CFBundleSupportedPlatforms: ['MacOSX'], ...toolchain, ...extra,
});
const swift = (sources, out) => run('/usr/bin/xcrun', ['swiftc', '-O', '-D', 'APPSTORE', '-target', `arm64-apple-macos${runtime.minimumMacOS}`,
  '-file-prefix-map', `${root}=/OnTheWay/`, '-module-cache-path', join(root, '.ontheway/swift-cache'), '-framework', 'AppKit', ...sources, '-o', out]);

await rm(output, { recursive: true, force: true });
await mkdir(join(bundle, 'Contents/MacOS'), { recursive: true });
await mkdir(resources, { recursive: true });
await mkdir(join(helper, 'Contents/MacOS'), { recursive: true });
await mkdir(join(helper, 'Contents/Resources'), { recursive: true });
await mkdir(join(root, '.ontheway/swift-cache'), { recursive: true });

const sandbox = join(root, 'appstore/AppStoreSandbox.swift');
const lifecycle = join(root, 'native/macos/AgentLifecycle.swift');
swift([...brandSources, ...skinSources.filter(path => !path.endsWith('/MilkFrogSpriteSkin.swift')), sandbox, lifecycle, ...['WindowPlacement', 'OnTheWay', 'Dashboard'].map(n => join(root, `native/macos/${n}.swift`))],
  join(bundle, 'Contents/MacOS/OnTheWay'));
swift([...brandSources, sandbox, lifecycle, join(root, 'native/macos/AgentLauncherMain.swift')], join(helper, 'Contents/MacOS/OnTheWayLauncher'));

await writeFile(join(bundle, 'Contents/Info.plist'), infoPlist(ids.main, 'OnTheWay', 'OnTheWay', {
  LSApplicationCategoryType: 'public.app-category.developer-tools', LSUIElement: false,
  ITSAppUsesNonExemptEncryption: false, NSHumanReadableCopyright: 'Copyright © 2026 0xJayceChen',
}));
await writeFile(join(helper, 'Contents/Info.plist'), infoPlist(ids.launcher, 'OnTheWayLauncher', 'OnTheWayLauncher', { LSBackgroundOnly: true }));
await writeFile(join(resources, 'Configuration.json'), JSON.stringify({ deployment: 'appstore', schemaVersion: 1 }, null, 2));
await bundleNode(root, resources);
for (const directory of ['src', 'web', 'integrations']) await cp(join(root, directory), join(resources, 'service', directory), { recursive: true });
await mkdir(join(resources, 'service/appstore'), { recursive: true });
await copyFile(join(root, 'appstore/service.mjs'), join(resources, 'service/appstore/service.mjs'));
await copyFile(join(root, 'appstore/PrivacyInfo.xcprivacy'), join(resources, 'PrivacyInfo.xcprivacy'));
await bundleSkins(bundle, { appStore: true });
await bundleBrand(bundle);
await writeFile(join(resources, 'BuildInfo.json'), JSON.stringify({ ...buildInfo, distribution: 'mac-app-store' }, null, 2) + '\n');
for (const name of ['BuildInfo.json', 'OnTheWay.icns', 'LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES']) await copyFile(join(resources, name), join(helper, 'Contents/Resources', name));
if (release) {
  await copyFile(env.ONTHEWAY_APPSTORE_PROFILE, join(bundle, 'Contents/embedded.provisionprofile'));
  await copyFile(env.ONTHEWAY_APPSTORE_LAUNCHER_PROFILE, join(helper, 'Contents/embedded.provisionprofile'));
}

// Inner code first. Node inherits the app's sandbox, including folders the user grants.
const entitlements = await mkdtemp(join(tmpdir(), 'ontheway-appstore-'));
const sign = async (path, keys) => {
  const file = join(entitlements, `${path.split('/').at(-1)}.entitlements`);
  await writeFile(file, plist(keys));
  run('/usr/bin/codesign', ['--force', '--sign', identity, ...(release ? ['--timestamp'] : []), '--entitlements', file, path]);
};
const applicationIdentifier = id => release ? { 'com.apple.application-identifier': `${teamID}.${id}`, 'com.apple.developer.team-identifier': teamID } : {};
try {
  await sign(join(resources, 'runtime/node'), { 'com.apple.security.app-sandbox': true, 'com.apple.security.inherit': true });
  await sign(helper, { 'com.apple.security.app-sandbox': true, 'com.apple.security.application-groups': [group], ...applicationIdentifier(ids.launcher) });
  await sign(bundle, {
    'com.apple.security.app-sandbox': true,
    'com.apple.security.network.client': true, 'com.apple.security.network.server': true,
    'com.apple.security.files.user-selected.read-only': true, 'com.apple.security.files.bookmarks.app-scope': true,
    'com.apple.security.application-groups': [group], ...applicationIdentifier(ids.main),
  });
} finally { await rm(entitlements, { recursive: true, force: true }); }
run('/usr/bin/codesign', ['--verify', '--deep', '--strict', bundle]);

if (env.ONTHEWAY_APPSTORE_INSTALLER_IDENTITY) {
  const pkg = join(output, `OnTheWay-${buildInfo.version}-${buildInfo.buildNumber}-AppStore.pkg`);
  run('/usr/bin/productbuild', ['--component', bundle, '/Applications', '--sign', env.ONTHEWAY_APPSTORE_INSTALLER_IDENTITY, pkg]);
  console.log(`App Store package: ${pkg}\nUpload it with Transporter, or: xcrun altool --upload-package …`);
}
console.log(`${release ? 'App Store release' : 'Local sandbox test'} build: ${bundle}`);
