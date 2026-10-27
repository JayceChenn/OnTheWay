<div align="center">

**简体中文** · [English](performance.en.md)

</div>

# 性能验证

优先保证任务状态跟进与估算依据正确，再减少不必要的读取、分配和绘制。短时测量不能证明连续数天无泄漏，也不能保证所有设备都具有相同 CPU 与内存占用。

## 保留的测量入口

在项目根目录运行：

| 命令 | 验证范围 |
| --- | --- |
| `node scripts/benchmark-startup.mjs 120` | 合成会话的启动读取性能 |
| `node scripts/measure-service-memory.mjs` | 本地服务内存测量 |
| `node --expose-gc scripts/stress-long-tasks.mjs` | 大量事件和模拟长时间下的数据结构上限；不是现实多天运行 |
| `python3 scripts/measure-resources.py MAIN_PID BACKEND_PID` | 对指定主进程与服务进程进行约 15 秒只读采样 |
| `python3 scripts/measure-skin-renderers.py` | 独立绘制进程的皮肤、隐藏与恢复阶段开销 |

实际进程采样的 CPU 100% 表示占满一个核心，RSS 以 MiB 计。绘制测量不包含整个产品、GPU 或 WindowServer；不得把它直接当作产品总资源消耗。

## Codex 并行回归

```sh
node scripts/build-codex-acceptance.mjs
node scripts/test-codex-parallel.mjs
```

使用隔离的合成日志，测试三个分别持续 20、30、45 秒的任务，覆盖等待输入、恢复、完成停留及原生任务行。不会向真实 Agent 提交任务，也不会调用模型。测试应用及报告生成于 `.ontheway/`，不应提交版本库。

## 长期运行复核

同时检查进度更新延迟、等待与结束状态、顺序稳定性和内存趋势。对比主页面可见、浮窗可见、最小化、遮挡以及恢复显示的阶段，记录任务数和所选 Mode。区分预热缓存后的稳定占用与持续增长；保留测量时长、环境、进程范围及采样方法。

历史本机报告和截图已移出源码目录。重新运行脚本生成的结果应作为对应版本和环境的证据，不作为跨设备的固定资源承诺。
