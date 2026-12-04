<div align="center">

[简体中文](README.md) · **English**

<img src="docs/assets/readme-icon.svg" width="88" height="88" alt="OnTheWay Logo">

# OnTheWay

### See progress while you wait.

Visualize task progress in Codex, Claude, and DeepSeek Harness on macOS and Windows.<br>
Whether it is a quick conversation or a long-running task, OnTheWay lets you see how your Agent's work is progressing at any time.

**Multiple Agents · Native companion windows · Seven progress bar Modes · Local processing · No extra token usage**

**[Download](https://github.com/JayceChenn/OnTheWay/releases) · [Watch the demo](#demo) · [Documentation](#documentation)**

[Quick start](#quick-start) · [How it works](#how-it-works) · [Features](#features) · [Progress bar Modes](#modes) · [Resource usage](#performance) · [FAQ](#faq)

</div>

---

Your Agent is working. You can focus on something else.

OnTheWay brings tasks from different Agents into one dashboard, with compact companion windows that follow each Agent's window. See task progress and conversations awaiting confirmation or input, so you can organize concurrent work efficiently without repeatedly checking Agent conversations.

<br>

<a id="demo"></a>

## Product demo

These four GIFs show the app in use with demo tasks and accelerated progress. Each clip loops independently.

**01 · Multiple Agents, multiple tasks**

![Parallel Agent tasks and the current conversation](docs/assets/showcase/demo-01-parallel-en.gif)

<br>

**02 · Follows your work window**

![Resize the Agent window, then drag its companion window along the edge to the right side](docs/assets/showcase/demo-02-follow-en.gif)

<br>

**03 · Reorder tasks, spot input requests**

![Drag tasks to reorder them and see the waiting-for-input indicator](docs/assets/showcase/demo-03-organize-en.gif)

<br>

**04 · One progress, many expressions**

![Continuous progress across Classic, Pac-Man, Milk Frog, Rhythm, and Flow Modes](docs/assets/showcase/demo-04-modes-en.gif)

<br>

<a id="quick-start"></a>

## Quick start

**Supported systems** · Apple Silicon Mac running macOS 13.5 or later, and Windows 11 (x64 or ARM64). The macOS download is public. Windows packages are currently available in a GitHub release draft.

<br>

### Ask your Agent to install it

Copy this prompt into **Codex, Claude, or DeepSeek Harness** with permission to operate on your computer. Your Agent can install the app and guide you through setup:

```text
Please install OnTheWay from its official repository: https://github.com/JayceChenn/OnTheWay.
After installation, open OnTheWay and guide me through choosing which Agents to authorize, which companion windows to show, and which Agents should launch OnTheWay automatically.
I will confirm task-sharing permissions myself in the app. Do not authorize task sharing on my behalf or edit the permission files.
```

<br>

### Install manually

1. Choose the package for your operating system.
   - **macOS** — Download the disk image from [Releases](https://github.com/JayceChenn/OnTheWay/releases), open it, and drag OnTheWay into Applications.
   - **Windows 11** — Collaborators with repository write access can download the ZIP from the Windows Desktop release draft. Choose `OnTheWay-0.1.0-Windows-x64.zip` for Intel or AMD, or `OnTheWay-0.1.0-Windows-arm64.zip` for Arm. To check, open **Settings → System → About → System type**. Extract the entire ZIP to a permanent folder and double-click `OnTheWay.exe`.
2. Open the app and choose which Agents may share task information.
3. Start a task in an authorized Agent and view its progress in the dashboard or companion window.

The runtime and built-in Modes are included. No Node.js installation, MCP configuration, or API key is required.

Click the macOS Dock icon or Windows notification-area icon to open the dashboard. Use the macOS menu bar or Windows tray menu to select Agents, switch Modes, and show or hide companion windows.

<br>

### Install from Terminal

On macOS, copy this command into Terminal to download the latest published release, verify it, install it in `~/Applications`, and open the app. No administrator password, Homebrew, or Node.js is required. Existing installations are left unchanged.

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

The installer preserves macOS security checks and does not change task-sharing permissions. Choose which Agents to authorize when the app first opens. See the [installer source](scripts/install-macos.sh).

[Full installation, permissions, upgrade and uninstall guide](docs/guide.en.md)

<br>

<a id="how-it-works"></a>

## How OnTheWay works

**Authorize → Read local task records → Estimate progress → Display updates**

With your permission, OnTheWay reads an Agent's existing local records and estimates progress from plans, status changes, and tool activity. It displays tasks that are running, waiting for input, or paused.

> Percentages are estimates that update as information becomes available. 100% means the current task response has ended, not that the result has passed independent verification.

<br>

<a id="features"></a>

## One dashboard, multiple Agents

![OnTheWay dashboard with task progress and input requests grouped by Agent](docs/assets/showcase/dashboard-en.png)

| Feature | What it does |
| --- | --- |
| **Cross-Agent dashboard** | Groups tasks by Codex, Claude, and DeepSeek Harness, with navigation to each section. |
| **Separate companion windows** | Each Agent has its own window attached outside its main window, keeping conversations unobstructed. |
| **Flexible layout** | Drag along all four edges and resize; task names and progress bars adapt to available space. |
| **Input indicators** | Blue indicators highlight confirmation and input requests, switching to a return symbol in compact layouts. |
| **Custom task order** | Drag tasks to reorder them or right-click to move a task to the top. Your order is saved. |
| **Launch with your Agents** | Enabled by default for authorized Agents after consent, with individual controls available anytime. |
| **Two interface languages** | Simplified Chinese and English. |

<br>

### When it helps

- **Development and refactoring:** Follow long-running feature work, repository analysis, and tests.
- **Translation and research:** Keep track of slide translation, document processing, and research organization with fewer interruptions.
- **Concurrent tasks:** Monitor multiple Agents in one place and spot tasks that need your attention.

<br>

<a id="modes"></a>

## Choose your progress bar Mode

Progress can take more than one form.

Recorded from the native app using demonstration tasks and accelerated progress to showcase each Mode.

| Mode | Appearance | Animated preview |
| --- | --- | --- |
| **Classic · 经典** | A clean track with a subtle sweep of light. | <img src="docs/assets/showcase/mode-classic.gif" width="420" alt="Classic Mode"> |
| **Pac-Man · 吃豆** | An orange-red Pac-Man eats moving yellow pellets one by one. | <img src="docs/assets/showcase/mode-pacman.gif" width="420" alt="Pac-Man Mode"> |
| **Rhythm · 律动** | Bars light up as progress advances, with the completed section continuing to pulse. | <img src="docs/assets/showcase/mode-dj.gif" width="420" alt="Rhythm Mode"> |
| **Flow · 流光** | Blue, cyan, purple, pink, and pale gold blend together as the glow builds with progress. | <img src="docs/assets/showcase/mode-flow.gif" width="420" alt="Flow Mode"> |
| **Milk Frog · 奶蛙** | Milk Frog runs with swinging arms and lifting knees, resting with its hands on its belly when progress stops advancing. | <img src="docs/assets/showcase/mode-milkfrog.gif" width="420" alt="Milk Frog Mode"> |
| **Helix · 螺旋** | A rotating blue-and-orange DNA double helix extends with progress. | <img src="docs/assets/showcase/mode-dna.gif" width="420" alt="Helix Mode"> |
| **ECG · 心电** | Green pulses of varied heights flow left, while the unfinished section stays flat. | <img src="docs/assets/showcase/mode-ecg.gif" width="420" alt="ECG Mode"> |

Switching Modes preserves current progress and applies the selected appearance to both the dashboard and companion windows.

<br>

### Create your own Mode

Start with an existing style and adjust its colors, animation speed, and supported spacing settings:

1. Choose the option to open the custom Mode folder.
2. Add a compatible JSON configuration file.
3. Refresh the Mode list and select your new style.

Customizing an existing renderer requires no recompilation. Developers can also create new shapes and animations through the Swift rendering interface.

**[Customization guide](skins/README.en.md) · [Example configuration](skins/examples/sunset-flow.json) · [Rendering interface](skins/native/ProgressSkin.swift)**

<br>

<a id="performance"></a>

## Lightweight operation

While keeping progress updates timely and estimates grounded in evidence, OnTheWay uses incremental reading, on-demand updates, shared task state, bounded caches, and lightweight native animations to reduce CPU and memory overhead and keep resource usage very low. Actual usage will still vary slightly with your device, task count, and selected Mode. See [Performance notes](https://github.com/JayceChenn/OnTheWay/blob/main/docs/performance.en.md) for measurement methods.

<br>

## Privacy and permission

[Read the full privacy policy](docs/privacy.en.md)

**Local processing. No task information uploaded. No extra task tokens consumed.**

- On first use, you choose which Agents OnTheWay may read.
- Without permission, it neither reads an Agent's tasks nor enables launching alongside that Agent.
- It does not ask Agents for additional reports or make extra model calls.
- You can revoke permission at any time to stop reading that Agent's tasks.

OnTheWay only displays task progress and status. Confirmations, input, and approvals still take place in the original Agent.

<br>

<a id="faq"></a>

## FAQ

**Does it consume extra tokens?**

No. OnTheWay reads existing local records without sending extra prompts or calling models. Your original tasks retain their normal billing.

**Does a stationary progress bar mean the task is stuck?**

Not necessarily. The percentage may stay unchanged during extended thinking or when no new readable signals are available. Decorative animation indicates activity; it is not evidence of additional progress.

**Does closing a companion window quit the app?**

No. Both close and minimize hide that companion window while the app continues in the background. Restore it from the menu bar. Use Quit OnTheWay to exit the app entirely.

**Does it support Windows or terminal-based Agents?**

OnTheWay supports Codex, Code tasks in Claude desktop, and DeepSeek Harness on macOS and Windows. Companion windows attach to the corresponding desktop app.

After you grant access, the Windows app checks your default session folders and absolute paths set in `CODEX_HOME`, `CLAUDE_CONFIG_DIR`, and `DSH_HOME`. If the preferred folder has no sessions, it checks the other known locations. Each session appears once. Claude Desktop’s Microsoft Store session folders are also supported.

<br>

<a id="documentation"></a>

## Documentation and contributions

**[Features and architecture](docs/design.en.md) · [Custom Modes](skins/README.en.md) · [Building and distribution](docs/distribution.en.md) · [Contributing](CONTRIBUTING.en.md)**

The linked detailed guides are currently in Chinese.

[Report a problem or suggest a feature](https://github.com/JayceChenn/OnTheWay/issues), or contribute a new Mode. Please do not include access tokens, full conversations, or unredacted logs. Report security concerns privately through the [security contact](SECURITY.en.md).

<br>

## License

Code is licensed under the [Apache License 2.0](LICENSE). You may use, modify, and distribute it under that license; retain the applicable license and [attribution notices](NOTICE).

Milk Frog models and animation assets are subject to separate noncommercial terms and are not covered by Apache-2.0. See [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES) for sources and terms.

<br>

## Independent development

Designed and developed by **@0xJayceChen**.

If you encounter a problem or have a feature in mind, feel free to get in touch:

Contact Me — 0xjaycechen@gmail.com
