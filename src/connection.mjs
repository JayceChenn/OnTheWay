import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { resolve } from 'node:path';

export const connectionPath = process.env.ONTHEWAY_CONNECTION_FILE
  ? resolve(process.env.ONTHEWAY_CONNECTION_FILE)
  : fileURLToPath(new URL('../.ontheway/connection.json', import.meta.url));

export async function readConnection(path = connectionPath) {
  const connection = JSON.parse(await readFile(path, 'utf8'));
  const url = new URL(connection.url);
  if (url.protocol !== 'http:' || url.hostname !== '127.0.0.1' || !/^[a-f0-9]{64}$/.test(connection.token)) throw new Error('Invalid local connection');
  return connection;
}

export async function sendEvents(events, connection) {
  for (const event of events) {
    const response = await fetch(`${connection.url}/api/events`, {
      method: 'POST', headers: { 'content-type': 'application/json', authorization: `Bearer ${connection.token}` },
      body: JSON.stringify(event), signal: AbortSignal.timeout(800), redirect: 'error',
    });
    const result = await response.json();
    if (!response.ok) throw new Error(`Event rejected (${response.status})`);
    if (result.accepted === false) throw new Error('Event superseded by a newer task input');
  }
}
