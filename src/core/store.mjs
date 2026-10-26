import { validateEvent } from './events.mjs';
import { passiveEstimate } from './passive-estimate.mjs';

export const STALE_MS = 120_000;
const terminal = new Set(['stopped', 'completed', 'failed', 'interrupted', 'closed']);
const descriptions = { start: '任务开始', input: '新输入，重新估算任务工作量', activity: '任务进行中', 'tool-start': '正在使用工具', 'tool-end': '工具已返回', plan: '任务清单已更新', waiting: '等待用户操作', paused: '任务已暂停', stopped: '本轮回复结束', completed: '接入方已报告完成', failed: '运行失败', interrupted: '任务已中断', closed: '会话已关闭' };

/** Progress is a heuristic, never a measure of correctness or token consumption. */
export function estimate(task, now, samples = []) {
  const stale = !terminal.has(task.status) && now - task.updatedAt > STALE_MS;
  const done = task.plan.filter(step => step.status === 'completed').length;
  let totalWork = task.plan.reduce((sum, step) => sum + (step.weight ?? 1), 0);
  let completedWork = task.plan.reduce((sum, step) => sum + (step.weight ?? 1) * (step.status === 'completed' ? 1 : step.status === 'pending' ? 0 : step.completion ?? 0.25), 0);
  let percent = null;
  let basis = '尚无足够信息';
  let confidence = 'unknown';
  if (task.plan.length) {
    percent = Math.min(99, Math.round(100 * completedWork / totalWork));
    basis = `预计总工作量 ${totalWork} 单位，已完成约 ${Number(completedWork.toFixed(2))}；清单 ${done}/${task.plan.length} 项完成。未报告细分比例的进行中步骤按 25% 估算`;
    confidence = 'medium';
  } else if (task.toolsDone > 0 || task.activeTools.size > 0) {
    ({ percent, basis, totalWork, completedWork } = passiveEstimate(task.toolsDone + task.activeTools.size * 0.25, samples));
    confidence = 'low';
  }
  if (task.status === 'completed') {
    percent = 100;
    confidence = 'reported';
    basis = '接入方明确报告完成；不代表结果已独立验收';
  }
  if (task.status === 'stopped') basis += '。本轮已停止回复，目标完成情况未确认';
  if (stale) basis += '。长时间没有事件，运行状态待确认';
  return { percent, confidence, basis, stale, done, total: task.plan.length, totalWork, completedWork };
}

export class TaskStore {
  constructor({ limit = 100 } = {}) {
    this.tasks = new Map(); this.limit = limit; this.workSamples = new Map();
    // Weak keys cannot keep evicted/closed-source task generations alive.
    this.snapshots = new WeakMap(); this.snapshotBuilds = 0;
  }
  clearSource(source) { for (const [key, task] of this.tasks) if (task.source === source) this.tasks.delete(key); this.workSamples.delete(source); }

  setTitle(source, sessionId, title) {
    const task = this.tasks.get(`${source}:${sessionId}`);
    if (task && typeof title === 'string' && title.trim() && task.title !== title.slice(0, 1000)) {
      task.title = title.slice(0, 1000); this.snapshots.delete(task); return true;
    }
    return false;
  }

  ingest(raw) {
    const event = validateEvent(raw);
    const key = `${event.source}:${event.sessionId}`;
    let task = this.tasks.get(key);
    if (task?.seen.has(event.id)) return false;
    if (event.type === 'metadata') {
      if (task && event.title) this.setTitle(event.source, event.sessionId, event.title);
      return Boolean(task);
    }
    if (task && event.at < task.updatedAt) return false;
    if (task && event.inputVersion !== undefined && event.inputVersion !== task.inputVersion) return false;
    if (task && event.turnId && task.turnId && event.turnId !== task.turnId && event.type !== 'start') return false;
    if (event.type === 'closed' && !task) return false;
    if (!task || event.type === 'start' || event.type === 'input') {
      const previous = task;
      task = {
        key, source: event.source, sessionId: event.sessionId, turnId: event.turnId,
        title: event.title || previous?.title || `${event.source} 会话`,
        workspace: event.workspace || previous?.workspace || '',
        round: (previous?.round || 0) + (event.type === 'input' && previous ? 0 : 1), inputVersion: (previous?.inputVersion || 0) + 1, status: 'running',
        startedAt: event.at, updatedAt: event.at, toolsDone: 0,
        activeTools: new Map(), finishedTools: new Set(), plan: [],
        sampled: false,
        seen: previous?.seen || new Set(), history: [], scopeChanged: false,
      };
      this.tasks.set(key, task);
      while (this.tasks.size > this.limit) {
        const oldest = [...this.tasks.values()].sort((a, b) => (terminal.has(a.status) ? 0 : 1) - (terminal.has(b.status) ? 0 : 1) || a.updatedAt - b.updatedAt)[0];
        this.tasks.delete(oldest.key);
      }
    }
    task.seen.add(event.id);
    if (task.seen.size > 2000) task.seen.delete(task.seen.values().next().value);
    if (terminal.has(task.status) && event.type !== 'start' && event.type !== 'closed') {
      // Stop hooks may be followed by another hook continuing this same turn.
      if (task.status !== 'stopped' || !['activity', 'tool-start', 'plan'].includes(event.type)) return false;
    }
    task.updatedAt = event.at;
    this.snapshots.delete(task);
    if (event.title) task.title = event.title;
    if (event.turnId) task.turnId = event.turnId;
    if (event.type === 'waiting' || event.type === 'paused') task.status = event.type;
    else if (terminal.has(event.type)) task.status = event.type;
    else task.status = 'running';
    if (event.type === 'tool-start' && event.toolId && !task.finishedTools.has(event.toolId)) task.activeTools.set(event.toolId, event.tool || '工具');
    if (event.type === 'tool-end') {
      if (!event.toolId || !task.finishedTools.has(event.toolId)) task.toolsDone++;
      if (event.toolId) {
        task.activeTools.delete(event.toolId);
        task.finishedTools.add(event.toolId);
        if (task.finishedTools.size > 2000) task.finishedTools.delete(task.finishedTools.values().next().value);
      }
    }
    if (event.type === 'plan') {
      task.scopeChanged ||= task.plan.length > 0 && task.plan.map(s => `${s.label}:${s.weight}`).join('\n') !== event.plan.map(s => `${s.label}:${s.weight}`).join('\n');
      task.plan = event.plan;
    }
    if (terminal.has(task.status)) task.activeTools.clear();
    if (['stopped', 'completed'].includes(task.status) && !task.sampled && task.toolsDone > 0) {
      const samples = this.workSamples.get(task.source) || [];
      samples.push(task.toolsDone);
      this.workSamples.set(task.source, samples.slice(-80));
      task.sampled = true;
    }
    task.detail = event.detail || event.tool || descriptions[event.type];
    task.history.push({ type: event.type, at: event.at, detail: task.detail });
    task.history = task.history.slice(-12);
    return true;
  }

  snapshot(now = Date.now()) {
    return [...this.tasks.values()].sort((a, b) => a.startedAt - b.startedAt || (a.key < b.key ? -1 : a.key > b.key ? 1 : 0)).map(task => {
      const samples = this.workSamples.get(task.source);
      const stale = !terminal.has(task.status) && now - task.updatedAt > STALE_MS;
      const cached = this.snapshots.get(task);
      if (cached && cached.samples === samples && cached.stale === stale) return cached.value;
      const { seen, finishedTools, activeTools, sampled, ...publicTask } = task;
      const value = { ...publicTask, activeTools: [...activeTools.values()], progress: estimate(task, now, samples) };
      this.snapshots.set(task, { samples, stale, value }); this.snapshotBuilds++;
      // Consumers serialize these read-only views; events are the only mutator.
      return value;
    });
  }
}
