import test from 'node:test';
import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { normalizeHook } from '../src/adapters/hooks.mjs';
import { normalizeDeepSeek } from '../integrations/deepseek/adapter.mjs';
import { hookConfig } from '../scripts/configure.mjs';

test('hooks discard prompt, command, response, and transcript path', () => {
  const input = { session_id: 's', hook_event_name: 'PostToolUse', cwd: '/private/work/project', tool_name: 'Bash', tool_use_id: 'call', prompt: 'SECRET', tool_input: { command: 'SECRET' }, tool_response: 'SECRET', transcript_path: '/SECRET' };
  const output = normalizeHook('claude', input);
  assert.ok(!JSON.stringify(output).includes('SECRET'));
  assert.equal(output[0].workspace, 'project');
  assert.equal(output[0].toolId, 'call');
});

test('plans normalize from Codex update_plan and Claude TodoWrite', () => {
  for (const source of ['codex', 'claude']) {
    const result = normalizeHook(source, { session_id: 's', hook_event_name: 'PostToolUse', tool_name: source === 'codex' ? 'update_plan' : 'TodoWrite', tool_input: source === 'codex' ? { plan: [{ step: '检查', status: 'completed' }] } : { todos: [{ content: '检查', status: 'completed' }] } });
    assert.equal(result[1].type, 'plan'); assert.equal(result[1].plan[0].label, '检查');
  }
});

test('child/session start ignored, waiting and background work are distinct', () => {
  const base = { session_id: 's' };
  assert.deepEqual(normalizeHook('codex', { ...base, hook_event_name: 'Stop', agent_id: 'child' }), []);
  assert.deepEqual(normalizeHook('claude', { ...base, hook_event_name: 'SessionStart' }), []);
  assert.equal(normalizeHook('codex', { ...base, hook_event_name: 'PermissionRequest' })[0].type, 'waiting');
  assert.equal(normalizeHook('claude', { ...base, hook_event_name: 'Stop', background_tasks: [{}] })[0].type, 'activity');
  assert.equal(normalizeHook('claude', { ...base, hook_event_name: 'Stop' })[0].type, 'stopped');
});

test('DeepSeek maps real event shapes without raw messages', () => {
  const session = { id: 'deepseek-session' };
  const event = (type, data) => ({ type, seq: 1, data });
  assert.equal(normalizeDeepSeek(session, event('turn/start', { turn: 3 })).turnId, '3');
  const result = normalizeDeepSeek(session, event('tool/result', { message: { source: { callId: 'c' }, content: 'SECRET' } }));
  assert.equal(result.toolId, 'c'); assert.ok(!JSON.stringify(result).includes('SECRET'));
  const plan = normalizeDeepSeek(session, event('todo/write', { todos: [{ content: 'SECRET', status: 'completed' }] }));
  assert.equal(plan.plan[0].label, '步骤 1');
  assert.equal(normalizeDeepSeek(session, event('turn/end', { reason: { kind: 'completed' } })).type, 'stopped');
  assert.equal(normalizeDeepSeek(session, event('turn/end', { reason: { kind: 'error' } })).type, 'failed');
  assert.equal(normalizeDeepSeek(session, event('turn/end', { reason: { kind: 'aborted' } })).type, 'interrupted');
});

test('DeepSeek uses projected titles and excludes subagents but preserves forks', () => {
  const event = { type: 'turn/start', seq: 1, data: { turn: 1 } };
  assert.equal(normalizeDeepSeek({ id: 's' }, event, 1000, '设计桌面悬浮窗').title, '设计桌面悬浮窗');
  assert.equal(normalizeDeepSeek({ id: 's', header: { origin: 'subagent' } }, event), null);
  assert.ok(normalizeDeepSeek({ id: 's', header: { parentSession: 'parent' } }, event));
  const rename = normalizeDeepSeek({ id: 's' }, { type: 'session/title', seq: 2, data: { title: '新的任务名称' } });
  assert.equal(rename.type, 'metadata');
  assert.equal(rename.title, '新的任务名称');
});

test('hook config has quoted paths, no permission output or async reordering', () => {
  const config = hookConfig('codex', '/node with space', "/path/it's hook.mjs");
  assert.match(config.hooks.Stop[0].hooks[0].command, /'\\''/);
  assert.equal(config.hooks.Stop[0].hooks[0].async, undefined);
  assert.throws(() => hookConfig('missing'));
});

test('malformed hook input exits successfully without echoing private data', async () => {
  const child = spawn(process.execPath, [fileURLToPath(new URL('../scripts/hook.mjs', import.meta.url)), 'codex']);
  let stdout = ''; let stderr = '';
  child.stdout.on('data', data => { stdout += data; });
  child.stderr.on('data', data => { stderr += data; });
  child.stdin.end('SECRET-invalid-json');
  const code = await new Promise(resolve => child.on('close', resolve));
  assert.equal(code, 0); assert.equal(stdout, '{}\n'); assert.ok(!stderr.includes('SECRET'));
});
