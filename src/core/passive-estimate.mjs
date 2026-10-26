const median = values => {
  const sorted = [...values].sort((a, b) => a - b);
  const mid = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2;
};

/** Local empirical work estimate. No timers, prompts, model calls or remote data. */
export function passiveEstimate(work, samples = []) {
  const usable = samples.filter(value => Number.isFinite(value) && value > 0);
  const calibrated = usable.length >= 3;
  const baseline = calibrated ? median(usable) : 24;
  const remainingSamples = usable.filter(value => value > work);
  // Once the task exceeds historical sizes, extend the denominator instead of claiming completion.
  const estimatedTotal = calibrated && remainingSamples.length >= 3
    ? Math.max(median(remainingSamples), work + 1)
    : Math.max(baseline, work + Math.max(3, baseline / 2));
  return {
    percent: work > 0 ? Math.min(95, Math.round(100 * work / estimatedTotal)) : null,
    totalWork: estimatedTotal,
    completedWork: work,
    basis: `${calibrated ? `本机同平台 ${usable.length} 个已结束轮次的活动规模` : '尚无足够历史样本，使用未校准的 24 单位起始假设'}；已观察 ${Number(work.toFixed(2))} 活动单位，预计总量约 ${Number(estimatedTotal.toFixed(1))}。仅统计估算，不代表语义上的实际完成比例`,
  };
}
