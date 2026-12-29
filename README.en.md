<p align="right"><a href="README.md">中文</a> · English</p>

# NotchPad

NotchPad is a lightweight native macOS panel tucked into your MacBook's notch. Hover over the notch to open, move away to close, and keep **Obsidian daily note tasks**, **macOS Calendar events**, **Apple Reminders and Notes**, and **GitHub PRs & Issues** in one spot without giving up screen space.

<p>
  <img src="docs/screenshots/en-1-todo.png" width="49%" alt="Todo: unified task list, pinned card, and WikiLink highlights">
  <img src="docs/screenshots/en-2-calendar.png" width="49%" alt="Calendar: daily timeline and quick event capture">
</p>
<p>
  <img src="docs/screenshots/en-3-github.png" width="49%" alt="PR & Issue: attention view, repo groups, and filter pills">
  <img src="docs/screenshots/en-4-pipeline.png" width="49%" alt="Pipeline: move tasks across stages">
</p>
<p>
  <img src="docs/screenshots/en-5-done.png" width="49%" alt="Done: completed items grouped by day with quick add">
  <img src="docs/screenshots/en-settings.png" width="49%" alt="Settings: module order, diary day boundary, and calendar categories">
</p>

> Evolved from upstream [Jianing1117/notchpad](https://github.com/Jianing1117/notchpad) under the MIT license. Maintained as a personal project at my own pace — forks are welcome.

## What it does

- **Hover or press hotkey to open**: Move your cursor to the notch to expand and move away to close, or press the global shortcut (default **`⌥⇧N`**, customizable or disableable in Settings) to toggle at the top center of the **display under your cursor** — including external monitors without a notch. It stays open while you are typing, editing an item, recording a shortcut, or viewing Settings.
- **Eight mix-and-match modules** (up to 8 tabs; reorder or toggle them in Settings):
  - **Todo**: Combines recent Obsidian daily note tasks (**automatically falls back to Apple Notes daily outline notes when Obsidian isn't configured**) and Apple Reminders in one list, with pinning and A/B/C priority sorting. Switch between Smart, Latest, and **Group by Keyword** (**compatible with Obsidian `[[WikiLink]]` syntax** — `[[Keyword]]`, `[[Keyword|Alias]]`, and `[[Keyword#Heading]]` automatically group together with right-click open). Toggle Today/Tomorrow capture target, lookback window, and custom day-start time. `DOING` / `PAUSE` / `PAUSED` items live strictly in **Doing** and never clutter Todo.
  - **Doing**: Dedicated view for active and paused tasks (`DOING`, `NOW`, `IN-PROGRESS`, `PAUSE`, `PAUSED`) plus live Agent Deck `🤖` records with inline time ranges and collapsible nested turn blocks. Automatically binds to Apple Notes daily notes when Obsidian isn't configured.
  - **Calendar**: Shows the macOS Calendar categories you pick in Settings on a clean daily vertical timeline with a live current-time line and all-day items. Switch between Today, 3d, 7d, 30d, or a custom range, and add events inline in natural language (for example `tmr 14:00-15:30 review` or `all day trip`).
  - **PR & Issue**: Reuses your local signed-in `gh` CLI to track open PRs and issues across your whole GitHub account or selected repositories. Highlights items that need attention (external PRs, failing CI, merge conflicts, or pending reviews), lets you collapse and filter by repo, and opens links directly on click or right-click.
  - **Done**: Groups recently completed Obsidian (or Apple Notes fallback) tasks and Apple Reminders by day. Quickly log already-finished items, undo completion, or edit in place.
  - **Pipeline**: Uses Apple Reminders lists by default, or binds to any local `.md` file in Settings (Obsidian not required) with two sync modes: move entries under `## Stage` headings (`headings`), or keep existing `## Section` headings intact and rewrite inline `#prefix/stage` tags in place (`tags`, automatically hiding tags in display/search, prioritizing active stages with semantic colors, plus filter pills, stage/section grouping toggle, and live file watching). Ships with generic task & content presets; click a circle to advance or drag across stages.
  - **Sections**: Parallel Apple Reminders checklists (such as quadrants) with an optional read-only pinned card.
  - **Jots**: Saves one-line notes into Apple Notes with a timestamp and optional dictation.
- **Everyday details**:
  - **Multi-line outline capture & hierarchical list paste**: Todo and file-backed pipelines use a native outline editor — `⏎` inserts a new indented line (continuing ordered list numbers automatically), `⇥` / `⇧⇥` indents or outdents lines, `⇧⏎` inserts a soft break (deleted atomically on Backspace), typing delimiters wraps selected text (pressing `[` / `【` twice upgrades to `[[WikiLink]]`), and pasting nested unordered or ordered lists (plain text, HTML, or RTF) preserves hierarchy with folding intact. `⌘⏎` saves to today's or tomorrow's Obsidian diary (auto-collapsing and restoring previous app focus when summoned via hotkey). Lower-frequency actions (save to Apple Reminders, set priority) live in the right-click context menu while preserving the `⇧⌘⏎` shortcut.
  - **Focus Cue Strip, Recording Shield & URL Scheme**: Launch a compact cue strip right below the MacBook camera from any file-backed pipeline item (step through child bullets with `↑`/`↓`/`Space`, stays open when clicking other apps, and appends marker notes back to the source file). Toggle the Presentation/Recording Shield to block hover-expand and set capture sharing type. Supports a lightweight `notchpad://` URL Scheme (see [docs/config.en.md](docs/config.en.md#url-scheme)) for Keyboard Maestro, Raycast, or Shortcuts.
  - **Persistent folding & recursive outline trees**: Keyword groups, GitHub repos, Done day groups, Pipeline stages, Sections, Calendar multi-day headers and free days, and the pinned card all remember their collapsed state with one-click collapse/expand all (auto-expanding during search). Obsidian / Apple Notes tasks and file-backed pipeline items show a `> N` badge to expand nested outline blocks recursively (collapsed by default).
  - **Release update check**: Checks GitHub Releases periodically; an icon appears in the header only when an update is available, keeping the top bar clean (manual check lives under `⋯ › Check for Updates…` and **Settings › General**).
  - **Global unified search**: Click the header magnifying glass or press `⌘F` to filter all 7 view types in place (keeping your query across tab switches), or switch to **All** for grouped cross-tab results.
  - **Inline editing & safe delete**: Click any item title to edit inline, and right-click to pin, set priority, move to tomorrow's diary, open WikiLinks, or delete. Deleting an Obsidian task that has child lines asks for confirmation first.
  - **Obsidian WikiLinks**: Highlights `[[Note]]`, `[[Note|Alias]]`, `[[Note#Heading]]`, and `[[Note#^block]]`, and jumps straight to Obsidian from the editor card or context menu.
  - **Built-in Settings**: Click the gear icon or **⋯ › Settings…** to reorder and toggle tabs, adjust Obsidian lookback days and day-start time, choose tracked macOS Calendar categories, pick GitHub scope (whole account or selected repos), switch language, or turn on Launch at Login.

## Install

Requires macOS 14 or later.

1. Download the latest `NotchPad-x.y.z.zip` from [Releases](../../releases), unzip it, and drag **NotchPad** into Applications.
2. macOS will block the first launch because the app isn't signed with a paid Apple Developer ID. Allow it in either way:
   - Double-click the app, click **Done** on the warning, then go to **System Settings › Privacy & Security** and click **Open Anyway**.
   - Or run this in Terminal:
     ```bash
     xattr -dr com.apple.quarantine /Applications/NotchPad.app
     ```
3. Permissions are requested only when you use the related feature:

   | Permission / Tool | Why |
   |---|---|
   | Reminders | Reads and saves items in Todo, Pipeline, Sections, and Done |
   | Calendars (as needed) | Only requested when enabling the Calendar tab or choosing categories in Settings |
   | Control "Notes" | Saves Jots, and daily outline tasks when Obsidian is unconfigured |
   | Files / Documents folder (as needed) | Only when reading a pinned card or reading/writing your Obsidian vault |
   | Local `gh` CLI (optional) | Only needed for the PR & Issue tab; reuses your `gh auth login` session |

4. Launch at login: enable **Launch at Login** in Settings (or **⋯ › Launch at Login**).

## Shortcuts & Everyday Use

| Action | Behavior |
|---|---|
| `⌥⇧N` (global) | Toggle at the top center of the display under your cursor (including external non-notch monitors); record or disable in Settings |
| `⏎` | Todo: new outline line (continues indent). Done: quick-add completed item. Calendar: quick-add event. Other tabs: save item |
| `⇥` / `⇧⇥` | Todo: indent / outdent current or selected lines |
| `⇧⏎` | Todo: insert a soft line break (collapsed cleanly on save) |
| `⌘⏎` | Todo: save to today's or tomorrow's Obsidian diary (falls back to Reminders without Obsidian). Done: save to Apple Reminders |
| `⇧⌘⏎` | Todo: save to Apple Reminders (also available via right-click menu) |
| `⌥⏎` | Jots: insert a newline |
| `⌘1` .. `⌘N` | Switch between enabled tabs |
| `⌘F` | Open and focus the global unified search bar (current tab or all views) |
| `Esc` | Cancel inline edit, close search, close Settings, or collapse the panel |
| Right-click / `Control+Click` | PR & Issue: jump to the PR/Issue or repo homepage. Other lists: move, edit, open WikiLink, or delete |
| Drag | Move items across stages/sections, or drop into another app to paste the title |

- **Jots**: Clicking into the input stamps the current time; click the mic or press the 🎤 key to dictate. The list shows the first line; click to open the full note in Apple Notes.
- **On iPhone**: Use Apple's built-in Reminders, Calendar, and Notes apps — they sync automatically through iCloud.

## Configuration

Use the built-in Settings panel (gear icon) for day-to-day adjustments, or switch built-in scenes non-destructively under **⋯ › Scene Presets** / **Settings › General › Presets & Snapshots** (keeps your personal settings and hides unmatched tabs), save custom **My Presets**, and restore from the last 5 automatic snapshots (including legacy `config.backup.json`).

To connect your Obsidian vault, customize GitHub repos, or add/remove tabs, choose **⋯ › Edit Config…** (or edit `~/Library/Application Support/NotchPad/config.json`). Save and the next hover picks up your changes. See [docs/config.en.md](docs/config.en.md) for all fields and full examples.

## Privacy

- Runs offline and locally by default — no accounts, no analytics, no third-party servers.
- Only when you enable the PR & Issue tab does NotchPad invoke your local `gh` CLI to query your configured repos or account.
- Pinned cards are strictly read-only.
- Jots only creates new notes and moves deleted ones to Recently Deleted; Obsidian notes are modified only when you explicitly act on a task.

## Known Limitations

- Apple Notes has no public write API, so Jots uses system scripting to control the Notes app; if Notes isn't running, it launches in the background on first read.
- Without a paid Apple Developer ID, you need to allow the app once after installing; rebuilding from source may cause macOS to ask for permissions again.
- The PR & Issue tab requires a local `gh` CLI signed in with `gh auth login`.

## Build from Source

Requires Xcode or the Command Line Tools (`xcode-select --install`).

```bash
./build.sh             # Build build/NotchPad.app
./build.sh --release   # Build universal (Apple silicon + Intel) release zip
```

For unit tests, architecture rules, and pull request guidelines, see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE)
