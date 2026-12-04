import { mkdir, readFile, unlink, writeFile } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { createApp } from '../../src/server.mjs';
import { TaskStore } from '../../src/core/store.mjs';
import { createSharingReader, PLATFORMS } from '../../src/sharing.mjs';
import { watchCodexDirectory } from '../../src/adapters/codex-discovery.mjs';
import { watchClaudeDesktop } from '../../src/adapters/claude-desktop.mjs';
import { watchDeepSeekDesktop } from '../../src/adapters/deepseek-desktop.mjs';
import { existingDirectories, windowsAgentPaths } from './paths.mjs';

const watch = { codex: watchCodexDirectory, claude: watchClaudeDesktop, deepseek: watchDeepSeekDesktop };

async function locations(source, paths) {
  if (source === 'claude') {
    const metadata = await existingDirectories(await paths.claude.metadataRoots());
    const projects = await existingDirectories(paths.claude.projectRoots);
    return metadata.flatMap(root => projects.map(project => ({ root, projects: project })));
  }
  const roots = await existingDirectories(paths[source].roots);
  return roots.map(root => source === 'codex'
    ? { root, index: join(dirname(root), 'session_index.jsonl') } : { root });
}

export async function startWindowsServer(directory, options) {
  const paths = windowsAgentPaths(options);
  const consent = createSharingReader(join(directory, 'sharing.json'));
  const connection = join(directory, 'connection.json');
  const readers = new Map();
  const hooks = new TaskStore();
  // Keep the last known result while an older duplicate remains on disk.
  const terminalCopies = new Map();
  let allowed = new Set(), closing = false, nextDiscovery = 0, pending = Promise.resolve();
  const states = Object.fromEntries(PLATFORMS.map(id => [id, { status: 'disabled', progress: 0 }]));

  // Independent readers cannot close or rewind a session still present in another location.
  function snapshot() {
    const rows = new Map();
    const duplicates = new Set();
    function add(task) {
      const old = rows.get(task.key);
      if (old) duplicates.add(task.key);
      if (!old || (old.status === 'closed' && task.status !== 'closed') ||
          (task.status !== 'closed' && (task.updatedAt > old.updatedAt ||
           (task.updatedAt === old.updatedAt && ['completed', 'stopped', 'failed'].includes(task.status))))) rows.set(task.key, task);
    }
    for (const reader of readers.values()) {
      if (allowed.has(reader.source) && reader.ready) reader.store.snapshot().forEach(add);
    }
    hooks.snapshot().forEach(add);
    for (const [key, result] of terminalCopies) {
      const task = rows.get(key);
      if (!task || task.status === 'closed' || task.updatedAt > result.updatedAt) terminalCopies.delete(key);
      else rows.set(key, result);
    }
    for (const key of duplicates) {
      const task = rows.get(key);
      if (['completed', 'stopped', 'failed'].includes(task.status)) terminalCopies.set(key, task);
    }
    return [...rows.values()].sort((a, b) => a.startedAt - b.startedAt || a.key.localeCompare(b.key));
  }

  function sync(force = false, refresh = false) {
    const run = async () => {
      if (closing) return;
      const grant = new Set((await consent()).sources);
      const changed = PLATFORMS.some(id => grant.has(id) !== allowed.has(id));
      allowed = grant;
      if (!force && !changed && Date.now() < nextDiscovery) return;
      nextDiscovery = Date.now() + 3000;
      for (const source of PLATFORMS) {
        const configs = allowed.has(source) ? await locations(source, paths) : [];
        const keep = new Set(configs.map(config => JSON.stringify([source, config])));
        for (const [key, reader] of readers) {
          if (reader.source === source && !keep.has(key)) {
            readers.delete(key);
            await reader.stop();
          }
        }
        if (!allowed.has(source)) {
          hooks.clearSource(source);
          states[source] = { status: 'disabled', progress: 0 };
          continue;
        }
        let usable = false;
        for (const config of configs) {
          const key = JSON.stringify([source, config]);
          let reader = readers.get(key);
          if (!reader) {
            reader = { source, store: new TaskStore(), ready: false };
            const store = reader.store;
            reader.stop = await watch[source](config, {
              loading: state => { reader.ready = state.status === 'ready'; },
              ingest: event => { if (allowed.has(source) && store.ingest(event)) app.queuePublish(); },
              setTitle: (...args) => { if (store.setTitle(...args)) app.queuePublish(); },
            });
            readers.set(key, reader);
          }
          if (refresh) reader.ready = await reader.stop.refresh();
          usable ||= reader.ready;
        }
        states[source] = { status: !configs.length || usable ? 'ready' : 'loading', progress: !configs.length || usable ? 1 : 0 };
      }
      if (changed || force) app.queuePublish();
    };
    pending = pending.then(run, run);
    return pending;
  }

  function ingest(event) {
    // A hook and a transcript for the same session contribute to the same estimator.
    const matching = [...readers.values()].find(r => r.source === event.source &&
      r.store.tasks.has(event.source + ':' + event.sessionId));
    return (matching?.store ?? hooks).ingest(event);
  }
  const app = createApp({ store: { snapshot, ingest },
    isAllowed: id => allowed.has(id), getSources: () => states,
    refreshSources: async () => { await sync(true, true); return states; } });
  await new Promise((ok, fail) => { app.server.once('error', fail); app.server.listen(0, '127.0.0.1', ok); });
  const url = 'http://127.0.0.1:' + app.server.address().port;
  let timer;
  async function close() {
    closing = true;
    clearInterval(timer);
    await pending.catch(() => {});
    await Promise.all([...readers.values()].map(r => r.stop()));
    readers.clear();
    await app.close();
    if (await readFile(connection, 'utf8').then(x => JSON.parse(x).token === app.token, () => false))
      await unlink(connection);
  }
  try {
    await mkdir(directory, { recursive: true });
    await writeFile(connection, JSON.stringify({ url, token: app.token }), { mode: 0o600 });
    await sync(true);
    let checking = false;
    timer = setInterval(() => {
      if (!checking) { checking = true; sync().catch(() => {}).finally(() => { checking = false; }); }
    }, 500);
    timer.unref();
    return { ...app, url, reloadSharing: () => sync(true), close };
  } catch (error) { await close(); throw error; }
}
