# OnTheWay Privacy Policy

[简体中文](privacy.md) · Effective November 30, 2026

OnTheWay estimates AI task progress on your Mac. No account is required. The app sends no task data to the developer or third parties and uses no advertising, usage analytics, or cross-app tracking.

## What the app reads on your Mac

On first use, you decide separately whether OnTheWay may read task records from Codex, Claude, or DeepSeek Harness. The Mac App Store edition also asks you to grant read access to the relevant folders through the macOS folder picker.

Once authorized, OnTheWay parses existing Agent records locally. It uses task titles, identifiers, plans, timestamps, tool activity, and waiting or completion signals to display progress. Task titles can include words you typed. The app does not save a separate copy of full conversations or send records to an AI model. The interface communicates with its progress service over a local loopback connection.

## Retention, withdrawal, and deletion

Task progress is computed in local memory and released when you quit. On launch, the app reads the current state from Agent records you still permit it to access. Each Agent controls retention of its own records.

OnTheWay saves your consent choices, language, window preferences, selected Mode, and task identifiers used for manual ordering on your Mac. The store edition also saves macOS folder access bookmarks. These settings persist across launches until updated or cleared.

Turn off an Agent under **Settings → Local task sharing** to stop reading its records and remove its tasks from the interface. To clear OnTheWay's local data completely, turn off launch with Agent, quit the app, and back up any custom Modes you want to keep. In Finder, use **Go to Folder** to locate the following items and remove only the data for your edition:

- **Mac App Store edition** — the app container at `~/Library/Containers/dev.ontheway.mac/` and the support folder at `~/Library/Group Containers/7473ABD3C7.dev.ontheway.mac/Library/Application Support/OnTheWay/`.
- **GitHub edition** — `~/Library/Application Support/OnTheWay/` and the app preferences file at `~/Library/Preferences/dev.ontheway.local.plist`.

Clearing these items leaves your Agent conversation history intact. To delete original records, use the corresponding Agent.

## External pages and contact

If you open a project or policy link, your browser visits GitHub under the [GitHub Privacy Statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement). OnTheWay does not include task data in those links.

For privacy questions or to request deletion of information you voluntarily emailed, contact @0xJayceChen, developer for the store publisher Suzhou Xiwu Education Consulting Co., Ltd., at 0xjaycechen@gmail.com. Support email is used to handle your request. Please omit passwords and full task records.
