import { readdir, readFile, stat, open } from 'node:fs/promises';
import { join } from 'node:path';
import { homedir } from 'node:os';
import { observeFiles, withReadBudget } from './observe-files.mjs';

export const claudeDesktopPaths = () => ({
  root: join(homedir(), 'Library/Application Support/Claude/claude-code-sessions'),
  projects: join(homedir(), '.claude/projects'),
});
const uuid = /^[a-f0-9-]{36}$/i;
const timestamp = value => typeof value === 'number' ? value : Date.parse(value);

/** Local Desktop Code records observed on 2026-10-24. No prompts, responses,
 * reasoning, commands, results, credentials or API request payloads are retained. */
export class ClaudeDesktopParser {
  constructor(meta) { this.meta = meta; this.started = false; }
  parse(row, offset) {
    if (!row || row.sessionId !== this.meta.cliSessionId || row.isSidechain || row.entrypoint !== 'claude-desktop') return [];
    const at = timestamp(row.timestamp);
    if (!Number.isSafeInteger(at) || at > Date.now() + 60_000) return [];
    const identity = typeof row.uuid === 'string' ? row.uuid.slice(0, 80) : `${offset}:${at}`;
    const base = { id: `desktop:${this.meta.cliSessionId}:${identity}`, source: 'claude', sessionId: this.meta.sessionId, at };
    const make = (type, fields = {}, suffix = type) => ({ ...base, id: `${base.id}:${suffix}`, type, ...fields });
    const content = row.message?.content;
    const blocks = Array.isArray(content) ? content : [];
    if (row.type === 'user' && !row.isMeta && !blocks.some(b => b.type === 'tool_result')) {
      if (typeof content !== 'string' && !blocks.some(b => b.type === 'text' || b.type === 'image')) return [];
      this.started = true;
      return [make('start', { title: this.meta.title || 'Claude 桌面任务', detail: '桌面会话收到新输入' })];
    }
    const events = [];
    if (!this.started) {
      const start = timestamp(this.meta.latestUserFrameAt);
      if (!Number.isSafeInteger(start) || start > at) return [];
      this.started = true;
      events.push({ ...make('start', { title: this.meta.title || 'Claude 桌面任务' }, 'resume'), at: start });
    }
    if (row.type === 'assistant') {
      for (const [i, block] of blocks.entries()) {
        if (block.type !== 'tool_use' || typeof block.id !== 'string' || typeof block.name !== 'string') continue;
        const tool = block.name.slice(0, 200), toolId = block.id.slice(0, 200);
        events.push(make('tool-start', { tool, toolId }, `tool${i}`));
        if (['AskUserQuestion', 'ExitPlanMode'].includes(tool)) events.push(make('waiting', { detail: '等待用户输入或确认' }, `waiting${i}`));
        if (tool === 'TodoWrite' && Array.isArray(block.input?.todos) && block.input.todos.length <= 100) {
          const plan = block.input.todos.map((step, j) => ({ id: String(j), label: `步骤 ${j + 1}`, status: step.status }));
          if (plan.every(s => ['pending', 'in_progress', 'completed'].includes(s.status))) events.push(make('plan', { plan }, `plan${i}`));
        }
      }
      if (row.isApiErrorMessage) events.push(make('failed'));
      else if (row.message?.stop_reason === 'end_turn' && blocks.some(b => b.type === 'text')) events.push(make('stopped'));
      else if (!events.length) events.push(make(row.isApiErrorMessage ? 'failed' : 'activity'));
    }
    if (row.type === 'user') {
      for (const [i, block] of blocks.entries()) if (block.type === 'tool_result' && typeof block.tool_use_id === 'string') {
        events.push(make('tool-end', { toolId: block.tool_use_id.slice(0, 200) }, `result${i}`));
      }
    }
    if (row.type === 'system' && row.subtype === 'stop_hook_summary' && !row.preventedContinuation) events.push(make('stopped'));
    return events;
  }
}

async function metadataFiles(root) {
  const result = [];
  const list = async path => {
    try { return await readdir(path, { withFileTypes: true }); }
    catch (error) { if (error.code === 'ENOENT') return []; throw error; }
  };
  // Only the known account/account/local_*.json layout; never traverse auth/storage caches.
  for (const org of await list(root)) {
    if (!org.isDirectory()) continue;
    for (const account of await list(join(root, org.name))) {
      if (!account.isDirectory()) continue;
      const folder = join(root, org.name, account.name);
      for (const file of await list(folder)) {
        if (file.isFile() && /^local_[a-f0-9-]{36}\.json$/i.test(file.name)) result.push(join(folder, file.name));
      }
    }
  }
  return result;
}

export async function watchClaudeDesktop(options, store) {
  const { root, projects, interval = 5000, limit = 32 } = { ...claudeDesktopPaths(), ...options };
  const sessions = new Map(), metadata = new Map();
  let verifiedScan = false;
  const emit = event => { try { store.ingest(event); } catch { /* Unknown schema must not stop other sessions. */ } };
  const closeSession = async (id, state, removed = false) => {
    if (removed) emit({ id: `desktop:removed:${id}:${Date.now()}`, source: 'claude', sessionId: id, at: Date.now(), type: 'closed' });
    await state.file.close(); sessions.delete(id);
  };
  async function scan() {
    let unavailable = false;
    const paths = await metadataFiles(root);
    for (const path of metadata.keys()) if (!paths.includes(path)) metadata.delete(path);
    for (const path of paths) {
      try {
        const info = await stat(path);
        if (info.size > 1_000_000 || metadata.get(path)?.stamp === info.mtimeMs) continue;
        const value = JSON.parse(await readFile(path, 'utf8'));
        if (!uuid.test(value.cliSessionId) || !/^local_[a-f0-9-]{36}$/i.test(value.sessionId)) continue;
        // Extract only a whitelist; do not keep the complete metadata object.
        metadata.set(path, { stamp: info.mtimeMs, value: {
          sessionId: value.sessionId, cliSessionId: value.cliSessionId,
          title: typeof value.title === 'string' ? value.title.slice(0, 240) : 'Claude 桌面任务',
          cwd: typeof value.cwd === 'string' ? value.cwd : '',
          lastActivityAt: timestamp(value.lastActivityAt) || 0,
          latestUserFrameAt: timestamp(value.latestUserFrameAt),
          isArchived: value.isArchived === true,
          waiting: value.interruptedAwaitingPerson === true,
        } });
      } catch { unavailable = true; /* Retry partial or inaccessible metadata. */ }
    }
    const all = [...metadata.values()].map(x => x.value);
    const active = all.filter(x => !x.isArchived).sort((a, b) => b.lastActivityAt - a.lastActivityAt).slice(0, limit);
    for (const [id, state] of sessions) {
      const next = active.find(m => m.sessionId === id);
      if (!next || next.cliSessionId !== state.meta.cliSessionId) await closeSession(id, state, true);
    }
    for (const meta of active) {
      let state = sessions.get(meta.sessionId);
      if (!state) {
        const project = meta.cwd.replace(/[^a-zA-Z0-9]/g, '-');
        let path = join(projects, project, `${meta.cliSessionId}.jsonl`);
        try {
          await stat(path);
        } catch {
          // Encodings can differ between Desktop releases; match only this indexed UUID.
          const folders = await readdir(projects, { withFileTypes: true }).catch(error => { if (error.code === 'ENOENT') return []; throw error; });
          path = undefined;
          for (const folder of folders) {
            if (!folder.isDirectory()) continue;
            const candidate = join(projects, folder.name, `${meta.cliSessionId}.jsonl`);
            try { await stat(candidate); path = candidate; break; } catch (error) { if (error.code !== 'ENOENT') throw error; }
          }
        }
        if (!path) continue; // A removed transcript is no longer a live task.
        try {
          const file = await open(path, 'r'), info = await file.stat();
          const offset = Math.max(0, info.size - 8_000_000);
          state = { meta, file, parser: new ClaudeDesktopParser(meta), offset, lineStart: offset, pending: Buffer.alloc(0), skip: offset > 0, bootstrapped: false, events: [], waiting: false };
          sessions.set(meta.sessionId, state);
        } catch { unavailable = true; continue; }
      }
      state.meta = meta; state.parser.meta = meta;
      await readSession(state);
      store.setTitle('claude', meta.sessionId, meta.title);
      if (state.bootstrapped && meta.waiting && !state.waiting) {
        emit({ id: `desktop:waiting:${meta.sessionId}:${meta.lastActivityAt}:${meta.waiting}`, source: 'claude', sessionId: meta.sessionId,
          at: Math.min(Date.now(), meta.lastActivityAt), type: meta.waiting ? 'waiting' : 'activity' });
      }
      state.waiting = meta.waiting;
    }
    const states = [...sessions.values()];
    verifiedScan = !unavailable && states.every(s => s.verified);
    store.loading?.({ status: unavailable ? 'error' : states.every(s => s.bootstrapped) ? 'ready' : 'loading',
      progress: states.length ? states.reduce((sum, s) => sum + (s.bootstrapped ? 1 : s.readProgress ?? 0), 0) / states.length : 1 });
  }
  async function readSession(state) {
    return withReadBudget(async readBuffer => {
    const info = await state.file.stat();
    state.readProgress = Math.min(0.99, state.offset / Math.max(1, info.size));
    if (info.size < state.offset) {
      state.offset = 0; state.lineStart = 0; state.pending = Buffer.alloc(0); state.skip = false;
      state.parser = new ClaudeDesktopParser(state.meta); state.events = []; state.bootstrapped = false;
    }
    const buffer = readBuffer.subarray(0, Math.min(readBuffer.length, Math.max(0, info.size - state.offset)));
    if (buffer.length) {
      const { bytesRead } = await state.file.read(buffer, 0, buffer.length, state.offset);
      state.offset += bytesRead;
      state.readProgress = Math.min(0.99, state.offset / Math.max(1, info.size));
      const bytes = buffer.subarray(0, bytesRead);
      state.pending = state.pending.length ? Buffer.concat([state.pending, bytes]) : bytes;
      let newline;
      while ((newline = state.pending.indexOf(10)) >= 0) {
        if (!state.skip && newline <= 2_000_000) {
          try {
            for (const event of state.parser.parse(JSON.parse(state.pending.subarray(0, newline).toString('utf8')), state.lineStart)) {
              if (state.bootstrapped) emit(event);
              else {
                if (event.type === 'start') state.events = [];
                state.events.push(event);
                if (state.events.length > 4000) state.events.splice(1, 1);
              }
            }
          } catch { /* Skip malformed records and never log their contents. */ }
        }
        state.lineStart += newline + 1; state.pending = state.pending.subarray(newline + 1); state.skip = false;
      }
      if (state.pending.length > 2_000_000) { state.lineStart += state.pending.length; state.pending = Buffer.alloc(0); state.skip = true; }
      else if (!state.pending.length) state.pending = Buffer.alloc(0);
      else state.pending = Buffer.from(state.pending);
    }
    const tail = await state.file.stat();
    state.backlog = state.offset < tail.size;
    state.verified = state.offset === tail.size && !state.pending.length && !state.skip;
    if (!state.bootstrapped && state.verified) {
      for (const event of state.events) emit(event);
      state.events = []; state.bootstrapped = true;
    }
    });
  }
  const observer = await observeFiles({ paths: [root, projects], recursive: true, interval, scan,
    acceptEvent: (path, event, name) => path === root || event === 'rename' || !name
      || [...sessions.values()].some(s => String(name).endsWith(`${s.meta.cliSessionId}.jsonl`)),
    hasBacklog: () => [...sessions.values()].some(s => s.backlog), settled: () => verifiedScan,
    onError: () => { verifiedScan = false; store.loading?.({ status: 'error', progress: 0 }); } });
  const stop = async () => { await observer(); await Promise.all([...sessions].map(([id, state]) => closeSession(id, state))); };
  stop.refresh = observer.refresh;
  return stop;
}
