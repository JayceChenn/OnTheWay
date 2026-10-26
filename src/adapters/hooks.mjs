import { randomUUID } from 'node:crypto';
import { basename } from 'node:path';

const short = value => typeof value === 'string' ? value.slice(0, 240) : undefined;
const waitingTools = new Set(['AskUserQuestion', 'request_user_input', 'request_user_input_async']);

/** Convert documented hook payloads; do not retain prompts, commands, outputs or transcripts. */
export function normalizeHook(source, input, at = Date.now()) {
  if (!['codex', 'claude', 'deepseek'].includes(source)) throw new Error('Unsupported hook source');
  if (!input || typeof input.session_id !== 'string' || !input.session_id) throw new Error('Missing session_id');
  // Child agents must not terminate or overwrite their parent's plan.
  if (input.agent_id || ['SubagentStart', 'SubagentStop', 'SessionStart'].includes(input.hook_event_name)) return [];
  const base = { source, sessionId: short(input.session_id), at };
  if (input.turn_id) base.turnId = short(input.turn_id);
  if (typeof input.cwd === 'string') base.workspace = short(basename(input.cwd));
  const make = (type, fields = {}) => ({ ...base, id: randomUUID(), type, ...fields });
  const tool = short(input.tool_name) || '工具';
  const toolFields = { tool, ...(input.tool_use_id ? { toolId: short(input.tool_use_id) } : {}) };
  switch (input.hook_event_name) {
    case 'UserPromptSubmit': return [make('start', { title: `${base.workspace || source} · 当前任务`, detail: '收到新任务' })];
    case 'PermissionRequest': return [make('waiting', { detail: '等待授权', ...toolFields })];
    case 'PreToolUse': return [make(waitingTools.has(tool) ? 'waiting' : 'tool-start', { ...toolFields, detail: waitingTools.has(tool) ? '等待用户输入' : `正在使用 ${tool}` })];
    case 'PostToolUse': {
      const events = [make('tool-end', { ...toolFields, detail: `${tool} 已返回` })];
      const args = input.tool_input;
      const steps = tool === 'update_plan' ? args?.plan : tool === 'TodoWrite' ? args?.todos : undefined;
      if (Array.isArray(steps) && steps.length <= 100) {
        const plan = steps.map((step, i) => ({ id: String(i), label: short(step?.step ?? step?.content), status: step?.status }));
        if (plan.every(step => step.label && ['pending', 'in_progress', 'completed'].includes(step.status))) events.push(make('plan', { plan, detail: '任务清单已更新' }));
      }
      return events;
    }
    case 'PostToolUseFailure': return [make('tool-end', { ...toolFields, detail: `${tool} 失败，等待代理处理` })];
    case 'PreCompact': return [make('activity', { detail: '正在整理上下文' })];
    case 'Stop': {
      if (input.background_tasks?.length) return [make('activity', { detail: '回复已结束，仍有后台任务' })];
      return [make('stopped', { detail: '本轮回复结束，目标完成情况未确认' })];
    }
    case 'StopFailure': return [make('failed', { detail: '本轮因错误停止' })];
    case 'Interrupt': return [make('interrupted', { detail: '用户中断' })];
    case 'SessionEnd': return [make('closed', { detail: '会话已关闭' })];
    case 'Notification': return input.notification_type === 'permission_prompt' ? [make('waiting', { detail: '等待授权' })] : [];
    default: return [];
  }
}
