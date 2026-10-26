import { normalizeHook } from '../src/adapters/hooks.mjs';
import { readConnection, sendEvents } from '../src/connection.mjs';

// A monitor must never change the host's permission/continuation decisions.
const deadline = setTimeout(() => { process.stdout.write('{}\n'); process.exit(0); }, 1800);
try {
  const chunks = [];
  let size = 0;
  for await (const chunk of process.stdin) {
    size += chunk.length;
    if (size > 2_000_000) throw new Error('Hook input too large');
    chunks.push(chunk);
  }
  const input = JSON.parse(Buffer.concat(chunks).toString('utf8'));
  const events = normalizeHook(process.argv[2], input);
  if (events.length) await sendEvents(events, await readConnection());
} catch {
  // Offline or malformed input is intentionally non-blocking. Never echo raw data.
  if (process.env.ONTHEWAY_DEBUG === '1') process.stderr.write('OnTheWay: event not delivered; check local service and hook source.\n');
} finally { clearTimeout(deadline); process.stdout.write('{}\n'); }
