import { createServer } from 'node:http';
import { realpathSync } from 'node:fs';
import { randomBytes, timingSafeEqual } from 'node:crypto';
import { readFile, mkdir, writeFile, unlink } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { TaskStore } from './core/store.mjs';
import { connectionPath } from './connection.mjs';
import { watchCodexDirectory } from './adapters/codex-discovery.mjs';
import { watchClaudeDesktop } from './adapters/claude-desktop.mjs';
import { watchDeepSeekDesktop } from './adapters/deepseek-desktop.mjs';
import { createSharingReader, PLATFORMS } from './sharing.mjs';

const assets = new Map([
  ['/', ['index.html', 'text/html; charset=utf-8']],
  ['/app.js', ['app.js', 'text/javascript; charset=utf-8']],
  ['/style.css', ['style.css', 'text/css; charset=utf-8']],
  ['/brand-icon.png', ['brand-icon.png', 'image/png']],
  ['/favicon.png', ['favicon.png', 'image/png']],
]);

export function createApp({ token = randomBytes(32).toString('hex'), store = new TaskStore(), isAllowed = () => false, getSources = () => ({}), refreshSources = async () => ({}) } = {}) {
  const clients = new Set();
  let pendingPublish;
  const snapshot = (sources = getSources()) => {
    return { tasks: store.snapshot().filter(task => !sources[task.source] || sources[task.source].status === 'ready'), sources, now: Date.now() };
  };
  const publish = () => {
    if (!clients.size) return;
    const data = `data: ${JSON.stringify(snapshot())}\n\n`;
    for (const client of clients) {
      if (!client.write(data)) client.destroy();
    }
  };
  const queuePublish = () => {
    if (!clients.size || pendingPublish) return;
    pendingPublish = setTimeout(() => { pendingPublish = undefined; publish(); }, 40);
    pendingPublish.unref();
  };
  const server = createServer(async (req, res) => {
    const reply = (status, value) => { res.writeHead(status, { 'content-type': 'application/json' }); res.end(JSON.stringify(value)); };
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Cache-Control', 'no-store');
    res.setHeader('Content-Security-Policy', "default-src 'self'; script-src 'self'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'");
    const authority = `127.0.0.1:${server.address().port}`;
    if (req.headers.host !== authority || (req.headers.origin && req.headers.origin !== `http://${authority}`) || req.headers['sec-fetch-site'] === 'cross-site') return reply(403, { error: 'Local requests only' });
    const requestURL = new URL(req.url, `http://${authority}`);
    const pathname = requestURL.pathname;
    try {
      if (req.method === 'GET' && pathname === '/api/tasks') {
        const refreshed = requestURL.searchParams.get('refresh') === '1' ? await refreshSources() : {};
        return reply(200, snapshot({ ...getSources(), ...refreshed }));
      }
      if (req.method === 'GET' && pathname === '/api/stream') {
        if (clients.size >= 20) return reply(503, { error: 'Too many viewers' });
        res.writeHead(200, { 'content-type': 'text/event-stream', connection: 'keep-alive' });
        clients.add(res);
        res.write(`data: ${JSON.stringify(snapshot())}\n\n`);
        res.on('close', () => clients.delete(res));
        return;
      }
      if (req.method === 'POST' && pathname === '/api/events') {
        const provided = Buffer.from(req.headers.authorization || '');
        const expected = Buffer.from(`Bearer ${token}`);
        if (provided.length !== expected.length || !timingSafeEqual(provided, expected)) return reply(401, { error: 'Authentication required' });
        if (req.headers['content-type'] !== 'application/json') return reply(415, { error: 'Expected application/json' });
        const chunks = [];
        let size = 0;
        for await (const chunk of req) {
          size += chunk.length;
          if (size > 65_536) { reply(413, { error: 'Event too large' }); req.resume(); return; }
          chunks.push(chunk);
        }
        const event = JSON.parse(Buffer.concat(chunks).toString('utf8'));
        if (event.source !== 'demo' && !isAllowed(event.source)) return reply(403, { error: 'Task sharing is not authorized. Open OnTheWay sharing settings.' });
        const changed = store.ingest(event);
        reply(200, { accepted: changed });
        if (changed) publish();
        return;
      }
      if (req.method === 'GET' && assets.has(pathname)) {
        const [file, type] = assets.get(pathname);
        const body = await readFile(new URL(`../web/${file}`, import.meta.url));
        res.writeHead(200, { 'content-type': type }); res.end(body); return;
      }
      reply(404, { error: 'Not found' });
    } catch {
      if (!res.headersSent) reply(400, { error: 'Invalid event or request' });
      else res.end();
    }
  });
  server.requestTimeout = 5000;
  // Keep the local event stream alive without serializing unchanged snapshots.
  const timer = setInterval(() => { for (const client of clients) if (!client.write(': keepalive\n\n')) { client.destroy(); clients.delete(client); } }, 15000);
  timer.unref();
  const close = async () => {
    clearInterval(timer);
    clearTimeout(pendingPublish);
    for (const client of clients) client.end();
    await new Promise(resolve => server.close(resolve));
  };
  return { server, store, token, close, queuePublish };
}

export async function startServer({ port = 4318, path = connectionPath, codex = {}, claude = {}, deepseek = {} } = {}) {
  const sharingPath = join(dirname(path), 'sharing.json');
  const readSharing = createSharingReader(sharingPath);
  let sharing = await readSharing();
  const allowed = source => sharing.sources.includes(source);
  const sources = Object.fromEntries(PLATFORMS.map(source => [source, { status: allowed(source) ? 'loading' : 'disabled', progress: 0 }]));
  let refreshing;
  const app = createApp({ isAllowed: allowed, getSources: () => sources, refreshSources: () => {
    refreshing ??= (async () => {
      const result = {};
      await Promise.all([['codex', stopWatching], ['claude', stopClaude], ['deepseek', stopDeepSeek]].map(async ([source, watcher]) => {
        if (!allowed(source) || !watcher) { result[source] = sources[source]; return; }
        const ready = await watcher.refresh();
        result[source] = allowed(source) ? { status: ready ? 'ready' : 'loading', progress: ready ? 1 : 0 }
          : { status: 'disabled', progress: 0 };
      }));
      return result;
    })().finally(() => { refreshing = undefined; });
    return refreshing;
  } });
  const loading = source => state => {
    // Later discovery is buffered per session; do not blank already verified rows.
    if (allowed(source) && (sources[source].status !== 'ready' || state.status === 'ready')) {
      if (sources[source].status !== state.status || sources[source].progress !== state.progress) { sources[source] = state; app.queuePublish(); }
    }
  };
  const ingest = source => event => {
    if (!allowed(source)) return false;
    const changed = app.store.ingest(event); if (changed) app.queuePublish(); return changed;
  };
  const setTitle = source => (...args) => { if (allowed(source) && app.store.setTitle(...args)) app.queuePublish(); };
  let stopWatching;
  let stopClaude;
  let stopDeepSeek;
  let syncing = false;
  let closing = false;
  let inflight = Promise.resolve();
  const reloadSharing = async () => {
    if (syncing || closing) return;
    syncing = true;
    try {
      sharing = await readSharing();
      for (const source of PLATFORMS) {
        if (!allowed(source)) { app.store.clearSource(source); sources[source] = { status: 'disabled', progress: 0 }; }
        else if (sources[source].status === 'disabled') sources[source] = { status: 'loading', progress: 0 };
      }
      if (!allowed('codex') && stopWatching) { await stopWatching(); stopWatching = undefined; }
      if (!allowed('claude') && stopClaude) { await stopClaude(); stopClaude = undefined; }
      if (!allowed('deepseek') && stopDeepSeek) { await stopDeepSeek(); stopDeepSeek = undefined; }
      if (allowed('deepseek') && !stopDeepSeek) {
        stopDeepSeek = await watchDeepSeekDesktop(deepseek, {
          loading: loading('deepseek'),
          ingest: ingest('deepseek'), setTitle: setTitle('deepseek'),
        });
      }
      if (allowed('claude') && !stopClaude) {
        stopClaude = await watchClaudeDesktop(claude, {
          loading: loading('claude'),
          ingest: ingest('claude'), setTitle: setTitle('claude'),
        });
      }
      if (allowed('codex') && !stopWatching && (codex.selected || codex.root)) {
        stopWatching = await watchCodexDirectory(codex, {
          loading: loading('codex'),
          ingest: ingest('codex'), setTitle: setTitle('codex'),
        });
      }
      if (allowed('codex') && !codex.selected && !codex.root) sources.codex = { status: 'ready', progress: 1 };
    } finally { syncing = false; }
  };
  await new Promise((resolve, reject) => { app.server.once('error', reject); app.server.listen(port, '127.0.0.1', resolve); });
  const url = `http://127.0.0.1:${app.server.address().port}`;
  try {
    await mkdir(dirname(path), { recursive: true, mode: 0o700 });
    await writeFile(path, JSON.stringify({ url, token: app.token }), { mode: 0o600 });
  } catch (error) { await app.close(); throw error; }
  await reloadSharing().catch(() => {});
  const sharingTimer = setInterval(() => { if (!syncing) inflight = reloadSharing().catch(() => {}); }, 500);
  sharingTimer.unref();
  return { ...app, url, reloadSharing, async close() {
    closing = true;
    clearInterval(sharingTimer);
    await inflight;
    await refreshing;
    await stopWatching?.();
    await stopClaude?.();
    await stopDeepSeek?.();
    await app.close();
    try {
      const current = JSON.parse(await readFile(path, 'utf8'));
      if (current.token === app.token) await unlink(path);
    } catch (error) { if (error.code !== 'ENOENT') throw error; }
  } };
}

// macOS temporary/install paths may resolve through /var -> /private/var.
const mainPath = process.argv[1] && (() => { try { return realpathSync(process.argv[1]); } catch { return undefined; } })();
if (mainPath === fileURLToPath(import.meta.url)) {
  const port = Number(process.env.ONTHEWAY_PORT || 4318);
  if (!Number.isInteger(port) || port < 0 || port > 65535) throw new Error('Invalid ONTHEWAY_PORT');
  try {
    const option = name => { const i = process.argv.indexOf(name); return i < 0 ? undefined : process.argv[i + 1]; };
    const selected = option('--codex-session');
    const root = option('--codex-root');
    const app = await startServer({ port, codex: { selected, root, index: option('--codex-index') } });
    console.log(`OnTheWay → ${app.url}\n仅监听本机；Ctrl+C 停止。`);
    for (const signal of ['SIGINT', 'SIGTERM']) process.once(signal, async () => { await app.close(); process.exit(0); });
  } catch (error) {
    console.error(error.code === 'EADDRINUSE' ? '端口已被占用。请检查已有 OnTheWay，或设置 ONTHEWAY_PORT。' : 'OnTheWay 启动失败，请检查本地目录权限。');
    process.exitCode = 1;
  }
}
