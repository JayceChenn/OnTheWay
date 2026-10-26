import { skinSources, bundleSkins } from './skin-assets.mjs';
import { brandSources } from './brand-assets.mjs';
import { spawnSync } from 'node:child_process';
import { mkdir } from 'node:fs/promises';
await mkdir('.ontheway/swift-cache', { recursive: true });
const result = spawnSync('/usr/bin/xcrun', ['swiftc', '-module-cache-path', '.ontheway/swift-cache', 'native/macos/WindowPlacement.swift', 'native/macos/PlacementTests.swift', '-o', '.ontheway/placement-tests'], { stdio: 'inherit' });
if (result.status !== 0) process.exit(result.status || 1);
const run = spawnSync('.ontheway/placement-tests', [], { stdio: 'inherit' });
if (run.error || run.signal) console.error(run.error || `Placement tests terminated by ${run.signal}`);
process.exitCode = run.status ?? 1;
if (run.status === 0) {
  const uiBuild = spawnSync('/usr/bin/xcrun', ['swiftc', '-D', 'UI_TEST', '-module-cache-path', '.ontheway/swift-cache', '-framework', 'AppKit', ...brandSources, ...skinSources, 'native/macos/AgentLifecycle.swift', 'native/macos/WindowPlacement.swift', 'native/macos/OnTheWay.swift', 'native/macos/Dashboard.swift', 'native/macos/DashboardTests.swift', 'skins/tests/SkinTests.swift', 'native/macos/UITests.swift', '-o', '.ontheway/ui-tests'], { stdio: 'inherit' });
  if (uiBuild.status !== 0) process.exit(uiBuild.status || 1);
  const uiRun = spawnSync('.ontheway/ui-tests', process.argv.slice(2), { encoding: 'utf8' });
  process.stdout.write(uiRun.stdout || '');
  process.stderr.write(uiRun.stderr || '');
  if (uiRun.error || uiRun.signal) console.error(uiRun.error || `UI tests terminated by ${uiRun.signal}`);
  const finished = uiRun.stdout?.includes(process.argv.includes('--occlusion-only') ? 'Native real occlusion tests passed.' : process.argv.includes('--dashboard-only') ? 'Dashboard startup, lifecycle, all-agent snapshots, completion and virtualized scrolling tests passed.' : 'Native minimize/restore, footer and bidirectional progress animation tests passed.');
  if (uiRun.status === 0 && !finished) console.error('Native UI tests did not finish; run with access to the macOS desktop session.');
  process.exitCode = uiRun.status === 0 && finished ? 0 : (uiRun.status || 1);
}
