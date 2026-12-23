<p align="right"><a href="README.md">中文</a> · English</p>

# NotchPad

To-dos, schedule timelines, wiki-linked notes, and repository pull requests need a spot you can reach in a second without giving up screen space. NotchPad is a lightweight native Swift panel tucked into your MacBook's notch: hover to open, move away to close, bringing together **Obsidian daily note tasks**, a **macOS Calendar timeline**, **Apple Reminders / Notes**, and **GitHub PR & Issue tracking** (via your local `gh` CLI).

<p>
  <img src="docs/screenshots/en-1-todo.png" width="49%" alt="Todo: pinned card, dual-channel capture, priority and WikiLink highlights">
  <img src="docs/screenshots/en-2-calendar.png" width="49%" alt="Calendar: tracked macOS categories, vertical timeline and inline quick add">
</p>
<p>
  <img src="docs/screenshots/en-3-github.png" width="49%" alt="PR & Issue: grouped by repo, attention view and filter pills">
  <img src="docs/screenshots/en-4-pipeline.png" width="49%" alt="Pipeline: Ideas → Ready to Film → Filmed">
</p>
<p>
  <img src="docs/screenshots/en-5-done.png" width="49%" alt="Done: cross-source completed items and quick add">
  <img src="docs/screenshots/en-settings.png" width="49%" alt="Settings: module order and toggles, diary day boundary and calendar categories">
</p>

> Evolved from upstream [Jianing1117/notchpad](https://github.com/Jianing1117/notchpad) under the MIT license. Maintained as a personal project at my own pace — forks are welcome.

## What it does

- **Hover to open.** The panel grows out of the notch and hides when you leave. It stays open while you're typing, editing an item, or viewing Settings. On non-notched Macs and external displays, an invisible hot zone sits in the center of the menu bar.
- **Seven modular building blocks** you combine into tabs (up to 8, default panel size `740 × 460`; reorder and toggle them in Settings):
  - **Todo (`todo`)** — merges non-AI manual tasks from your last N days of Obsidian daily notes (quick `Today` / `3d` / `7d` switcher plus inline custom `1–90d` range, customizable diary day-cut boundary via `obsidian.dayStart` such as `"07:00"`, filters out `🤖` AI log entries with child lines and `<!-- ad-turn:` markers) with Apple Reminders. Works cleanly with Apple Reminders alone when `obsidian` is omitted. Supports local pinning (`pinned-todos.json`) and `A / B / C` priority (`[#A]`/`[#B]`/`[#C]` mapped to Reminders priority `1 / 5 / 9`), sorted **Pinned → A → B → C → Normal**. Optional read-only Markdown pinned card at the top.
  - **Schedule Timeline (`calendar`)** — tracks selected macOS Calendar categories (by name or `Source / Name`; empty shows all visible calendars) on a **natural-day (`00:00–24:00`)** vertical timeline with a live current-time line and all-day event pills. Supports `Today` / `3d` / `7d` / `30d` plus inline custom `1–365d` ranges, and inline natural-language quick event creation (e.g. `tmr 14:00-15:30 review`, `3:30pm dentist`, `all day trip`) with live parsed preview chips.
  - **PR & Issue (`github`)** — reuses your local signed-in `gh` CLI to fetch open PRs and issues via batched GraphQL across either explicit repos (`scope: "repos"`, default) or your **whole account** (`scope: "account"`, automatically covering all non-archived `OWNER` repositories including newly created ones). In account mode, `includeForks` (default `true`) and `excludeRepos` control filtering while `repos` appends optional extra external repositories. Includes an Attention view (external human PRs, failing CI, merge conflicts, review requested / changes requested), an amber dot indicator on the tab, collapsible repo groups, repo filter pills, and a Hide bots toggle.
  - **Done (`done`)** — groups recent completed Obsidian non-AI `DONE` tasks and completed Apple Reminders by day. Supports direct quick-add of completed items (`⏎` to today's Obsidian `DONE` or Apple Reminders when Obsidian is unconfigured; `⌘⏎` to Apple Reminders), undo, inline editing, WikiLink navigation, and delete.
  - **Pipeline (`pipeline`)** — sequential stages (e.g. Ideas → Ready to Film → Filmed). Click the circle or drag items across stages; set `showDone: false` to hide the done section.
  - **Sections (`sections`)** — parallel Apple Reminders checklists (e.g. Eisenhower matrix) with an optional read-only pinned card.
  - **Jots (`jots`)** — one-line notes saved to Apple Notes with a timestamp and optional dictation.
- **Dual-channel quick capture** (in the Todo input field):
  - `⏎` appends directly to today's Obsidian daily note (inserted above layout markers like `<!-- agent-deck:layout:start -->`, preserving line endings).
  - `⌘⏎` saves to Apple Reminders.
  - IME-safe: pressing Return while composing CJK text will not submit early.
- **Inline editor card and safe deletion:**
  - Click an item to open a structured inline editor card with source badge, `[A][B][C]` priority buttons, pin toggle, open-source action, Save / Cancel / Delete.
  - Preserves trailing metadata and non-trailing HTML comments when editing Obsidian tasks. Deleting an Obsidian task that has child lines asks for an inline two-step confirmation first.
- **Obsidian WikiLink support:**
  - Parses `[[Note]]`, `[[Note|Alias]]`, `[[Note#Heading]]`, `[[Note#Heading|Alias]]`, and `[[Note#^block]]`.
  - Renders links inline with Obsidian-violet highlight and underline; displays live clickable link chips inside the editor card; opens targets via `obsidian://open` from the editor or context menu.
- **Direct right-click jump on PR & Issue:**
  - Left-click, right-click, or `Control+Click` an item to open the PR / Issue URL directly in your browser.
  - Right-click or `Control+Click` a repo group header or repo filter pill to open that repository's GitHub page.
- **Built-in Settings panel.** Click the gear icon in the top-right corner or **⋯ › Settings…** to move modules up/down, enable or disable tabs (at least 1 stays enabled; disabling `github` stops its polling), set the default Obsidian lookback days and diary day-cut boundary (`dayStart`), pick tracked macOS Calendar categories (with on-demand permission), switch GitHub tracking scope (`Whole account` / `Selected repos`) and `Include forked repos`, switch language (`zh` / `en`), toggle Launch at Login, open `config.json`, or switch presets. Changes are saved atomically to `config.json`.

## Caching & Refresh

NotchPad avoids busy background polling and uses `RefreshGate` to skip redundant refreshes while the panel is collapsed:

| Source | Caching & Refresh Behavior |
|---|---|
| Obsidian daily notes | Incremental `mtime`-based parse cache; no high-frequency background timer |
| GitHub PR & Issue | Loads a disk snapshot cache (`~/Library/Caches/NotchPad/github-snapshot.json`) on startup, refreshes via batched GraphQL every `300s` by default (minimum `60s`), with a `60s` expand throttle |
| Apple Reminders & Calendar | Shares a single `EventKitHub` (`EKEventStore`) and listens to `EKEventStoreChanged` with an `800ms` debounce |
| Manual refresh | Each view has a `↻` button; the menu offers **⋯ › Refresh All** |

## Install

Requires macOS 14 or later.

1. Download the latest `NotchPad-x.y.z.zip` from [Releases](../../releases), unzip it, and drag **NotchPad** into Applications.
2. macOS will block the first launch because the app isn't signed with a paid Apple Developer ID. Either:
   - Double-click it, click **Done** on the warning, then open **System Settings › Privacy & Security**, scroll down, and click **Open Anyway**; or
   - run this in Terminal:
     ```bash
     xattr -dr com.apple.quarantine /Applications/NotchPad.app
     ```
3. On first use it requests only what the enabled features need:

   | Permission / Tool | Why |
   |---|---|
   | Reminders | Stores Reminders-backed items in Todo, Pipeline, Sections, and Done |
   | Calendars (as needed) | Only requested when enabling the `calendar` tab or choosing tracked categories in Settings; reads and adds events in selected categories |
   | Control "Notes" | Saves Jots as Apple Notes |
   | Files / Documents folder (as needed) | Only when reading a pinned card or reading/writing your Obsidian vault |
   | Local `gh` CLI (optional) | Only needed for the `github` (PR & Issue) tab; reuses your `gh auth login` session |

4. Launch at login: turn on **Launch at Login** in Settings (or **⋯ › Launch at Login**).

## Shortcuts & Usage

| Action | Behavior |
|---|---|
| `⏎` | Todo: save to today's Obsidian daily note (falls back to Reminders without Obsidian). Done: quick-add completed item. Calendar: natural-language quick event creation. Other tabs: save item |
| `⌘⏎` | Todo / Done: save to Apple Reminders |
| `⌥⏎` | Jots: insert a newline |
| `⌘1` .. `⌘N` | Switch between visible enabled tabs |
| `Esc` | Layered dismiss: IME composition → cancel inline edit → close Settings → collapse panel |
| Right-click / `Control+Click` | PR & Issue: jump directly to PR/Issue URL or repo homepage. Todo / Pipeline / Sections: move, edit, open WikiLink, or delete |
| Drag | Move items across stages/sections, or drop into another app to paste the title |

- **Jots:** clicking into the field stamps the current time; click the mic or press the 🎤 key to dictate. The list shows only the first sentence; click to open the full note.
- **On iPhone:** use the built-in Reminders and Notes apps. The lists and folder NotchPad creates sync through iCloud.

## Configuration

Use the built-in Settings panel for day-to-day changes. To set up your `obsidian` vault, `github` repo list, or custom tabs, choose **⋯ › Edit Config…** (or edit `~/Library/Application Support/NotchPad/config.json`). Save and the next hover picks it up. Switching presets backs up your existing config to `config.backup.json` first.

A typical snippet combining Obsidian Todo and GitHub tracking:

```json
{
  "obsidian": {
    "vault": "~/Documents/MyVault",
    "diaryFolder": "日记",
    "dateFormat": "YYYY_MM_DD",
    "days": 1,
    "dayPresets": [1, 3, 7],
    "dayStart": "07:00"
  },
  "tabs": [
    {
      "type": "todo",
      "title": "Todo",
      "color": "#FF61B3",
      "list": "To Do",
      "pinned": { "title": "This Month", "file": "goals.md", "heading": "This Month" }
    },
    {
      "type": "calendar",
      "title": "Calendar",
      "color": "#B399FF",
      "calendars": ["Calendar"],
      "days": 1,
      "dayPresets": [1, 3, 7, 30]
    },
    {
      "type": "github",
      "title": "PR & Issue",
      "color": "#4DD9FF",
      "scope": "account",
      "includeForks": true,
      "repos": ["owner/external-repo"],
      "refreshInterval": 300,
      "hideBots": false
    }
  ]
}
```

Every field and more examples: [docs/config.en.md](docs/config.en.md).

## Build & Test

Needs Xcode or the Command Line Tools (`xcode-select --install`).

```bash
swift test             # Run NotchPadCore unit tests
./build.sh             # Build build/NotchPad.app
./build.sh --release   # Universal (Apple silicon + Intel), zipped to dist/NotchPad-<version>.zip
```

You can also open `Package.swift` in Xcode. Launch arguments defined in `Sources/NotchPad/App/AppDelegate.swift`:

- `--demo` — built-in sample data; never touches Reminders, Notes, Obsidian, or GitHub.
- `--preset personal|creator|student|minimal` — load a preset in memory without reading or writing `config.json`.
- `--lang zh|en` — force the UI language.
- `--expanded` — start expanded and pinned (`Esc` to close).
- `--tab N` — start on visible tab `N` (1-based).
- `--snapshot DIR` — export each visible tab and Settings as a PNG, then quit.
- `--snapshot-transparent` — pair with `--snapshot` to export transparent-background notch panel PNGs for promos or posters.
- `--debug` — log expand and collapse events.
- `--set-language zh|en` — update `language` in `config.json`, then quit.

Contributions and presets are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

## Privacy

- Offline and local by default — no accounts, no analytics, no third-party servers.
- Only when you enable and configure the `github` (PR & Issue) tab does NotchPad invoke your local `gh` CLI to query GitHub GraphQL for the repos you explicitly list.
- Pinned cards are strictly read-only.
- Writes to Obsidian daily notes happen only when you explicitly add, toggle, change priority, edit, or delete an item; updates are written atomically with expected-line verification to prevent concurrent overwrites.
- Jots only ever create new notes and never rewrite existing ones; deleting moves a note to Recently Deleted.

## Known limitations

- Apple Notes has no public API, so Jots drive the Notes app through `osascript`. If Notes isn't running, it's opened in the background on first read.
- No paid Apple Developer ID signature: you have to allow the app once after installing, and macOS may ask for permissions again after rebuilding from source.
- The PR & Issue tab requires a local `gh` CLI installation signed in with `gh auth login`.

## License

[MIT](LICENSE)
