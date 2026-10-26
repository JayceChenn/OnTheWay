/** Verified against DeepSeek Harness 0.2.1-rc.2 packaged event producers. */
export function normalizeDeepSeek(session, event, at = Date.now(), title) {
  if (!session?.id || !event?.type || !Number.isSafeInteger(event.seq)) return null;
  if (session.header?.origin === 'subagent') return null;
  const data = event.data || {};
  const base = { id: `${session.id}:${event.seq}`, source: 'deepseek', sessionId: String(session.id), at };
  if (typeof title === 'string' && title.trim()) base.title = title.slice(0, 240);
  if (data.turn !== undefined) base.turnId = String(data.turn);
  const make = (type, fields = {}) => ({ ...base, type, ...fields });
  switch (event.type) {
    case 'turn/start': return make('start', { title: base.title || `DeepSeek · ${String(session.id).slice(0, 8)}`, detail: '开始新一轮任务' });
    case 'session/title': return typeof data.title === 'string' && data.title.trim() ? make('metadata', { title: data.title.slice(0, 240) }) : null;
    case 'step/start': return make('activity', { detail: '模型正在处理' });
    case 'tool/call': return make('tool-start', { tool: String(data.name || '工具').slice(0, 240), toolId: String(data.callId), detail: '正在调用工具' });
    case 'tool/result': {
      const callId = data.message?.toolCallId ?? data.message?.source?.callId;
      return callId ? make('tool-end', { toolId: String(callId), detail: '工具已返回' }) : null;
    }
    case 'approval/asked': return make('waiting', { detail: '等待用户确认工具操作' });
    case 'approval/decided': return make('activity', { detail: '审批已处理' });
    case 'todo/write': {
      if (!Array.isArray(data.todos) || data.todos.length > 100) return null;
      // Preserve task state, but deliberately omit task text from this adapter.
      const plan = data.todos.map((todo, index) => ({ id: String(index), label: `步骤 ${index + 1}`, status: todo.status }));
      if (!plan.every(step => ['pending', 'in_progress', 'completed'].includes(step.status))) return null;
      return make('plan', { plan, detail: '任务清单已更新' });
    }
    case 'turn/end': {
      const reason = data.reason?.kind;
      if (reason === 'aborted' || reason === 'interrupted') return make('interrupted', { detail: '任务已中断' });
      if (reason === 'blocked') return make('paused', { detail: '任务已阻塞，请在原应用查看原因' });
      if (reason === 'error' || reason === 'max-tokens') return make('failed', { detail: '运行因错误或限制停止' });
      // Completed is an agent turn outcome, not independent goal verification.
      return make('stopped', { detail: reason === 'completed' ? '本轮回复结束，目标完成情况未确认' : '本轮已停止，请在原应用查看原因' });
    }
    default: return null;
  }
}
