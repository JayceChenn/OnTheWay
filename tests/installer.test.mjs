import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, mkdir, writeFile, readFile, access, readdir, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createHash } from 'node:crypto';
import { spawnSync } from 'node:child_process';

const installer = fileURLToPath(new URL('../scripts/install-macos.sh', import.meta.url));
const filename = 'OnTheWay-0.1.0-macOS-arm64.zip';
// Exercise installation control flow in a temporary HOME. No real network,
// Gatekeeper changes, application launches, or app bundles are used.
const harness = String.raw`
source "$OTW_INSTALL_TEST_SCRIPT"
uname() { if [[ "$1" == -s ]]; then printf '%s\n' "${'$'}{OTW_INSTALL_TEST_OS:-Darwin}"; else printf 'arm64\n'; fi; }
sw_vers() { printf '%s\n' "${'$'}{OTW_INSTALL_TEST_VERSION:-13.5}"; }
sysctl() { printf '1\n'; }
curl() {
  printf 'download\n' >> "$OTW_INSTALL_TEST_TRACE"
  [[ "${'$'}{OTW_INSTALL_TEST_DOWNLOAD_FAIL:-0}" == 0 ]] || return 22
  local arg url=''
  for arg in "$@"; do if [[ "$arg" == https://* ]]; then url="$arg"; fi; done
  cp "$OTW_INSTALL_TEST_FIXTURES/$(basename "$url")" "${'$'}{@: -1}"
}
unzip() { printf '%s\n' "${'$'}{OTW_INSTALL_TEST_ENTRY:-OnTheWay.app/Contents/Info.plist}"; }
ditto() {
  if [[ "$1" == -x ]]; then cp -R "$OTW_INSTALL_TEST_FIXTURES/app" "$4/OnTheWay.app";
  else cp -R "$1" "$2"; fi
}
codesign() { printf 'codesign\n' >> "$OTW_INSTALL_TEST_TRACE"; [[ "${'$'}{OTW_INSTALL_TEST_SIGNATURE_FAIL:-0}" == 0 ]]; }
spctl() { printf 'spctl\n' >> "$OTW_INSTALL_TEST_TRACE"; [[ "${'$'}{OTW_INSTALL_TEST_GATEKEEPER_FAIL:-0}" == 0 ]]; }
open() { printf 'open\n' >> "$OTW_INSTALL_TEST_TRACE"; }
existing_app() {
  if [[ -e "$HOME/Applications/OnTheWay.app" ]]; then printf '%s\n' "$HOME/Applications/OnTheWay.app"; fi
}
main
`;

async function run(t, options = {}) {
  const root = await mkdtemp(join(tmpdir(), 'ontheway-installer-test-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  const fixtures = join(root, 'fixtures'), home = join(root, 'home'), temp = join(root, 'tmp');
  await mkdir(join(fixtures, 'app/Contents/MacOS'), { recursive: true });
  await mkdir(home); await mkdir(temp);
  await writeFile(join(fixtures, 'app/Contents/Info.plist'), '<plist/>');
  const zip = Buffer.from('synthetic archive; unpacking is mocked');
  const hash = createHash('sha256').update(zip).digest('hex');
  await writeFile(join(fixtures, filename), options.corrupt ? 'corrupt archive' : zip);
  await writeFile(join(fixtures, 'SHA256SUMS'), options.sums ?? `${hash}  ${filename}\n`);
  const destination = join(home, 'Applications/OnTheWay.app');
  if (options.installed) {
    await mkdir(destination, { recursive: true });
    await writeFile(join(destination, 'keep'), 'existing installation');
  }
  const trace = join(root, 'trace');
  await writeFile(trace, '');
  const result = spawnSync('bash', ['-c', harness], {
    encoding: 'utf8', timeout: 15000,
    env: { ...process.env, HOME: home, TMPDIR: temp,
      OTW_INSTALL_TEST_SCRIPT: installer, OTW_INSTALL_TEST_FIXTURES: fixtures,
      OTW_INSTALL_TEST_TRACE: trace, ...options.env },
  });
  assert.equal(result.error, undefined);
  const exists = await access(destination).then(() => true, () => false);
  return { ...result, exists, destination, trace: await readFile(trace, 'utf8'), tempFiles: await readdir(temp) };
}

test('installer validates, installs into user Applications, then opens the app', async t => {
  const r = await run(t);
  assert.equal(r.status, 0, r.stderr);
  assert.equal(r.exists, true);
  assert.match(r.trace, /codesign\nspctl\nopen\n$/);
  assert.match(r.stdout, /Choose task-sharing permissions yourself/);
  assert.deepEqual(r.tempFiles, []);
});

test('installer leaves existing installations unchanged without downloading', async t => {
  const r = await run(t, { installed: true });
  assert.equal(r.status, 0, r.stderr);
  assert.equal(await readFile(join(r.destination, 'keep'), 'utf8'), 'existing installation');
  assert.equal(r.trace, '');
});

for (const [name, options, message] of [
  ['unsupported OS', { env: { OTW_INSTALL_TEST_OS: 'Linux' } }, /Requires macOS/],
  ['older macOS', { env: { OTW_INSTALL_TEST_VERSION: '13.4' } }, /13.5 or later/],
  ['unavailable release', { env: { OTW_INSTALL_TEST_DOWNLOAD_FAIL: '1' } }, /Cannot download a published release/],
  ['checksum mismatch', { corrupt: true }, /SHA-256 mismatch/],
  ['missing checksum entry', { sums: 'not a checksum\n' }, /exactly one/],
  ['archive traversal', { env: { OTW_INSTALL_TEST_ENTRY: 'OnTheWay.app/../escape' } }, /Unexpected installation archive paths/],
  ['invalid signature', { env: { OTW_INSTALL_TEST_SIGNATURE_FAIL: '1' } }, /integrity verification failed/],
  ['Gatekeeper rejection', { env: { OTW_INSTALL_TEST_GATEKEEPER_FAIL: '1' } }, /macOS did not accept/],
]) {
  test(`installer stops before installation on ${name}`, async t => {
    const r = await run(t, options);
    assert.notEqual(r.status, 0);
    assert.match(r.stderr, message);
    assert.equal(r.exists, false);
    assert.doesNotMatch(r.trace, /open/);
    assert.deepEqual(r.tempFiles, []);
  });
}
