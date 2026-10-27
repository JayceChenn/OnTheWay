import { readFile, realpath } from 'node:fs/promises';
import { spawnSync } from 'node:child_process';
import { resolve } from 'node:path';

export function validateVersion({ version, buildNumber }) {
  if (!/^(0|[1-9]\d{0,3})\.(0|[1-9]\d?)\.(0|[1-9]\d?)$/.test(version ?? '')) {
    throw new Error('package.json version must be a numeric macOS major.minor.patch version');
  }
  if (!Number.isInteger(buildNumber) || buildNumber < 1 || buildNumber > 9999) {
    throw new Error('package.json buildNumber must be an integer between 1 and 9999');
  }
  return { version, buildNumber: String(buildNumber) };
}

export async function readBuildInfo(root) {
  const version = validateVersion(JSON.parse(await readFile(resolve(root, 'package.json'), 'utf8')));
  const git = args => spawnSync('git', ['-C', root, ...args], { encoding: 'utf8' });
  const top = git(['rev-parse', '--show-toplevel']);
  if (top.status !== 0 || await realpath(top.stdout.trim()) !== await realpath(root)) {
    return { schemaVersion: 1, ...version, sourceCommit: null, sourceDirty: null };
  }
  const head = git(['rev-parse', '--verify', 'HEAD']);
  const status = git(['status', '--porcelain', '--untracked-files=normal']);
  if (head.status !== 0 || status.status !== 0 || !/^[a-f0-9]{40,64}$/.test(head.stdout.trim())) {
    throw new Error('Cannot determine build source revision');
  }
  return { schemaVersion: 1, ...version, sourceCommit: head.stdout.trim(), sourceDirty: status.stdout.trim().length > 0 };
}
