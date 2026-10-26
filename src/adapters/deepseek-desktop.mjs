import { readdir, stat, open } from 'node:fs/promises';
import { join } from 'node:path';
import { homedir } from 'node:os';
import * as zlib from 'node:zlib';
import { promisify } from 'node:util';
import { normalizeDeepSeek } from '../../integrations/deepseek/adapter.mjs';
import { observeFiles, withReadBudget } from './observe-files.mjs';

const sessionName = /^session-[a-f0-9-]{36}$/i;
const MAX_BUFFER = 8_000_000;
const decompress = zlib.zstdDecompress && promisify(zlib.zstdDecompress);

/** v4 physical records, observed in the installed DSH desktop application.
 * Retain only progress fields, never messages, arguments, results or credentials. */
export class DeepSeekDesktopParser {
  constructor(id) {
    this.id = id; this.header = null; this.title = undefined;
    this.started = false; this.seq = -1; this.waitingTools = new Set(); this.approvals = new Set();
  }
  parse(row) {
    if (row?.type === 'session') {
      if (row.version === 4 && row.id === this.id && row.origin !== 'subagent') {
        this.header = { id: row.id, header: { origin: row.origin } };
        this.inherited = Number.isSafeInteger(row.inheritedEventCount) ? row.inheritedEventCount : 0;
      }
      return [];
    }
    if (!this.header || !Number.isSafeInteger(row?.seq) || row.seq <= this.seq || row.seq < this.inherited) return [];
    const at = row.time;
    if (!Number.isSafeInteger(at) || at < 0 || at > Date.now() + 60_000) return [];
    this.seq = row.seq;
    if (row.type === 'session/title' && typeof row.data?.title === 'string' && row.data.title.trim()) this.title = row.data.title.slice(0, 240);
    if (row.type === 'turn/start') {
      this.started = true; this.waitingTools.clear(); this.approvals.clear();
    }
    if (!this.started) return [];
    const events = [];
    const normalized = normalizeDeepSeek(this.header, row, at, this.title);
    if (normalized) events.push(normalized);
    const data = row.data || {};
    if (row.type === 'tool/call' && data.name === 'ask_user_question' && typeof data.callId === 'string') this.waitingTools.add(data.callId);
    if (row.type === 'tool/result') this.waitingTools.delete(data.message?.toolCallId ?? data.message?.source?.callId);
    if (row.type === 'approval/asked' && typeof data.id === 'string') this.approvals.add(data.id);
    if (row.type === 'approval/decided') this.approvals.delete(data.id);
    if (row.type === 'turn/end' && data.reason?.kind !== 'blocked') { this.waitingTools.clear(); this.approvals.clear(); }
    if ((this.waitingTools.size || this.approvals.size) && events.some(e => e.type !== 'metadata')) {
      events.push({ id: `${this.id}:${row.seq}:waiting`, source: 'deepseek', sessionId: this.id, at, type: 'waiting', detail: '等待用户输入或确认' });
    }
    return events;
  }
}

async function list(path) {
  try { return await readdir(path, { withFileTypes: true }); }
  catch (error) { if (error.code === 'ENOENT') return []; throw error; }
}

/** Observe existing desktop records. No plugin installation or agent API calls. */
export async function watchDeepSeekDesktop(options = {}, store) {
  const { root = join(homedir(), '.dsh/sessions'), interval = 5000, limit = 32, readBytes = 1_000_000 } = options;
  const sessions = new Map();
  let verifiedScan = false;
  const emit = event => { try { store.ingest(event); } catch { /* Isolate malformed records. */ } };
  async function candidates() {
    const result = [];
    for (const project of await list(root)) {
      if (!project.isDirectory()) continue;
      for (const session of await list(join(root, project.name))) {
        if (!session.isDirectory() || !sessionName.test(session.name)) continue;
        const folder = join(root, project.name, session.name);
        // Prefer the current compressed artifact; never read migrations or private caches.
        for (const name of ['session.v4.jsonl.zstd', 'session.v4.jsonl']) {
          const path = join(folder, name);
          try {
            const info = await stat(path);
            if (!info.isFile()) continue;
            result.push({ id: session.name, path, info, compressed: name.endsWith('.zstd') });
            break;
          } catch (error) { if (error.code !== 'ENOENT') throw error; }
        }
      }
    }
    return result.sort((a, b) => b.info.mtimeMs - a.info.mtimeMs).slice(0, limit);
  }
  function consume(state, bytes) {
    state.line = state.line.length ? Buffer.concat([state.line, bytes]) : bytes;
    let newline;
    while ((newline = state.line.indexOf(10)) >= 0) {
      try {
        const row = JSON.parse(state.line.subarray(0, newline).toString('utf8'));
        for (const event of state.parser.parse(row)) {
          if (state.bootstrapped) emit(event);
          else {
            if (event.type === 'start') state.events = [];
            state.events.push(event);
            if (state.events.length > 4000) state.events.splice(1, 1);
          }
        }
      } catch { /* Incomplete lines stay buffered; malformed complete rows are skipped. */ }
      state.line = state.line.subarray(newline + 1);
    }
    if (state.line.length > MAX_BUFFER) {
      state.line = Buffer.alloc(0); state.pending = Buffer.alloc(0);
      throw new Error('DSH record exceeds read budget');
    }
    if (!state.line.length) state.line = Buffer.alloc(0);
  }
  async function readSession(state, candidate) {
    return withReadBudget(async readBuffer => {
    try {
    if (candidate.compressed && !decompress) throw new Error('Zstandard decoding unavailable');
    const remaining = candidate.info.size - state.offset;
    const capacity = MAX_BUFFER - state.pending.length;
    const bytes = readBuffer.subarray(0, Math.min(readBuffer.length, readBytes, Math.max(0, remaining), capacity));
    const file = await open(candidate.path, 'r');
    try {
      const { bytesRead } = await file.read(bytes, 0, bytes.length, state.offset);
      state.offset += bytesRead;
      state.readProgress = Math.min(0.99, state.offset / Math.max(1, candidate.info.size));
      const incoming = bytes.subarray(0, bytesRead);
      state.pending = state.pending.length ? Buffer.concat([state.pending, incoming]) : incoming;
    } finally { await file.close(); }
    if (candidate.compressed) {
      // DSH appends independent Zstandard frames. A single decompression call
      // returns only the first frame; preserve the unconsumed suffix for later.
      for (let frames = 0; state.pending.length && frames < 256; frames++) {
        let decoded;
        try { decoded = await decompress(state.pending, { info: true, maxOutputLength: MAX_BUFFER }); }
        catch { break; } // A writer may have appended only part of the next frame.
        const consumed = decoded.engine.bytesWritten;
        if (!Number.isSafeInteger(consumed) || consumed <= 0 || consumed > state.pending.length) break;
        consume(state, decoded.buffer);
        state.pending = state.pending.subarray(consumed);
      }
    } else { consume(state, state.pending); state.pending = Buffer.alloc(0); }
    if (!state.pending.length) state.pending = Buffer.alloc(0);
    else state.pending = Buffer.from(state.pending);
    if (state.line.length) state.line = Buffer.from(state.line);
    const tail = await stat(candidate.path);
    state.backlog = state.offset < tail.size;
    state.verified = tail.ino === state.ino && state.offset === tail.size && !state.pending.length && !state.line.length;
    if (!state.bootstrapped && state.verified) {
      // Publish only the latest fully replayed turn, never historical intermediate activity.
      for (const event of state.events) emit(event);
      state.events = []; state.bootstrapped = true;
    }
    if (state.bootstrapped && state.parser.title) store.setTitle?.('deepseek', candidate.id, state.parser.title);
    } finally {
      if (state.pending.buffer === readBuffer.buffer) state.pending = Buffer.from(state.pending);
      if (state.line.buffer === readBuffer.buffer) state.line = Buffer.from(state.line);
    }
    });
  }
  async function scan() {
    let unavailable = false;
    const found = await candidates();
    const ids = new Set(found.map(c => c.id));
    for (const [id, state] of sessions) if (!ids.has(id)) {
      if (state.bootstrapped) emit({ id: `${id}:removed:${Date.now()}`, source: 'deepseek', sessionId: id, type: 'closed', at: Date.now() });
      sessions.delete(id);
    }
    for (const candidate of found) {
      try {
        let state = sessions.get(candidate.id);
        if (!state || state.path !== candidate.path || state.ino !== candidate.info.ino || candidate.info.size < state.offset) {
          state = { path: candidate.path, ino: candidate.info.ino, offset: 0, pending: Buffer.alloc(0), line: Buffer.alloc(0),
            parser: new DeepSeekDesktopParser(candidate.id), bootstrapped: false, events: [] };
          sessions.set(candidate.id, state);
        }
        if (state.offset < candidate.info.size || !state.bootstrapped || state.pending.length) await readSession(state, candidate);
      } catch { unavailable = true; /* Retry without publishing unverified tasks. */ }
    }
    const states = [...sessions.values()];
    verifiedScan = !unavailable && states.every(s => s.verified);
    store.loading?.({ status: unavailable ? 'error' : states.every(s => s.bootstrapped) ? 'ready' : 'loading',
      progress: states.length ? states.reduce((sum, s) => sum + (s.bootstrapped ? 1 : s.readProgress ?? 0), 0) / states.length : 1 });
  }
  const observer = await observeFiles({ paths: [root], recursive: true, interval, scan,
    hasBacklog: () => [...sessions.values()].some(s => s.backlog), settled: () => verifiedScan,
    onError: () => { verifiedScan = false; store.loading?.({ status: 'error', progress: 0 }); } });
  const stop = async () => { await observer(); sessions.clear(); };
  stop.refresh = observer.refresh;
  return stop;
}
