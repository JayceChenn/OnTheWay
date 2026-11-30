# OnTheWay 隐私政策

[English](privacy.en.md) · 生效日期 2026 年 11 月 30 日

OnTheWay 是在 Mac 上估算 AI 任务进度的工具。使用应用无需注册账户。OnTheWay 不向开发者或第三方发送任务数据，不使用广告、使用情况分析或跨应用跟踪。

## 在你的 Mac 上读取什么

首次使用时，你可以分别决定是否允许读取 Codex、Claude 或 DeepSeek Harness 的任务记录。Mac App Store 版还会请你在 macOS 文件选择器中授权读取相应文件夹。

获得授权后，应用在本机解析所选 Agent 的已有记录，使用任务名称、标识、计划、时间、工具活动以及等待或完成信号来显示进度。任务名可能包含你输入的文字。应用不会另外保存完整对话，也不会把记录发送给 AI 模型。界面与进度服务通过本机回环连接通信。

## 保存多久，如何撤回和删除

任务进度在本机内存中计算，退出应用后释放。重新启动时会从仍获授权的 Agent 记录恢复当前状态。原始记录由各 Agent 保存，保留期限由对应 Agent 管理。

OnTheWay 在本机保存授权选择、语言、窗口设置、所选 Mode 和手动排序所需的任务标识。商店版还保存 macOS 文件夹访问书签。这些设置可跨重启保留，直到被更新或清除。

在「设置 → 本机任务共享与授权」关闭某个 Agent，即可停止读取并移除它在界面上显示的任务。要完全清除 OnTheWay 的本地数据，先关闭伴随启动、退出应用，并备份你希望保留的自定义 Mode。然后可在访达的「前往文件夹」中找到以下位置，仅移除对应版本的 OnTheWay 数据：

- **Mac App Store 版**：应用容器 `~/Library/Containers/dev.ontheway.mac/`，以及群组容器中的 `~/Library/Group Containers/7473ABD3C7.dev.ontheway.mac/Library/Application Support/OnTheWay/`。
- **GitHub 下载版**：`~/Library/Application Support/OnTheWay/` 和应用偏好设置 `~/Library/Preferences/dev.ontheway.local.plist`。

清除这些数据不会清除 Agent 自己的历史对话。如需删除原始记录，请在对应 Agent 中操作。

## 外部页面与联系

主动打开项目或政策链接时，浏览器将访问 GitHub，适用 [GitHub 隐私声明](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement)。OnTheWay 不会在链接中附带任务数据。

如有隐私问题，或希望删除你主动通过邮件提供的信息，请联系商店发行方 Suzhou Xiwu Education Consulting Co., Ltd. 的开发者 @0xJayceChen，邮箱为 0xjaycechen@gmail.com。联系邮件用于处理你的请求，请勿附上密码或完整任务记录。
