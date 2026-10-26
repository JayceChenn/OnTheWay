const names = { codex: 'Codex', claude: 'Claude Code', deepseek: 'DeepSeek Harness', demo: '演示数据' };
const states = { running: '进行中', waiting: '等待你操作', stopped: '本轮回复结束', completed: '已报告完成', interrupted: '已中断', failed: '运行失败', closed: '会话已关闭' };
const confidence = { unknown: '信息不足', low: '低置信度', medium: '中等置信度', reported: '接入方报告' };
const terminal = new Set(['stopped', 'completed', 'interrupted', 'failed', 'closed']);
const $ = selector => document.querySelector(selector);
let tasks = [];
let now = Date.now();
let signature = '';
function el(tag, text, className) {
  const node = document.createElement(tag);
  if (text !== undefined) node.textContent = text;
  if (className) node.className = className;
  return node;
}
function duration(ms) { const s = Math.max(0, Math.floor(ms / 1000)); return s < 60 ? `${s} 秒` : `${Math.floor(s / 60)} 分 ${s % 60} 秒`; }
function timing(task) { return `第 ${task.round} 轮 · 已历时 ${duration((terminal.has(task.status) ? task.updatedAt : now) - task.startedAt)} · ${duration(now - task.updatedAt)}前收到事件`; }
function updateTimes() {
  for (const node of document.querySelectorAll('[data-time-key]')) {
    const task = tasks.find(item => item.key === node.dataset.timeKey);
    if (task) node.textContent = timing(task);
  }
}
function render() {
  const openDetails = new Set([...document.querySelectorAll('details[open][data-key]')].map(node => node.dataset.key));
  const visible = tasks.filter(task => ($('#source').value === 'all' || $('#source').value === task.source) && (!$('#active').checked || !terminal.has(task.status)));
  $('#count').textContent = `${visible.length} 个会话 · 每个会话展示最新一轮`;
  $('#empty').hidden = visible.length > 0;
  $('#empty h2').textContent = tasks.length ? '当前筛选下没有任务' : '等待第一个任务';
  $('#tasks').replaceChildren(...visible.map(task => {
    const card = el('article', undefined, 'card'); card.dataset.state = task.status;
    const top = el('div', undefined, 'card-top');
    top.append(el('span', names[task.source], 'source'), el('span', task.progress.stale ? '信号过期 · 状态待确认' : states[task.status], 'status'));
    card.append(top, el('h2', task.title));
    const label = el('div', undefined, 'progress-label');
    label.append(el('span', task.detail), el('span', task.progress.percent === null ? '—' : `${task.status === 'completed' ? '' : '≈ '}${task.progress.percent}%`, 'percent'));
    const bar = el('progress'); bar.max = 100;
    bar.setAttribute('aria-label', `${task.title}的估算进度`);
    if (task.progress.percent !== null) bar.value = task.progress.percent;
    card.append(label, bar, el('p', `${confidence[task.progress.confidence]} · ${task.progress.basis}`, 'basis'));
    if (task.scopeChanged) card.append(el('p', '任务清单已调整，估算可能回退。', 'warning'));
    if (task.activeTools.length) card.append(el('p', `当前工具：${task.activeTools.join('、')}`, 'basis'));
    const time = el('p', timing(task), 'meta'); time.dataset.timeKey = task.key;
    card.append(time);
    card.append(el('p', `会话 ${task.sessionId} · ${task.workspace || '工作目录未提供'}`, 'meta'));
    const details = el('details'); details.dataset.key = task.key; details.open = openDetails.has(task.key);
    details.append(el('summary', `查看任务清单与最近事件${task.plan.length ? `（${task.progress.done}/${task.plan.length}）` : ''}`));
    const list = el('ul', undefined, 'plan');
    for (const step of task.plan) {
      const li = el('li');
      li.append(el('span', { pending: '○', in_progress: '◐', completed: '✓' }[step.status], 'plan-symbol'), el('span', step.label)); list.append(li);
    }
    if (!task.plan.length) details.append(el('p', '尚未收到结构化任务清单。', 'muted'));
    details.append(list);
    const history = el('ul', undefined, 'muted');
    for (const event of task.history.slice(-5).reverse()) history.append(el('li', `${new Date(event.at).toLocaleTimeString()} · ${event.detail}`));
    details.append(history); card.append(details);
    return card;
  }));
}
$('#source').addEventListener('change', render);
$('#active').addEventListener('change', render);
const stream = new EventSource('/api/stream');
stream.onopen = () => { $('#connection').textContent = '● 本地服务已连接'; $('#connection').className = ''; };
stream.onmessage = event => {
  try {
    const data = JSON.parse(event.data);
    const next = JSON.stringify(data.tasks);
    tasks = data.tasks; now = data.now;
    // Heartbeats update time text only, preserving keyboard focus and open details.
    if (signature !== next) { signature = next; render(); } else updateTimes();
  }
  catch { $('#connection').textContent = '收到无效数据，请刷新页面'; }
};
stream.onerror = () => { $('#connection').textContent = '连接中断 · 正在重连'; $('#connection').className = 'offline'; };
render();
