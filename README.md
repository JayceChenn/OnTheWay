<div align="center">

**简体中文** · [English](README.en.md)

<img src="docs/assets/readme-icon.svg" width="88" height="88" alt="OnTheWay Logo">

# OnTheWay

### 让等待有迹可循。

为你电脑上 Codex、Claude 和 DeepSeek Harness 的任务处理实现进度可视化。<br>
无论是短时对话还是长时任务，用户都能随时通过本工具直观地了解到Agent的任务处理进度与推进状态。

**多 Agent 并行 · 原生桌面浮窗 · 七款进度条 Mode · 本机处理 · 无额外 Token 消耗**

**[下载应用](https://github.com/JayceChenn/OnTheWay/releases) · [观看演示](#demo) · [使用文档](#documentation)**

[快速开始](#quick-start) · [工作原理](#how-it-works) · [主要功能](#features) · [进度条 Mode](#modes) · [资源开销](#performance) · [常见问题](#faq)

</div>

---

Agent 在工作，你可以安心处理其他事情。

OnTheWay 将分散在不同 Agent 中的任务汇总到一个页面，也可以用小巧的浮窗跟随各自的 Agent 窗口。让用户可以直观地查看任务处理进度、识别等待确认/输入的对话，以高效地安排各种并发工作，无需反复查看Agent对话窗

<br>

<a id="demo"></a>

## 产品演示

以下四段动图使用真实应用界面与演示任务，每段独立循环，进度经加速展示。

**01 · 多 Agent，多项任务**

![多 Agent 并行与当前对话任务](docs/assets/showcase/demo-01-parallel.gif)

<br>

**02 · 跟随工作窗口**

![调整 Agent 窗口大小，浮窗跟随，并沿窗口边缘拖到右侧](docs/assets/showcase/demo-02-follow.gif)

<br>

**03 · 自由排序，识别等待**

![拖动任务调整顺序，并查看等待输入提示](docs/assets/showcase/demo-03-organize.gif)

<br>

**04 · 同一份进度，多种呈现**

![进度连续推进，依次展示经典、吃豆、奶蛙、律动和流光 Mode](docs/assets/showcase/demo-04-modes.gif)

<br>

<a id="quick-start"></a>

## 快速开始

[macOS 安装](#install-macos) · [Windows 安装](#install-windows)

<a id="install-macos"></a>

### macOS 安装

**支持 Apple Silicon Mac，macOS 13.5 或更新版本。**

<br>

#### 让 Agent 帮你安装

将下面的指令直接复制给具备本机操作权限的 **Codex、Claude 或 DeepSeek Harness**，让 Agent 帮你完成安装并引导配置：

```text
请帮我安装 OnTheWay，官方仓库：https://github.com/JayceChenn/OnTheWay。
安装后打开 OnTheWay，引导我选择要授权的 Agent、浮窗和伴随启动设置。
任务共享授权由我本人在应用中确认，不要代替我授权或修改授权文件。
```

<br>

#### 手动安装

1. 从 [Releases](https://github.com/JayceChenn/OnTheWay/releases) 下载磁盘映像，打开后将 OnTheWay 拖入「应用程序」。
2. 打开应用，选择允许共享任务信息的 Agent。
3. 在对应 Agent 中开始任务，查看主页面或浮窗中的进度。

运行时和内置 Mode 已随应用打包，无需安装 Node.js、配置 MCP 或提供 API Key。

点击 Dock 图标打开主页面。通过 macOS 菜单栏可以选择 Agent、切换 Mode 及显示或隐藏浮窗。

<br>

#### 终端安装

在 macOS 上复制以下命令到终端，即可下载最新正式发行的安装包，完成校验后安装到 `~/Applications` 并打开应用。无需管理员密码、Homebrew 或 Node.js；已有安装不会被覆盖。

```sh
(
  set -e
  ontheway_installer="$(mktemp -t ontheway-install)"
  trap 'rm -f "$ontheway_installer"' EXIT
  curl -fsSL --proto '=https' --proto-redir '=https' \
    https://raw.githubusercontent.com/JayceChenn/OnTheWay/main/scripts/install-macos.sh \
    -o "$ontheway_installer"
  /bin/bash "$ontheway_installer"
)
```

安装脚本会保留 macOS 安全检查，不修改任务共享授权。首次打开后，由你选择允许读取哪些 Agent。脚本源码见 [install-macos.sh](scripts/install-macos.sh)。

[安装、授权、升级与卸载完整指南](docs/guide.md)

<br>

<a id="install-windows"></a>

### Windows 安装

**支持 Windows 11（x64、ARM64）。** 从 [Windows 正式版](https://github.com/JayceChenn/OnTheWay/releases/tag/v0.1.0-windows.1) 下载适合本机架构的 ZIP 安装包。

<br>

#### 让 Agent 帮你安装

将下面的指令复制给 Windows 电脑上的 **Codex、Claude 或 DeepSeek Harness**：

```text
请帮我在这台 Windows 11 电脑上安装 OnTheWay，官方仓库：https://github.com/JayceChenn/OnTheWay。
请从官方 Windows Release 下载适合本机架构的 ZIP 和同一版本的 SHA256SUMS.txt。校验通过后，完整解压并打开 OnTheWay.exe。
请引导我选择 Agent、浮窗和伴随启动设置。任务共享授权由我本人在应用中确认，不要修改授权文件。
```

<br>

#### 手动安装

1. 在「设置 → 系统 → 系统信息」查看系统类型。打开 [Windows 下载页](https://github.com/JayceChenn/OnTheWay/releases/tag/v0.1.0-windows.1)，Intel 或 AMD 电脑下载 `OnTheWay-0.1.0-Windows-x64.zip`，Arm 电脑下载 `OnTheWay-0.1.0-Windows-arm64.zip`。
2. 右键 ZIP，选择「全部解压」，解压到固定文件夹，再双击其中的 `OnTheWay.exe`。
3. 在应用中选择允许共享任务记录的 Agent。发起任务后即可查看对应浮窗，点击 Windows 通知区域的 OnTheWay 图标可打开主页面。

<br>

#### 通过 PowerShell 安装

从 [Windows 下载页](https://github.com/JayceChenn/OnTheWay/releases/tag/v0.1.0-windows.1) 下载对应架构的 ZIP 和 `SHA256SUMS.txt`，放在同一文件夹。在 PowerShell 中运行以下命令，按提示粘贴 ZIP 的完整路径。命令会先校验文件，再安装到当前用户的 `%LOCALAPPDATA%\Programs\OnTheWay`。如果安装目录已存在，命令会在安装前停止。

```powershell
$ErrorActionPreference = 'Stop'
$zip = Get-Item -LiteralPath (Read-Host 'ZIP path').Trim('"')
$sums = Join-Path $zip.DirectoryName 'SHA256SUMS.txt'
$entry = @(Get-Content -LiteralPath $sums | Where-Object { ($_ -split '\s+', 2)[1] -ceq $zip.Name })
if ($entry.Count -ne 1 -or ($entry[0] -split '\s+')[0] -ne (Get-FileHash -LiteralPath $zip.FullName -Algorithm SHA256).Hash) {
    throw 'ZIP checksum mismatch'
}
$parent = New-Item -ItemType Directory -Force -Path (Join-Path $env:LOCALAPPDATA 'Programs')
$app = Join-Path $parent.FullName 'OnTheWay'
if (Test-Path -LiteralPath $app) { throw "Install folder already exists: $app" }
$stage = Join-Path $parent.FullName ([guid]::NewGuid().ToString())
try {
    Expand-Archive -LiteralPath $zip.FullName -DestinationPath $stage
    [IO.Directory]::Move($stage, $app)
    Start-Process -FilePath (Join-Path $app 'OnTheWay.exe')
} finally {
    if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
}
```

<br>

<a id="how-it-works"></a>

## OnTheWay 如何工作

**授权 → 读取本机任务记录 → 估算进度 → 实时展示**

OnTheWay 在获得授权后，读取对应 Agent 已有的本机记录，根据计划、状态和工具活动估算进度，并展示正在进行、等待输入或暂停的任务。

> 百分比属于估算，会随可读取的信息更新。100% 表示本轮任务回复已结束，不代表工作成果已经通过独立验收。

<br>

<a id="features"></a>

## 一个页面，多个 Agent

![OnTheWay 主页面：按 Agent 分区展示任务进度与等待输入状态](docs/assets/showcase/dashboard-zh.png)

| 功能 | 说明 |
| --- | --- |
| **跨 Agent 汇总** | 按 Codex、Claude、DeepSeek Harness 分区展示任务，快速跳转到对应区域。 |
| **独立随行浮窗** | 各 Agent 拥有自己的浮窗，贴靠窗口外侧，不占用对话区域。 |
| **灵活调整布局** | 沿窗口四边拖动、缩放；空间不足时自动压缩名称与进度条。 |
| **及时识别等待** | 需要确认或输入时显示蓝色提示，紧凑布局下切换为回车符号。 |
| **任务自由排序** | 拖动交换位置或右键置顶，顺序自动保存。 |
| **按需伴随启动** | 获得授权后，为对应 Agent 默认开启；可随时分别调整。 |
| **双语界面** | 支持简体中文与 English。 |

<br>

### 适用场景

- **开发与重构：** 构建功能、分析开源项目、执行测试，持续了解长任务状态。
- **翻译与资料整理：** 翻译课件、处理文档、整理研究材料，减少反复查看。
- **多任务协作：** 多个 Agent 同时工作，集中查看进度，及时处理需要你参与的步骤。

<br>

<a id="modes"></a>

## 选择你的进度条 Mode

进度不必只有一种样子。

以下为真实应用界面录制，使用演示任务与加速进度展示各款 Mode。

| Mode | 表现 | 动态预览 |
| --- | --- | --- |
| **经典** | 简洁轨道与轻微扫光，清晰而克制。 | <img src="docs/assets/showcase/mode-classic.gif" width="420" alt="经典 Mode"> |
| **吃豆** | 橙红色吃豆人逐个吃掉移动的黄豆。 | <img src="docs/assets/showcase/mode-pacman.gif" width="420" alt="吃豆 Mode"> |
| **律动** | 音柱随进度逐根着色，已完成区域持续跳动。 | <img src="docs/assets/showcase/mode-dj.gif" width="420" alt="律动 Mode"> |
| **流光** | 蓝青、紫粉与浅金逐渐交融，光效随进度增强。 | <img src="docs/assets/showcase/mode-flow.gif" width="420" alt="流光 Mode"> |
| **奶蛙** | 奶蛙抬腿摆臂向前跑动，进度停滞时扶肚站立。 | <img src="docs/assets/showcase/mode-milkfrog.gif" width="420" alt="奶蛙 Mode"> |
| **螺旋** | 蓝橙 DNA 双链随进度延展，持续旋转。 | <img src="docs/assets/showcase/mode-dna.gif" width="420" alt="螺旋 Mode"> |
| **心电** | 高低错落的绿色脉冲持续左移，未完成区域保持平直。 | <img src="docs/assets/showcase/mode-ecg.gif" width="420" alt="心电 Mode"> |

切换 Mode 不会重置进度，所选外观同步应用于主页面和浮窗。

<br>

### 自定义 Mode

从你喜欢的样式出发，调整配色、动画速度及支持的间距参数：

1. 点击「打开自定义Mode文件夹」。
2. 放入兼容的 JSON 配置文件。
3. 点击「刷新Mode列表」，选择新样式。

现有绘制器的配置无需重新编译。希望创造全新的形状与动画，也可以通过 Swift 绘制接口扩展。

**[自定义指南](skins/README.md) · [配置示例](skins/examples/sunset-flow.json) · [绘制接口](skins/native/ProgressSkin.swift)**

<br>

<a id="performance"></a>

## 轻量运行

OnTheWay 在保证进度及时更新、估算有据可循的情况下，采用了增量读取机制、按需更新逻辑、共享任务状态、限制缓存以及轻量原生动画，减少 了计算机的CPU 和内存开销，资源占用极低。不过实际占用仍会随设备、任务数量及所选 Mode 而发生少量变化，测量方法见 [性能说明](https://github.com/JayceChenn/OnTheWay/blob/main/docs/performance.md)。

<br>

## 隐私与授权

[阅读完整隐私政策](docs/privacy.md)

**本机处理，不上传任务信息，不增加任务的 Token 消耗。**

- 首次使用先申请授权，由你决定允许读取哪些 Agent。
- 未授权时，不读取对应任务，也不启用对应伴随启动。
- 不要求 Agent 额外汇报，不额外调用模型。
- 可随时撤回授权，停止对应任务读取。

OnTheWay 仅展示任务处理进度和状态，具体的确认、输入和批准操作仍在原 Agent 中完成。

<br>

<a id="faq"></a>

## 常见问题

**会增加 Token 消耗吗？**

不会。OnTheWay 读取已有本机记录，不发送额外提问或调用模型；原任务自身的计费不变。

**进度不动，是否代表任务卡住？**

不一定。长时间思考或缺少新的可读取信号时，百分比可能保持不变。装饰动画用于表示活动，不代替真实进度依据。

**关闭浮窗会退出应用吗？**

不会。浮窗的关闭与最小化都会收起该浮窗，应用继续在后台运行，可从菜单栏恢复。退出整个应用请使用「退出 OnTheWay」。

**支持 Windows 或终端中的 Agent 吗？**

支持 macOS 和 Windows 上的 Codex、Claude 桌面的 Code 任务和 DeepSeek Harness。浮窗贴靠相应的桌面应用窗口。

Windows 版获得授权后会检查当前用户的默认会话目录，以及 `CODEX_HOME`、`CLAUDE_CONFIG_DIR`、`DSH_HOME` 指定的绝对路径。首选目录没有会话时，会继续检查其他已知位置。同一会话只显示一次。Claude 桌面版也支持 Microsoft Store 的会话目录。

<br>

<a id="documentation"></a>

## 文档与参与

**[功能与架构](docs/design.md) · [自定义 Mode](skins/README.md) · [开发与构建](docs/distribution.md) · [贡献指南](CONTRIBUTING.md)**

欢迎提交[问题和功能建议](https://github.com/JayceChenn/OnTheWay/issues)，或贡献新的 Mode。反馈时请避免上传访问令牌、完整对话或未经脱敏的日志。安全问题请通过 [安全反馈渠道](SECURITY.md) 私下报告。

<br>

## 开源许可

代码采用 [Apache License 2.0](LICENSE)，允许依许可证使用、修改和分发，请保留适用的许可与[作者声明](NOTICE)。

奶蛙模型及动画素材适用独立的非商业许可，不包含在 Apache-2.0 授权范围内。具体来源与条款见 [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES)。

<br>

## 独立开发

由 **@0xJayceChen** 设计与开发。

如果你遇到了问题，或有希望加入的功能，欢迎联系我：

Contact Me — 0xjaycechen@gmail.com
