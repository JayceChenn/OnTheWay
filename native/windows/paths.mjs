import { homedir } from 'node:os';
import { isAbsolute, join, resolve } from 'node:path';
import { opendir, readdir, realpath } from 'node:fs/promises';

function directories(...values) {
  const paths = new Map();
  for (const value of values) {
    if (!value || !isAbsolute(value)) continue;
    const path = resolve(value);
    paths.set(process.platform === 'win32' ? path.toLowerCase() : path, path);
  }
  return [...paths.values()];
}

export function windowsAgentPaths({ home = homedir(), env = process.env } = {}) {
  const profiles = directories(home, env.USERPROFILE);
  const defaults = name => profiles.map(path => join(path, name));
  const codex = directories(env.CODEX_HOME, ...defaults('.codex'));
  const deepseek = directories(env.DSH_HOME, ...defaults('.dsh'));
  const configs = directories(env.CLAUDE_CONFIG_DIR, ...defaults('.claude'));
  const roaming = directories(env.APPDATA, ...profiles.map(p => join(p, 'AppData', 'Roaming')));
  const local = directories(env.LOCALAPPDATA, ...profiles.map(p => join(p, 'AppData', 'Local')));
  // Called by the Claude observer after consent. A Store package can appear after launch.
  async function metadataRoots() {
    const roots = roaming.map(p => join(p, 'Claude', 'claude-code-sessions'));
    for (const dir of local) {
      const packages = join(dir, 'Packages');
      const entries = await readdir(packages, { withFileTypes: true }).catch(e => {
        if (['ENOENT', 'ENOTDIR', 'EACCES', 'EPERM'].includes(e.code)) return [];
        throw e;
      });
      for (const entry of entries) {
        if (entry.isDirectory() && /^(?:Anthropic(?:PBC)?[.])?Claude_[a-z0-9]+$/i.test(entry.name))
          roots.push(join(packages, entry.name, 'LocalCache', 'Roaming', 'Claude', 'claude-code-sessions'));
      }
    }
    return directories(...roots);
  }
  return {
    codex: { roots: codex.map(p => join(p, 'sessions')) },
    claude: { metadataRoots, projectRoots: configs.map(p => join(p, 'projects')) },
    deepseek: { roots: deepseek.map(p => join(p, 'sessions')) },
  };
}

// Resolve only existing, readable locations. realpath folds Windows junctions.
export async function existingDirectories(paths) {
  const result = [];
  for (const path of paths) {
    try {
      const actual = await realpath(path);
      const handle = await opendir(actual);
      await handle.close();
      result.push(actual);
    } catch (e) {
      if (!['ENOENT', 'ENOTDIR', 'EACCES', 'EPERM', 'ELOOP'].includes(e.code)) throw e;
    }
  }
  return directories(...result);
}
