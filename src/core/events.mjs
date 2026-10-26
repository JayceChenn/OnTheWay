export const SOURCES = ['codex', 'claude', 'deepseek', 'demo'];
export const TYPES = ['start', 'input', 'activity', 'tool-start', 'tool-end', 'plan', 'waiting', 'paused', 'stopped', 'completed', 'failed', 'interrupted', 'closed', 'metadata'];
const text = (value, max = 240) => typeof value === 'string' && value.length > 0 && value.length <= max;

/** Validate at the boundary; return only known, bounded fields. */
export function validateEvent(input) {
  if (!input || typeof input !== 'object' || Array.isArray(input)) throw new Error('Expected an event object');
  if (!SOURCES.includes(input.source) || !TYPES.includes(input.type)) throw new Error('Unknown source or event type');
  if (!text(input.id) || !text(input.sessionId)) throw new Error('id and sessionId are required');
  if (!Number.isSafeInteger(input.at) || input.at < 0 || input.at > Date.now() + 60_000) throw new Error('Invalid event timestamp');
  const event = { id: input.id, source: input.source, sessionId: input.sessionId, type: input.type, at: input.at };
  if (input.inputVersion !== undefined) {
    if (!Number.isSafeInteger(input.inputVersion) || input.inputVersion < 1) throw new Error('Invalid input version');
    event.inputVersion = input.inputVersion;
  }
  for (const key of ['turnId', 'title', 'workspace', 'tool', 'toolId', 'detail']) {
    if (input[key] !== undefined) {
      if (!text(input[key])) throw new Error(`Invalid ${key}`);
      event[key] = input[key];
    }
  }
  if (input.type === 'plan') {
    if (!Array.isArray(input.plan) || input.plan.length > 100) throw new Error('Plan must contain at most 100 steps');
    const ids = new Set();
    event.plan = input.plan.map(step => {
      if (!step || !text(step.id) || !text(step.label) || !['pending', 'in_progress', 'completed'].includes(step.status) || ids.has(step.id)) throw new Error('Invalid or duplicate plan step');
      ids.add(step.id);
      const weight = step.weight ?? 1;
      if (!Number.isFinite(weight) || weight <= 0 || weight > 10000) throw new Error('Invalid step weight');
      if (step.completion !== undefined && (!Number.isFinite(step.completion) || step.completion < 0 || step.completion > 1)) throw new Error('Invalid step completion');
      return { id: step.id, label: step.label, status: step.status, weight, ...(step.completion !== undefined ? { completion: step.completion } : {}) };
    });
  }
  return event;
}
