# OnTheWay for Windows

在 Windows 11 的「设置 → 系统 → 系统信息」查看系统类型。Intel 或 AMD 处理器使用 x64 包，ARM 处理器使用 ARM64 包。将 ZIP **全部解压**到固定目录，双击其中的 `OnTheWay.exe`。请在首次启动的窗口中亲自勾选允许读取任务记录的 Agent。全程无需管理员权限。

主页面汇总所有已授权 Agent 的任务。打开对应的 Codex、Claude Code 桌面会话或 DeepSeek Harness，并给窗口边缘留出空间，即可看到配套浮窗。右击通知区域的 OnTheWay 图标可选择 Agent、Mode、语言和伴随启动。单击图标可重新打开主页面。可在设置中撤回授权。

Windows 版会在授权后检查当前用户的默认会话目录，以及 `CODEX_HOME`、`CLAUDE_CONFIG_DIR` 和 `DSH_HOME` 指向的绝对路径。Claude 桌面版也会检查常规和 Microsoft Store 的会话索引。自定义环境变量需对启动 OnTheWay 的用户进程可见。

设置及自定义 Mode 保存在 `%LOCALAPPDATA%\OnTheWay`。伴随启动只对已授权且开启该设置的 Agent 生效。若要移动应用，请先关闭伴随启动并从托盘退出，移动整个目录后再次运行并设置。卸载前请关闭所有伴随启动选项，从托盘退出，再删除解压目录；如需清除个人设置，也可删除上述数据目录。

## English

Open **Settings → System → About → System type**. Choose x64 for Intel/AMD and ARM64 for an Arm-based processor. Extract **the entire ZIP** to a permanent folder. Double-click `OnTheWay.exe` and personally choose the Agents you authorize. Administrator access is not required.

The dashboard shows verified tasks across your authorized Agents. Open the relevant Codex, Claude desktop Code session, or DeepSeek Harness window and leave room along an edge for its companion. Click the notification-area icon to reopen the dashboard. Right-click it to select Agents, Modes, language and automatic launch. Permissions can be revoked in Settings.

After consent, the Windows app checks the current user’s default session directories and absolute paths configured via `CODEX_HOME`, `CLAUDE_CONFIG_DIR`, and `DSH_HOME`. For Claude Desktop it also checks the standard and Microsoft Store session indexes. Custom environment variables must be visible to the user process that launches OnTheWay.

Preferences and custom Modes are stored in `%LOCALAPPDATA%\OnTheWay`. Before relocating or removing the app, turn off all launch-with-Agent options and quit from the notification area. Move or remove the entire extracted folder. Remove the data folder separately if you wish to discard preferences.

The app includes its Node.js runtime and seven built-in Mode definitions. See `THIRD_PARTY_NOTICES`, `runtime/LICENSE`, and `skins/assets/milkfrog/LICENSE-Naiwa.md` for license notices.
