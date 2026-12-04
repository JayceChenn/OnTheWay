# OnTheWay · Windows 开发预览

完整解压与你的 Windows 架构对应的 ZIP，双击 `OnTheWay.cmd`。运行时已随包附带。首次测试建议只输入 `codex` 并按回车，再在 Codex 中开始一个新任务。浏览器会打开本机面板，控制台也会显示地址。直接回车会退出，按 Ctrl+C 停止正在运行的面板。每次启动独立选择授权。

本预览面向 Windows 当前用户下的桌面 Agent。Codex 使用 `%USERPROFILE%\.codex` 或绝对路径 `CODEX_HOME`。Claude Code 桌面会话和 DeepSeek Harness 暂沿用现有日志解析器，分别尝试 `%APPDATA%\Claude\claude-code-sessions` 配合 `%USERPROFILE%\.claude\projects`、以及 `%USERPROFILE%\.dsh\sessions`。这些路径和记录格式有待在对应 Windows 客户端上验收。WSL 内独立保存的会话不在本次验证范围。

当前包含浏览器任务面板，原生托盘、浮窗跟随、伴随启动和皮肤待移植。面板仅监听本机回环地址，适合个人电脑测试；同机其他进程也可能访问面板。

## 开发与验收

从 Node.js 官方发布目录下载 `node-v26.12.1-win-x64.zip` 或 `node-v26.12.1-win-arm64.zip`，在仓库根目录运行 `python scripts/package-windows.py x64 <Node归档路径>`（ARM 版改为 `arm64`）。打包脚本校验固定的 SHA-256，输出至 `dist/windows-preview`。

在 Windows 11 桌面上依次验证拒绝授权、仅授权一个 Agent、多任务并行、等待输入、继续和结束；关闭面板服务后重新启动，检查已结束任务和其他来源是否出现。记录 Windows 版本、CPU 架构、Agent 版本。只使用可分享的测试会话。
