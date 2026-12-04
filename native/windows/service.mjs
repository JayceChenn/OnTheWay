import { startWindowsServer } from './server.mjs';

export function serve(directory, options) {
  return startWindowsServer(directory, options);
}

export function visibleTasks(snapshot, previous, now) {
  const next = new Map();
  for (const row of snapshot.tasks) {
    if (snapshot.sources[row.source]?.status !== 'ready') continue;
    const { key, source, title, status, progress } = row;
    const identity = JSON.stringify([key, row.inputVersion ?? row.startedAt ?? row.round]);
    const old = previous.get(key);
    const value = { key, source, title, status, identity, percent: progress.percent ?? 0,
      approximate: progress.confidence === 'low', stale: progress.stale, basis: progress.basis };
    if (['running', 'waiting', 'paused'].includes(status)) next.set(key, value);
    else if (old?.identity === identity && ['stopped', 'completed', 'failed'].includes(status)) {
      const until = old.until ?? now + 5000;
      if (until > now && (status === 'failed' || !old.stale)) {
        next.set(key, { ...value, percent: status === 'failed' ? old.percent : 100, until });
      }
    }
  }
  for (const [key, old] of previous) {
    if (['loading', 'error'].includes(snapshot.sources[old.source]?.status) && (!old.until || old.until > now))
      next.set(key, { ...old, stale: true });
  }
  return next;
}

async function main() {
  // Attach before startup so a closing parent cannot leave a watcher behind.
  const stop = new AbortController();
  process.stdin.resume();
  process.stdin.once('end', () => stop.abort());
  const app = await serve(process.argv[2]);
  let previous = new Map(), last = '';
  try {
    while (!stop.signal.aborted) {
      const response = await fetch(app.url + '/api/tasks?refresh=1', { signal: stop.signal });
      if (!response.ok) throw new Error('Task refresh failed');
      const snapshot = await response.json();
      previous = visibleTasks(snapshot, previous, Date.now());
      const json = JSON.stringify({ tasks: [...previous.values()], sources: snapshot.sources });
      if (json !== last) process.stdout.write(json + '\n');
      last = json;
      await new Promise(resolve => {
        const finish = () => { clearTimeout(timer); stop.signal.removeEventListener('abort', finish); resolve(); };
        const timer = setTimeout(finish, 3000);
        stop.signal.addEventListener('abort', finish, { once: true });
        if (stop.signal.aborted) finish();
      });
    }
  } finally { await app.close(); }
}
if (import.meta.main) main().catch(error => { if (error.name !== 'AbortError') process.exitCode = 1; });
