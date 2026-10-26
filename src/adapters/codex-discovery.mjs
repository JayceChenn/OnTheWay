import { readdir, readFile, stat } from 'node:fs/promises';
import { join } from 'node:path';
import { watchCodexSession, readCodexMetadata, isCodexSubagent } from './codex-session.mjs';
import { observeFiles } from './observe-files.mjs';

export async function readTitles(path) {
  const titles = new Map();
  if (!path) return titles;
  try {
    if ((await stat(path)).size > 8_000_000) return titles;
    for (const line of (await readFile(path, 'utf8')).split('\n')) {
      try {
        const row = JSON.parse(line);
        if (typeof row.id === 'string' && typeof row.thread_name === 'string') titles.set(row.id, row.thread_name);
      } catch { /* Skip partial index records. */ }
    }
  } catch { /* Titles are optional; session observation can continue. */ }
  return titles;
}

/** Explicit opt-in directory discovery. Only recent rollout files, never auth/config databases. */
export async function watchCodexDirectory({ root, index, selected, scanInterval = 5000, limit = 32, metadataCacheLimit = 1024 }, store) {
  let titles = new Map();
  const watchers = new Map();
  const progress = new Map();
  const report = () => {
    const states = [...progress.values()];
    store.loading?.({ status: states.some(s => s.status === 'error') ? 'error' : states.every(s => s.status === 'ready') ? 'ready' : 'loading',
      progress: states.length ? states.reduce((sum, s) => sum + s.progress, 0) / states.length : 1 });
  };
  let closed = false;
  let scanning = false;
  let scanFailed = false;
  let titleStamp;
  const kinds = new Map();
  const cacheLimit = Math.max(1, Math.min(4096, metadataCacheLimit));
  const rememberKind = (path, kind) => {
    kinds.delete(path); kinds.set(path, kind);
    while (kinds.size > cacheLimit) kinds.delete(kinds.keys().next().value);
  };
  const add = async path => {
    if (watchers.has(path)) return;
    try { watchers.set(path, await watchCodexSession(path, store, { getTitle: id => titles.get(id), onProgress: state => { progress.set(path, state); if (!scanning) report(); } })); }
    catch (error) {
      if (error.code === 'ENOENT') progress.delete(path);
      else progress.set(path, { status: 'error', progress: 0 });
    }
  };
  async function scan() {
    if (scanning || closed) return;
    scanning = true;
    try {
      scanFailed = false;
      const info = index ? await stat(index).catch(() => null) : null;
      const stamp = info ? `${info.ino}:${info.mtimeMs}:${info.size}` : '';
      if (stamp !== titleStamp) { titles = await readTitles(index); titleStamp = stamp; }
      if (!root) {
        if (selected) { if (!progress.has(selected)) progress.set(selected, { status: 'loading', progress: 0 }); await add(selected); }
        report(); return;
      }
      const names = (await readdir(root, { recursive: true }).catch(error => { if (error.code === 'ENOENT') return []; throw error; })).filter(name => /rollout-.*\.jsonl$/.test(name));
      // Scan metadata, not contents, to identify the 32 most recently active sessions.
      const inspect = async name => {
        const path = join(root, name);
        try { return { path, modified: (await stat(path)).mtimeMs }; }
        catch (error) { if (error.code === 'ENOENT') return null; throw error; }
      };
      const files = [];
      // Bound concurrent fs requests even with years of historical sessions.
      for (let i = 0; i < names.length; i += 16) files.push(...await Promise.all(names.slice(i, i + 16).map(inspect)));
      const candidates = files.filter(Boolean).sort((a, b) => b.modified - a.modified);
      const recent = [];
      const unresolved = new Set();
      const existing = new Set(files.filter(Boolean).map(file => file.path));
      for (const path of kinds.keys()) if (!existing.has(path)) kinds.delete(path);
      for (const file of candidates) {
        if (!kinds.has(file.path)) {
          try {
            const meta = await readCodexMetadata(file.path);
            // Partial metadata is retried on the next scan.
            if (!meta) { unresolved.add(file.path); progress.set(file.path, { status: 'loading', progress: 0 }); continue; }
            rememberKind(file.path, !isCodexSubagent(meta));
          } catch (error) {
            if (error.code !== 'ENOENT') { unresolved.add(file.path); progress.set(file.path, { status: 'error', progress: 0 }); }
            continue;
          }
        } else rememberKind(file.path, kinds.get(file.path));
        if (kinds.get(file.path)) recent.push(file);
        if (recent.length >= limit) break;
      }
      // A quiet multi-day task must not disappear just because its file is older
      // than the discovery window. Retain live observers while the file exists.
      const live = [...watchers].filter(([path, stop]) => existing.has(path) && stop.isLive?.()).map(([path]) => path);
      const keep = new Set([selected, ...recent.map(file => file.path), ...unresolved, ...live]);
      for (const path of progress.keys()) if (!keep.has(path)) progress.delete(path);
      for (const [path, close] of watchers) if (!keep.has(path)) {
        if (!existing.has(path)) await close.refresh();
        await close(); watchers.delete(path); progress.delete(path);
      }
      for (const path of keep) if (path && !progress.has(path)) progress.set(path, { status: 'loading', progress: 0 });
      if (selected) await add(selected);
      for (const file of recent) await add(file.path);
    } catch { scanFailed = true; store.loading?.({ status: 'error', progress: 0 }); return; }
    finally { scanning = false; }
    report();
  }
  const observer = await observeFiles({ paths: [root, index], recursive: true, scan, interval: scanInterval,
    acceptEvent: (path, event, name) => path === index || event === 'rename' || !name || !kinds.has(join(root, String(name))) });
  const stop = async () => {
    closed = true; await observer(); await Promise.all([...watchers.values()].map(close => close()));
    watchers.clear(); progress.clear(); kinds.clear(); titles.clear();
  };
  stop.diagnostics = () => ({ watchedSessions: watchers.size, metadataEntries: kinds.size });
  stop.refresh = async () => {
    await observer.refresh();
    const ready = await Promise.all([...watchers.values()].map(watcher => watcher.refresh()));
    return !scanFailed && ready.every(Boolean) && [...progress.values()].every(state => state.status === 'ready');
  };
  return stop;
}
