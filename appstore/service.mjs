import { realpathSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { startServer } from '../src/server.mjs';

// Mac App Store entry. The sandbox points homedir() at the app container, so the
// native app passes the real, user-granted Agent folders explicitly.
export function serviceOptions(argv) {
  const option = name => { const i = argv.indexOf(name); return i < 0 || !argv[i + 1] ? undefined : argv[i + 1]; };
  // Omit missing values: adapters spread options over their defaults.
  const defined = value => Object.fromEntries(Object.entries(value).filter(([, v]) => v !== undefined));
  return {
    codex: defined({ root: option('--codex-root'), index: option('--codex-index') }),
    claude: defined({ root: option('--claude-root'), projects: option('--claude-projects') }),
    deepseek: defined({ root: option('--deepseek-root') }),
  };
}

const mainPath = process.argv[1] && (() => { try { return realpathSync(process.argv[1]); } catch { return undefined; } })();
if (mainPath === fileURLToPath(import.meta.url)) {
  const port = Number(process.env.ONTHEWAY_PORT || 0);
  if (!Number.isInteger(port) || port < 0 || port > 65535) throw new Error('Invalid ONTHEWAY_PORT');
  try {
    const app = await startServer({ port, ...serviceOptions(process.argv) });
    for (const signal of ['SIGINT', 'SIGTERM']) process.once(signal, async () => { await app.close(); process.exit(0); });
  } catch {
    console.error('OnTheWay 启动失败，请检查本地目录权限。');
    process.exitCode = 1;
  }
}
