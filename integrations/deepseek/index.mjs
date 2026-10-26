import { readFile } from 'node:fs/promises';
import { normalizeDeepSeek } from './adapter.mjs';

export const name = 'ontheway';
export const inject = ['sessions'];

export function apply(ctx, config = {}) {
  let pending = Promise.resolve();
  let queued = 0;
  let disposed = false;
  ctx.on('dispose', () => { disposed = true; });
  ctx.on('session/event', (session, event) => {
    let title;
    try { title = ctx.get?.('sessionTitle')?.get(session)?.title; } catch { /* Optional title projection. */ }
    const normalized = normalizeDeepSeek(session, event, Date.now(), title);
    if (!normalized || !config.connectionFile || disposed || queued >= 100) return;
    queued++;
    // Do not return the network promise to the agent's event emitter.
    // Serial forwarding preserves ordering without delaying model execution.
    pending = pending.then(async () => {
      if (disposed) return;
      const connection = JSON.parse(await readFile(config.connectionFile, 'utf8'));
      const url = new URL(connection.url);
      if (url.protocol !== 'http:' || url.hostname !== '127.0.0.1' || !/^[a-f0-9]{64}$/.test(connection.token)) return;
      const response = await fetch(`${connection.url}/api/events`, {
        method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${connection.token}` },
        body: JSON.stringify(normalized), signal: AbortSignal.timeout(800), redirect: 'error',
      });
      await response.arrayBuffer();
    }).catch(() => { /* A progress viewer must not break the agent. */ }).finally(() => { queued--; });
  });
}
