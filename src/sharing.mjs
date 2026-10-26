import { readFile, stat } from 'node:fs/promises';

export const PLATFORMS = ['codex', 'claude', 'deepseek'];
export async function readSharing(path) {
  try {
    const value = JSON.parse(await readFile(path, 'utf8'));
    if (value.version !== 1 || !Array.isArray(value.sources) || !value.sources.every(source => PLATFORMS.includes(source))) throw new Error('Invalid sharing settings');
    return { version: 1, sources: value.decided === true ? [...new Set(value.sources)] : [], decided: value.decided === true };
  } catch { return { version: 1, sources: [], decided: false }; }
}

// Keep the existing 500ms permission check, but only read/parse changed content.
// Replacement, chmod, removal and access failures all invalidate the cache.
export function createSharingReader(path, { statFile = stat, read = readSharing } = {}) {
  let stamp, cached;
  return async () => {
    try {
      const info = await statFile(path);
      if (!info.isFile() || info.size > 16384) throw new Error('Invalid sharing file');
      const next = `${info.dev}:${info.ino}:${info.size}:${info.mtimeMs}:${info.ctimeMs}`;
      if (next !== stamp) { cached = await read(path); stamp = next; }
      return cached;
    } catch {
      stamp = undefined; cached = undefined;
      return { version: 1, sources: [], decided: false };
    }
  };
}
