<div align="center">

[简体中文](guide.md) · **English**

</div>

# Installation and usage

## Requirements

OnTheWay supports Apple Silicon Macs with macOS 13.5 or later, working with Codex, Code tasks in the Claude desktop app, and DeepSeek Harness. Intel Macs, Windows, and attaching to terminal windows are not supported. Host updates can change local record formats; include the Agent version in bug reports.

The app includes its runtime and all seven Modes. No Node.js, Homebrew, MCP configuration, API key, or source checkout is required. OnTheWay makes no extra model calls; your Agent's own model charges are unchanged.

## Three installation options

### Ask your Agent

Copy the [README installation prompt](../README.en.md#quick-start) into an Agent with permission to operate on your Mac. It can download, check, and open the app. You must confirm task-sharing permission in OnTheWay yourself.

### Install manually

1. Download the Apple Silicon DMG from the official [Releases](https://github.com/JayceChenn/OnTheWay/releases).
2. Open the DMG, drag `OnTheWay.app` into `Applications`, then eject the disk image.
3. Open OnTheWay from Applications. Avoid running permanently from a DMG or temporary extraction folder: launch-with-Agent needs a stable app location.
4. The ZIP contains the same app. Extract it into `/Applications` or `~/Applications`, then open it.

For an integrity check, save the installer and the release's `SHA256SUMS` in the same folder. Run `shasum -a 256 installer-filename` and compare the result with the matching entry.

### Install from Terminal

Use the [README terminal command](../README.en.md#quick-start). It downloads the latest published release, verifies SHA-256, the app signature and macOS acceptance, then installs into `~/Applications`. It does not overwrite an existing installation, grant consent, or disable system security checks.

Public download commands require a published release. Private repositories and draft attachments are unavailable through anonymous `latest/download` URLs. If downloading or system verification fails, the script stops; do not bypass its checks.

## First launch and permissions

1. Select which Agents may share task information, then confirm. Preselected switches alone do not authorize reading.
2. Unauthorized Agents are not monitored and do not receive default companion windows or launch-with-Agent behavior. If you decline, you can grant access later in Settings.
3. First-time consent enables Agent selection and launch-with-Agent for the authorized platforms. Later choices to disable them are respected. Revoking a platform's consent stops reading, removes its displayed tasks, and disables its selection and companion launch.
4. macOS file-access prompts and background-item approval are separate from OnTheWay's task-sharing consent. Allow a request only after checking the requesting app, location, and purpose. If macOS requires background approval, search System Settings for “Login Items” and review OnTheWay's permission.
5. Start a task in an authorized desktop Agent. OnTheWay checks current tasks before displaying them; the loading ring prevents old completed tasks from flashing into view.

## Everyday use

- **All tasks:** click the Dock icon to open the dashboard. Agent navigation jumps to the matching section; empty sections do not take up list space.
- **Task states:** percentages estimate progress from local records, rather than a fixed timer. They may remain steady during thinking or when no new evidence is available. Blue labels identify confirmation/input requests; respond and approve in the original Agent.
- **Completion and failure:** progress reaches 100% when the turn's reply ends. Completed or failed tasks remain briefly, about five seconds, then disappear. Streaming the final reply still counts as running; 100% is not independent acceptance of the result.
- **Multiple Agents:** enable multiple authorized platforms in Agent selection. Each gets a companion window outside its own window.
- **Companion layout:** drag the header along any window edge, or resize using its borders. Minimum size preserves status and window controls. Hover truncated titles for the full name; input labels compress to `↵` when needed. If outside space runs out, the companion may move off-screen; moving the Agent back or freeing space restores it.
- **Task ordering:** drag tasks within the same Agent or right-click to pin. Ordering persists. A border appears while dragging and disappears on release. Saved ordering never restores completed tasks.
- **Hide or quit:** both `−` and `×` hide a companion; closing the dashboard also leaves the app running. Restore companions from the menu or the window-visibility setting. Use “Quit OnTheWay” to exit completely.
- **Modes and language:** one selected Mode applies to the dashboard and all companions without resetting progress. See the [Mode guide](../skins/README.en.md) for customization. Settings and the menu support Simplified Chinese and English.

## Upgrading

1. Download the new version and verify its origin and checksum.
2. Quit OnTheWay using its menu, then replace the app in its existing location. Avoid running development and installed copies simultaneously.
3. Reopen it and check consent, Agent selection, launch-with-Agent, and custom Modes. User settings live outside the app; a normal replacement does not deliberately delete them.

The terminal installer preserves an existing app and stops; it is not an automatic updater. Back up user settings before troubleshooting compatibility problems.

## Uninstalling

Disable launch-with-Agent for every platform in Settings, quit OnTheWay, then move the app to Trash. If a background item remains listed, review and disable it in System Settings → Login Items.

A normal uninstall may retain settings. To reset completely, back up custom Modes, use Finder's “Go to Folder” to inspect `~/Library/Application Support/OnTheWay/`, and remove it only if its custom Modes, sharing consent, and runtime connection information are no longer needed. Do not delete data belonging to Codex, Claude, or DeepSeek.

Language, window, and task-order preferences belong to `dev.ontheway.local`. To reset them after quitting the app, run `defaults delete dev.ontheway.local`. This clears OnTheWay preferences; it does not replace disabling launch-with-Agent first.

## Troubleshooting and feedback

| Symptom | What to check |
| --- | --- |
| Download fails | Verify that an official release is published, networking works, and your Mac meets the requirements. Avoid unofficial replacement packages. |
| macOS rejects the app | Stop and check the official release and file integrity. Report the error without disabling system security. |
| A task is missing | Check sharing consent, Agent selection and companion visibility. Confirm it is a current desktop task that has not ended. Report host versions if this follows an update. |
| Companion is missing | Check the visibility menu, whether another window covers the Agent, and space outside it. Use the dashboard to inspect tasks. |
| Menu icon is missing | Check menu-bar hiding tools and space near the notch. The Dock icon can still open the dashboard. |
| Progress stays still | Thinking may produce no new records. Decorative motion is not evidence of completion; elapsed time alone does not fill the bar. |
| Custom Mode is missing | Check JSON format, size and ID, then refresh the Mode list. Refreshing cannot replace bundled image resources. |

Include the app version/build, macOS and Agent versions, reproduction steps, and redacted screenshots in reports. The app's `Contents/Resources/BuildInfo.json` and the release's `release-manifest.json` identify its version and source commit. Never share `connection.json`, full conversations, tokens, or unredacted logs. See [security reporting](../SECURITY.en.md) and [performance notes](performance.en.md).

Contact Me — 0xjaycechen@gmail.com
