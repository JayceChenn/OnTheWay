import { watch } from 'node:fs';

// Share a small read budget across platforms. A burst from many conversations
// must not allocate one multi-megabyte read buffer per conversation at once.
let readers = 0;
const waitingReaders = [];
const buffers = [];
export async function withReadBudget(work) {
  if (readers >= 2) await new Promise(resolve => waitingReaders.push(resolve));
  else readers++;
  const buffer = buffers.pop() ?? Buffer.alloc(512_000);
  // The buffer is borrowed only until work resolves. Retained partial records
  // must be copied before returning; no task may retain another task's bytes.
  try { return await work(buffer); }
  finally {
    buffers.push(buffer);
    const next = waitingReaders.shift();
    if (next) next(); else readers--;
  }
}

// Filesystem notifications are hints, never proof of a task state. Serialize
// actual reads, coalesce bursts, and periodically reconcile missed notifications.
export async function observeFiles({ paths, scan, interval = 5000, recursive = false,
  hasBacklog = () => false, settled = () => true, onError = () => {}, acceptEvent = () => true, watchFactory = watch }) {
  let closed = false, running, timer, due = Infinity, dirty = false, failed = false;
  const watchers = new Map();
  const delay = Math.min(250, interval);
  function arm(ms) {
    if (closed || running) return;
    const next = Date.now() + ms;
    if (timer && due <= next) return;
    clearTimeout(timer); due = next;
    timer = setTimeout(() => { timer = undefined; due = Infinity; void run(); }, ms);
    timer.unref();
  }
  function attach() {
    for (const path of paths.filter(Boolean)) {
      if (watchers.has(path)) continue;
      try {
        const watcher = watchFactory(path, { recursive, persistent: false }, (event, name) => {
          if (closed || !acceptEvent(path, event, name)) return;
          dirty = true;
          if (event === 'rename') { watcher.close(); watchers.delete(path); }
          arm(delay);
        });
        watcher.on('error', () => { watcher.close(); watchers.delete(path); dirty = true; arm(delay); });
        watchers.set(path, watcher);
      } catch { /* Missing paths / unsupported notifications use the fallback. */ }
    }
  }
  async function run() {
    if (closed) return;
    if (running) { dirty = true; return running; }
    clearTimeout(timer); timer = undefined; due = Infinity; dirty = false;
    running = (async () => {
      try { attach(); await scan(); failed = false; }
      catch { failed = true; onError(); }
    })();
    await running; running = undefined;
    arm(!failed && hasBacklog() ? Math.min(5, interval) : dirty ? delay
      : watchers.size < paths.filter(Boolean).length ? Math.min(1000, interval) : interval);
  }
  await run();
  const stop = async () => {
    closed = true; clearTimeout(timer);
    for (const watcher of watchers.values()) watcher.close();
    watchers.clear(); await running;
  };
  stop.refresh = async () => {
    const deadline = Date.now() + 2000;
    await running;
    do {
      if (closed) return false;
      await run();
      if (failed || !hasBacklog()) return !failed && settled();
      await new Promise(resolve => setTimeout(resolve, 25));
    } while (Date.now() < deadline);
    return false;
  };
  return stop;
}
