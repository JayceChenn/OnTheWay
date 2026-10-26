import { open, stat } from 'node:fs/promises';
import { basename } from 'node:path';
import { observeFiles, withReadBudget } from './observe-files.mjs';

export function isCodexSubagent(meta) {
  return Boolean(meta?.source && typeof meta.source === 'object' && Object.hasOwn(meta.source, 'subagent'));
}

/** Read only the bounded first metadata record when choosing sessions to watch. */
export async function readCodexMetadata(path) {
  const file = await open(path, 'r');
  try {
    const parts = [];
    let position = 0;
    while (position < 2_000_000) {
      const chunk = Buffer.alloc(Math.min(16_384, 2_000_000 - position));
      const { bytesRead } = await file.read(chunk, 0, chunk.length, position);
      if (!bytesRead) return null;
      const newline = chunk.subarray(0, bytesRead).indexOf(10);
      parts.push(chunk.subarray(0, newline < 0 ? bytesRead : newline));
      if (newline >= 0) {
        const record = JSON.parse(Buffer.concat(parts).toString('utf8'));
        return record.type === 'session_meta' ? record.payload : null;
      }
      position += bytesRead;
    }
    return null;
  } finally { await file.close(); }
}

/** Experimental read-only adapter for the local Codex rollout format observed on 2026-10-23.
 * Reads one selected file; optional directory discovery is handled by codex-discovery.mjs.
 */
export class CodexSessionParser {
  constructor() { this.sessionId = null; this.turnId = undefined; this.workspace = ''; this.calls = new Map(); this.pendingQuestions = new Set(); }
  parse(record, offset) {
    const p = record?.payload;
    if (!p) return [];
    if (record.type === 'session_meta') {
      if (isCodexSubagent(p)) { this.sessionId = null; return []; }
      this.sessionId = typeof p.id === 'string' ? p.id : p.session_id;
      this.workspace = typeof p.cwd === 'string' ? basename(p.cwd) : '';
      return [];
    }
    const at = Date.parse(record.timestamp);
    if (!this.sessionId || !Number.isFinite(at)) return [];
    const base = { id: `rollout:${offset}`, source: 'codex', sessionId: this.sessionId, at };
    const make = (type, fields = {}) => {
      const waiting = this.pendingQuestions.size > 0 && ['activity', 'tool-start', 'tool-end', 'plan', 'stopped'].includes(type);
      return { ...base, ...(this.turnId ? { turnId: this.turnId } : {}), type: waiting ? 'waiting' : type, ...fields,
        ...(waiting ? { detail: '等待用户输入' } : {}) };
    };
    if (record.type === 'event_msg') {
      if (p.type === 'task_started') {
        this.turnId = p.turn_id;
        this.calls.clear();
        this.pendingQuestions.clear();
        return [make('start', { title: `${this.workspace || 'Codex'} · 当前任务`, workspace: this.workspace || 'Codex', detail: '正在执行任务 · 本地会话观测' })];
      }
      if (p.type === 'turn_aborted') return [make('interrupted', { detail: '任务已中断' })];
      // Compatibility with rollout versions using a dedicated completion event.
      if (p.type === 'task_complete') return [make('stopped', { detail: '本轮回复结束' })];
      if (p.type === 'item_completed' && p.item?.type === 'AgentMessage' && p.item.phase === 'final') return [make('stopped', { detail: '本轮回复结束，目标完成情况未确认' })];
      return [];
    }
    if (record.type !== 'response_item') return [];
    if (p.type === 'message' && p.role === 'user') {
      // Inspect only the UI reply envelope, never forward/store the answer text.
      const reply = p.content?.find(part => typeof part.text === 'string' && part.text.startsWith('<send_user_message_question_reply>'))?.text;
      if (reply) {
        try {
          const answers = JSON.parse(reply.slice(reply.indexOf('>') + 1, reply.lastIndexOf('</send_user_message_question_reply>')));
          if (Array.isArray(answers)) for (const answer of answers) {
            const key = JSON.parse(answer.questionItemId);
            if (Array.isArray(key) && typeof key[1] === 'string') this.pendingQuestions.delete(key[1]);
          }
        } catch { return []; }
        return [make('activity', { detail: '收到确认回复，继续当前任务' })];
      }
      this.pendingQuestions.clear();
      return [make('input', { detail: '收到新输入，正在重新估算本次任务工作量' })];
    }
    if (['function_call', 'custom_tool_call'].includes(p.type)) {
      const tool = typeof p.name === 'string' ? p.name.slice(0, 240) : '工具';
      const toolId = typeof p.call_id === 'string' ? p.call_id : `call:${offset}`;
      this.calls.set(toolId, tool);
      if (/request_user_input_async$/.test(tool)) this.pendingQuestions.add(toolId);
      if (this.calls.size > 1000) this.calls.delete(this.calls.keys().next().value);
      const events = [make(/request_user_input/.test(tool) ? 'waiting' : 'tool-start', { tool, toolId, detail: /request_user_input/.test(tool) ? '等待用户输入' : `正在使用 ${tool}` })];
      if (tool === 'update_plan' && typeof p.arguments === 'string') {
        try {
          const steps = JSON.parse(p.arguments).plan;
          if (Array.isArray(steps) && steps.length <= 100 && steps.every(step => typeof step.step === 'string' && step.step.length > 0 && ['pending', 'in_progress', 'completed'].includes(step.status))) {
            events.push({ ...make('plan', { plan: steps.map((step, i) => ({ id: String(i), label: step.step.slice(0, 240), status: step.status })), detail: '代理报告了任务计划（尚未核验工具结果）' }), id: `${base.id}:plan` });
          }
        } catch { /* Ignore unrecognized plan payloads. */ }
      }
      return events;
    }
    if (['function_call_output', 'custom_tool_call_output'].includes(p.type)) {
      if (typeof p.call_id !== 'string') return [];
      const tool = this.calls.get(p.call_id) || '工具';
      this.calls.delete(p.call_id);
      return [make('tool-end', { toolId: p.call_id, tool, detail: `${tool} 已返回` })];
    }
    if (p.type === 'message' && p.role === 'assistant') {
      return [make(p.phase === 'final' ? 'stopped' : 'activity', { detail: p.phase === 'final' ? '本轮回复结束' : '代理正在汇报进展' })];
    }
    // Never forward reasoning, message content, command arguments or output.
    return [];
  }
}

export async function watchCodexSession(path, store, { interval = 5000, getTitle = () => undefined, onProgress = () => {} } = {}) {
  let file = await open(path, 'r');
  let inode = (await file.stat()).ino;
  let parser = new CodexSessionParser();
  let bootstrapped = false;
  let events = [];
  let position = 0;
  let lineStart = 0;
  let pending = Buffer.alloc(0);
  let skipping = false;
  let backlog = false;
  let verified = false;
  let live = false;
  async function read() {
    return withReadBudget(async readBuffer => {
      let stats;
      try { stats = await stat(path); }
      catch (error) {
        if (error.code !== 'ENOENT') throw error;
        if (parser.sessionId) store.ingest({ id: `removed:${Date.now()}`, source: 'codex', sessionId: parser.sessionId, type: 'closed', at: Date.now() });
        live = false; parser = new CodexSessionParser(); position = 0; lineStart = 0; pending = Buffer.alloc(0); skipping = false; bootstrapped = false; events = [];
        verified = true; backlog = false;
        onProgress({ status: 'ready', progress: 1 }); return;
      }
      if (stats.ino !== inode) {
        await file.close(); file = await open(path, 'r'); inode = stats.ino;
        position = 0; lineStart = 0; pending = Buffer.alloc(0); skipping = false;
        parser = new CodexSessionParser(); bootstrapped = false; events = [];
      }
      if (stats.size < position) {
        position = 0; lineStart = 0; pending = Buffer.alloc(0); skipping = false;
        parser = new CodexSessionParser(); bootstrapped = false; events = [];
      }
      // Bounded reads keep memory and each event-loop turn small. Backlog ticks
      // yield briefly, rather than paying the live polling delay for every block.
      const buffer = readBuffer.subarray(0, Math.min(readBuffer.length, Math.max(0, stats.size - position)));
      if (buffer.length) {
        const { bytesRead } = await file.read(buffer, 0, buffer.length, position);
        position += bytesRead;
        const bytes = buffer.subarray(0, bytesRead);
        // Most reads start at a record boundary: avoid copying the whole block
        // just to append it to an empty buffer. Only unfinished records need joining.
        pending = pending.length ? Buffer.concat([pending, bytes]) : bytes;
      }
      let newline;
      while ((newline = pending.indexOf(10)) >= 0) {
        const line = pending.subarray(0, newline);
        if (!skipping && line.length <= 2_000_000) {
          try {
            for (const event of parser.parse(JSON.parse(line.toString('utf8')), lineStart)) {
              if (['start', 'input', 'activity', 'tool-start', 'tool-end', 'waiting', 'paused', 'plan'].includes(event.type)) live = true;
              else if (['stopped', 'completed', 'closed', 'interrupted', 'failed'].includes(event.type)) live = false;
              if (bootstrapped) store.ingest(event);
              else {
                if (event.type === 'start') events = [];
                events.push(event);
                if (events.length > 4000) events.splice(1, 1);
              }
            }
          }
          catch { /* Partial/incompatible records must not stop observation. */ }
        }
        lineStart += newline + 1;
        pending = pending.subarray(newline + 1); skipping = false;
      }
      if (pending.length > 2_000_000) { lineStart += pending.length; pending = Buffer.alloc(0); skipping = true; }
      else if (!pending.length) pending = Buffer.alloc(0); // Do not retain a consumed block through an empty slice.
      else pending = Buffer.from(pending); // Detach partial records from the shared read buffer.
      // A writer may append a stop/new turn while this block is being read.
      // Recheck the tail before publishing the initial state.
      const tailSize = (await file.stat()).size;
      backlog = position < tailSize;
      verified = position === tailSize && !pending.length && !skipping;
      if (!bootstrapped && verified) {
        for (const event of events) store.ingest(event);
        events = []; bootstrapped = true;
      }
      store.setTitle('codex', parser.sessionId, getTitle(parser.sessionId));
      onProgress({ status: bootstrapped ? 'ready' : 'loading', progress: bootstrapped ? 1 : Math.min(0.99, position / Math.max(1, tailSize)) });
    });
  }
  const observer = await observeFiles({ paths: [path], scan: read, interval, hasBacklog: () => backlog,
    settled: () => verified, onError: () => { verified = false; backlog = false; onProgress({ status: 'error', progress: 0 }); } });
  const stop = async () => { await observer(); await file.close(); };
  stop.refresh = observer.refresh;
  stop.isLive = () => live;
  return stop;
}
