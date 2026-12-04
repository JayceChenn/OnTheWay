import { execFile } from 'node:child_process';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import { isAbsolute, join } from 'node:path';
import { createInterface } from 'node:readline/promises';
import { startServer } from '../../src/server.mjs';
import { PLATFORMS } from '../../src/sharing.mjs';

export function parseSelection(answer) {
  if (!answer.trim()) return [];
  const sources = answer.toLowerCase().trim().split(/[\s,，]+/);
  if (!sources.every(id => PLATFORMS.includes(id))) throw new Error('Unknown Agent. Use codex, claude or deepseek.');
  return [...new Set(sources)];
}

export async function startPreview(sources, { home = homedir(), env = process.env } = {}) {
  if (!sources.length || !sources.every(id => PLATFORMS.includes(id))) throw new Error('Select an Agent first.');
  const local = env.LOCALAPPDATA || join(home, 'AppData', 'Local');
  const roaming = env.APPDATA || join(home, 'AppData', 'Roaming');
  const codex = env.CODEX_HOME && isAbsolute(env.CODEX_HOME) ? env.CODEX_HOME : join(home, '.codex');
  const parent = join(local, 'OnTheWay Preview', 'runtime');
  await mkdir(parent, { recursive: true });
  const dir = await mkdtemp(join(parent, 'session-'));
  try {
    await writeFile(join(dir, 'sharing.json'), JSON.stringify({ version: 1, decided: true, sources }), { mode: 0o600 });
    const app = await startServer({
      port: 0, path: join(dir, 'connection.json'),
      codex: { root: join(codex, 'sessions'), index: join(codex, 'session_index.jsonl') },
      claude: { root: join(roaming, 'Claude', 'claude-code-sessions'), projects: join(home, '.claude', 'projects') },
      deepseek: { root: join(home, '.dsh', 'sessions') },
    });
    return { url: app.url, async close() {
      try { await app.close(); } finally { await rm(dir, { recursive: true, force: true }); }
    } };
  } catch (error) {
    await rm(dir, { recursive: true, force: true });
    throw error;
  }
}

async function main() {
  if (process.platform !== 'win32') throw new Error('This preview launcher requires Windows.');
  console.log('OnTheWay | Windows 开发预览\n仅本次运行读取所选 Agent 的本地任务记录，展示任务名称、估算进度及等待状态。');
  const terminal = createInterface({ input: process.stdin, output: process.stdout });
  let sources;
  try {
    const answer = await terminal.question('允许哪些 Agent？输入 codex、claude、deepseek 的名称，用空格分隔；直接回车退出： ');
    sources = parseSelection(answer);
  } finally { terminal.close(); }
  if (!sources.length) return;
  const app = await startPreview(sources);
  let closing;
  const stop = () => { closing ??= app.close().catch(() => { process.exitCode = 1; }); };
  process.once('SIGINT', stop);
  process.once('SIGTERM', stop);
  console.log(`本机任务面板 ${app.url}\n按 Ctrl+C 停止读取。再次打开时可重新选择授权。`);
  execFile(join(process.env.SystemRoot, 'System32', 'rundll32.exe'), ['url.dll,FileProtocolHandler', app.url], error => {
    if (error) console.error('请在浏览器打开上面的本机地址。');
  });
}

if (import.meta.main) main().catch(error => { console.error(error.message); process.exitCode = 1; });
