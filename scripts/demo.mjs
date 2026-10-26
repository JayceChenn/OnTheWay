import { randomUUID } from 'node:crypto';
import { setTimeout } from 'node:timers/promises';
import { readConnection, sendEvents } from '../src/connection.mjs';

const sessionId = `demo-${randomUUID().slice(0, 8)}`;
const plan = ['理解任务与读取项目', '实现功能', '运行检查', '交付结果'].map((label, i) => ({ id: String(i), label, status: 'pending' }));
try {
  const connection = await readConnection();
  const send = (type, fields = {}) => sendEvents([{ id: randomUUID(), source: 'demo', sessionId, type, at: Date.now(), ...fields }], connection);
  await send('start', { title: '演示 · 构建 OnTheWay', workspace: '示例项目' });
  for (let i = 0; i < plan.length; i++) {
    plan[i].status = 'in_progress';
    await send('plan', { plan });
    await setTimeout(1600);
    if (i === 1) { await send('waiting', { detail: '演示：等待授权' }); await setTimeout(2000); await send('activity', { detail: '演示：授权后继续' }); }
    plan[i].status = 'completed';
    await send('plan', { plan });
  }
  await send('completed', { detail: '演示接入方明确报告完成' });
  console.log('演示结束。所有事件标记为 demo，不代表真实平台任务。');
} catch { console.error('无法发送演示事件，请先运行 npm start。'); process.exitCode = 1; }
