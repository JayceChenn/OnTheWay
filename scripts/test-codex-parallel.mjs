// No model calls or real-session writes. Exercise the shipping Codex adapter,
// HTTP/SSE transport and native panel with isolated rollout fixtures.
import { mkdtemp, mkdir, writeFile, appendFile, readFile, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fork, spawn, execFile } from 'node:child_process';
import { promisify } from 'node:util';
import { fileURLToPath } from 'node:url';
import { startServer } from '../src/server.mjs';

const sleep = ms => new Promise(resolve => setTimeout(resolve, ms));
const exec = promisify(execFile);
const script = fileURLToPath(import.meta.url);

if (process.argv[2] === '--worker') {
  const dir = process.argv[3];
  const app = await startServer({ port: 0, path: join(dir, 'connection.json'), codex: { root: join(dir, 'sessions'), index: join(dir, 'index.jsonl') } });
  process.send({ ready: true, url: app.url });
  const timer = setInterval(() => process.send?.({ at: Date.now(), memory: process.memoryUsage(), cpu: process.cpuUsage(),
    bounds: [...app.store.tasks.values()].map(t => ({ key: t.key, seen: t.seen.size, history: t.history.length, active: t.activeTools.size, finished: t.finishedTools.size, toolsDone: t.toolsDone })) }), 1000);
  process.once('message', async message => { if (message === 'stop') { clearInterval(timer); await app.close(); process.disconnect(); } });
} else {
  const report = resolve('.ontheway/reports', `codex-short-${new Date().toISOString().replaceAll(':', '-')}`);
  await mkdir(report, { recursive: true });
  const dir = await mkdtemp(join(tmpdir(), 'ontheway-codex-parallel-'));
  const tasks = [
    { id: 'translation', name: '翻译课件', end: 20 },
    { id: 'github', name: 'GitHub开源项目分析', end: 30 },
    { id: 'trading', name: '自动化交易策略终端构建', end: 45 },
  ];
  const row = (type, payload, at = Date.now()) => JSON.stringify({ timestamp: new Date(at).toISOString(), type, payload }) + '\n';
  const event = (type, fields = {}, at) => row('event_msg', { type, ...fields }, at);
  const item = payload => row('response_item', payload);
  const file = t => join(dir, 'sessions', `rollout-${t.id}.jsonl`);
  const failures = [], transitions = [], samples = [], workerSamples = [], checks = [];
  let worker, native, controller, streamWork, latest, started, done = false;
  let streamFrames = 0;
  const verify = (condition, label) => { checks.push({ label, passed: Boolean(condition) }); if (!condition) failures.push(label); };
  async function until(predicate, timeout = 1800) {
    const deadline = Date.now() + timeout;
    while (!predicate()) { if (Date.now() > deadline) return false; await sleep(10); }
    return true;
  }
  try {
    await mkdir(join(dir, 'sessions'));
    await writeFile(join(dir, 'sharing.json'), JSON.stringify({ version: 1, decided: true, sources: ['codex'] }));
    await writeFile(join(dir, 'index.jsonl'), tasks.map(t => JSON.stringify({ id: t.id, thread_name: t.name })).join('\n') + '\n');
    for (const t of tasks) await writeFile(file(t), row('session_meta', { id: t.id, source: 'vscode' }) + event('task_started', { turn_id: 'historical' }) + event('task_complete', { turn_id: 'historical' }));
    worker = fork(script, ['--worker', dir], { stdio: ['ignore', 'ignore', 'inherit', 'ipc'] });
    const workerExit = new Promise(resolve => worker.once('exit', resolve));
    const url = await new Promise((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error('Isolated backend startup timeout')), 10000);
      worker.on('message', m => { if (m.ready) { clearTimeout(timeout); resolve(m.url); } else workerSamples.push(m); });
      worker.once('error', reject);
      worker.once('exit', code => { clearTimeout(timeout); reject(new Error(`Backend exited: ${code}`)); });
    });
    controller = new AbortController();
    const stream = await fetch(url + '/api/stream', { signal: controller.signal });
    streamWork = (async () => {
      let pending = ''; const decoder = new TextDecoder();
      for await (const chunk of stream.body) {
        pending += decoder.decode(chunk, { stream: true });
        let end;
        while ((end = pending.indexOf('\n\n')) >= 0) {
          const frame = pending.slice(0, end); pending = pending.slice(end + 2);
          if (frame.startsWith('data: ')) { latest = JSON.parse(frame.slice(6)); streamFrames++; }
        }
      }
    })().catch(error => { if (!controller.signal.aborted) failures.push(`SSE: ${error.message}`); });
    native = spawn(resolve('.ontheway/testing/OnTheWayCodexTest.app/Contents/MacOS/OnTheWayCodexTest'), [url + '/', join(report, 'native.jsonl')], { stdio: ['ignore', 'ignore', 'pipe'] });
    let nativeError = '';
    native.stderr.on('data', chunk => { nativeError = (nativeError + chunk).slice(-4000); });
    const nativeExit = new Promise(resolve => native.once('exit', (code, signal) => resolve({ code, signal })));
    native.once('error', error => failures.push(`Native launch: ${error.message}`));
    await sleep(2200);
    verify(latest?.tasks.length === 3 && latest.tasks.every(t => t.status === 'stopped'), 'Startup verifies historical ended tasks');
    started = Date.now();
    for (const [i, t] of tasks.entries()) {
      await appendFile(file(t), event('task_started', { turn_id: 'current' }, started + i));
      t.state = 'running'; t.percent = 0;
    }
    console.log(JSON.stringify({ phase: 'started', tasks, report, nativePID: native.pid, backendPID: worker.pid }));
    let tick = -1;
    while (Date.now() - started < 53500) {
      const elapsed = (Date.now() - started) / 1000;
      const second = Math.floor(elapsed);
      if (second !== tick && second <= 46) {
        tick = second;
        for (const t of tasks) {
          if (t.state === 'stopped') continue;
          let text = '', state = 'running', percent = t.percent;
          if (elapsed >= t.end) { text = event('task_complete', { turn_id: 'current' }); state = 'stopped'; }
          else if (t.id === 'trading' && elapsed >= 10 && elapsed < 24) {
            state = 'waiting';
            if (t.state !== 'waiting') text = item({ type: 'function_call', name: 'request_user_input_async', call_id: 'waiting', arguments: '{}' });
          } else {
            if (t.state === 'waiting') text += item({ type: 'message', role: 'user', content: [{ type: 'input_text', text: '<send_user_message_question_reply>' + JSON.stringify([{ questionItemId: JSON.stringify(['request_user_input_async', 'waiting', 0]), answer: 'continue' }]) + '</send_user_message_question_reply>' }] });
            const active = elapsed - (t.id === 'trading' && elapsed >= 24 ? 14 : 0);
            const duration = t.end - (t.id === 'trading' ? 14 : 0);
            const complete = Math.min(19, Math.floor(active / duration * 20));
            percent = Math.round((complete + 0.25) / 20 * 100);
            const plan = Array.from({ length: 20 }, (_, i) => ({ step: `步骤 ${i + 1}`, status: i < complete ? 'completed' : i === complete ? 'in_progress' : 'pending' }));
            text += item({ type: 'function_call', name: 'update_plan', call_id: `plan-${second}`, arguments: JSON.stringify({ plan }) });
            text += item({ type: 'function_call_output', call_id: `plan-${second}`, output: 'ok' });
          }
          if (!text) continue;
          const written = Date.now();
          await appendFile(file(t), text);
          const matched = await until(() => latest?.tasks.some(s => s.sessionId === t.id && s.status === state && (state !== 'running' || s.progress.percent === percent) && s.updatedAt >= written - 5));
          transitions.push({ task: t.id, at: written, elapsed, state, percent, latencyMs: Date.now() - written, matched });
          if (!matched) failures.push(`State/plan mismatch: ${t.id} at ${second}s (${state}, ${percent}%)`);
          t.state = state; t.percent = percent;
        }
        if (second % 10 === 0) console.log(JSON.stringify({ elapsed: second, states: tasks.map(t => [t.id, t.state]), failures: failures.length }));
      }
      const { stdout } = await exec('/bin/ps', ['-p', `${worker.pid},${native.pid}`, '-o', 'pid=,time=,rss=']);
      const processes = stdout.trim().split('\n').filter(Boolean).map(line => {
        const [pid, cpu, rss] = line.trim().split(/\s+/);
        return { pid: Number(pid), cpuSeconds: cpu.split(':').reduce((n, part) => n * 60 + Number(part), 0), rssMiB: Number(rss) / 1024 };
      });
      samples.push({ at: Date.now(), elapsed, processes });
      if (native.exitCode !== null || native.signalCode) break;
      await sleep(400);
    }
    const end = await Promise.race([nativeExit, sleep(5000).then(() => null)]);
    verify(end?.code === 0, 'Native acceptance exits cleanly after completion holds');
    const ui = (await readFile(join(report, 'native.jsonl'), 'utf8')).trim().split('\n').filter(Boolean).map(JSON.parse);
    const activeUI = ui.filter(s => s.at >= started + 2000);
    verify(ui.filter(s => s.at < started - 200).every(s => s.rows.length === 0), 'No historical rows flash at startup');
    verify(activeUI.some(s => s.visible && s.rows.length === 3), 'Native float shows all three parallel tasks');
    const ids = tasks.map(t => `codex:${t.id}`);
    verify(activeUI.filter(s => s.visible).every(s => s.rows.every((row, i, rows) => i === 0 || ids.indexOf(rows[i - 1].key) < ids.indexOf(row.key))), 'Visible rows retain arrival order');
    const waitRows = activeUI.filter(s => s.visible && s.at > started + 11500 && s.at < started + 23500).flatMap(s => s.rows.filter(r => r.key === 'codex:trading'));
    verify(waitRows.length > 0 && waitRows.every(r => r.waiting), 'Waiting task uses the blue badge in visible samples');
    verify(waitRows.some(r => r.badge === '等待输入') && waitRows.some(r => r.badge === '↵'), 'Full and compact waiting labels both render');
    verify(activeUI.filter(s => s.mode === 'hidden').every(s => !s.visible && s.pollInterval === 3 && s.rows.every(r => !r.animated)), 'Hidden panel uses 3-second fallback and stops decorative animation');
    verify(activeUI.filter(s => s.elapsed > 17.5).every(s => !s.loadingRing), 'Restore never reintroduces the loading ring');
    for (const t of tasks) {
      const key = `codex:${t.id}`;
      verify(activeUI.some(s => s.visible && s.rows.some(r => r.key === key && r.percent > 0 && r.percent < 100)), `${t.id}: native percent advances`);
      const full = activeUI.filter(s => s.visible && s.rows.some(r => r.key === key && r.percent === 100));
      // Samples are 0.5–0.75 s apart; a five-second hold must span at least 4 s
      // of observed 100% frames, including across the compact-to-wide resize.
      verify(full.length > 1 && full.at(-1).at - full[0].at >= 4000, `${t.id}: native 100% remains visible for the completion hold`);
      verify(activeUI.filter(s => s.at > started + (t.end + 7) * 1000).every(s => !s.rows.some(r => r.key === key)), `${t.id}: ended row disappears without returning`);
    }
    verify(ui.at(-1).rows.length === 0, 'Final native float contains no ended tasks');
    verify(workerSamples.every(s => s.bounds.every(t => t.seen <= 2000 && t.history <= 12 && t.finished <= 2000)), 'Bookkeeping remains bounded');
    const latency = transitions.map(t => t.latencyMs).sort((a, b) => a - b);
    const resources = [worker.pid, native.pid].map(pid => {
      // macOS ps can briefly return a reaped/zombie entry with zero RSS and a
      // reset CPU counter. It is process exit, not a negative CPU measurement.
      const points = samples.flatMap(s => s.processes.filter(p => p.pid === pid && p.rssMiB > 0).map(p => ({ ...p, at: s.at })));
      const first = points[0], last = points.at(-1);
      return { role: pid === worker.pid ? 'codex-backend' : 'native-test', pid,
        cpuPercent: 100000 * (last.cpuSeconds - first.cpuSeconds) / (last.at - first.at),
        firstRSSMiB: first.rssMiB, lastRSSMiB: last.rssMiB, maxRSSMiB: Math.max(...points.map(p => p.rssMiB)) };
    });
    const summary = { synthetic: true, onlySource: 'codex', seconds: (Date.now() - started) / 1000, tasks,
      checks, failures, streamFrames, transitions: transitions.length,
      latencyMs: { median: latency[Math.floor(latency.length / 2)], p95: latency[Math.floor(latency.length * 0.95)], max: latency.at(-1) },
      resources, nativeError, limitations: ['Short run cannot establish absence of long-term leaks.', 'CPU/RSS include test sampling and assertions; native uses a simulated host window.', 'Known-plan estimates are checked against synthetic records, not the semantic completion of real work.'] };
    await writeFile(join(report, 'summary.json'), JSON.stringify(summary, null, 2));
    await writeFile(join(report, 'observations.json'), JSON.stringify({ transitions, samples, workerSamples }));
    console.log(JSON.stringify({ report, ...summary }, null, 2));
    done = true;
    controller.abort(); await streamWork;
    worker.send('stop'); await workerExit;
    if (failures.length) process.exitCode = 1;
  } finally {
    controller?.abort();
    if (native && native.exitCode === null && !native.signalCode) native.kill('SIGTERM');
    if (worker?.connected) worker.send('stop');
    if (!done) console.error(`Incomplete run; diagnostics: ${report}`);
    await rm(dir, { recursive: true, force: true });
  }
}
