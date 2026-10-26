import { fileURLToPath } from 'node:url';

export function hookConfig(source, node = process.execPath, script = fileURLToPath(new URL('./hook.mjs', import.meta.url))) {
  if (!['codex', 'claude'].includes(source)) throw new Error('Choose codex or claude');
  const quote = value => `'${value.replaceAll("'", "'\\''")}'`;
  const command = `${quote(node)} ${quote(script)} ${source}`;
  const names = ['UserPromptSubmit', 'PreToolUse', 'PostToolUse', 'PermissionRequest', 'PreCompact', 'Stop', 'SessionEnd'];
  names.push(...(source === 'codex' ? ['Interrupt'] : ['PostToolUseFailure', 'StopFailure', 'Notification']));
  return { hooks: Object.fromEntries(names.map(name => [name, [{ hooks: [{ type: 'command', command, timeout: 3 }] }]])) };
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  try { console.log(JSON.stringify(hookConfig(process.argv[2]), null, 2)); }
  catch { console.error('用法: npm run hooks -- codex|claude（只输出配置，不覆盖已有设置）'); process.exitCode = 1; }
}
