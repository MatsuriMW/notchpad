<p align="right"><a href="config.md">中文</a> · English</p>

# Configuration

The config file lives at `~/Library/Application Support/NotchPad/config.json`. The easiest way to open it: click the gear icon and choose **Edit config.json…**, or use **⋯ › Edit Config…** in the panel's top-right corner.

Save your changes and the next hover picks them up. If something is wrong, a yellow line at the top of the panel says what, and NotchPad falls back to the default config in the meantime — nothing is lost.

> TextEdit may turn your quotes into curly quotes (“ ”). NotchPad copes with that.

## Overall shape

```json
{
  "language": "en",
  "hotkey": "option+shift+n",
  "obsidian": { ... },
  "tabs": [ ... ],
  "panel": { "size": "large" }
}
```

- `language` (optional): UI language, `"zh"` or `"en"`. Follows the system when absent. You can also switch it in Settings or under **⋯ › Language**, which relaunches the app.
- `hotkey` (optional): Global wake/collapse shortcut, defaults to **`"option+shift+n"`** (`⌥⇧N`) and can be recorded in Settings; set to `""`, `"off"`, or `"none"` to disable it. Summoning via the global shortcut automatically closes Settings, switches to the enabled `todo` tab, and focuses its input bar (hovering the notch keeps the last tab without stealing focus).
- `obsidian` (optional): Obsidian daily note task settings used by `todo`, `doing`, and `done` tabs. When omitted, NotchPad automatically binds to daily outline notes in Apple Notes (see `notesDiary` below).
- `notesDiary` (optional): Apple Notes daily outline folder settings used when `obsidian` is unconfigured.
- `tabs`: tabs from left to right, up to **8** (at least **1** remains enabled; reorder and toggle them in Settings).
- `panel` (optional): size of the open panel. Built-in presets are `"size": "small"` (**`620 × 380`**) and `"size": "large"` (**`740 × 460`**, default). Toggle directly from the top-right header button or under **Settings › General** (saved back to `config.json`). Manual `width` / `height` overrides remain supported (switching to a preset via the header button or Settings clears them).

## Obsidian daily notes `obsidian`

| Field | Default | Meaning |
|---|---|---|
| `vault` | (required) | Vault root path; supports `~` (e.g. `"~/Documents/MyVault"`) |
| `diaryFolder` | `"日记"` | Daily notes folder relative to `vault` |
| `dateFormat` | `"YYYY_MM_DD"` | Filename date pattern (supports `YYYY` / `MM` / `DD`) |
| `days` | `1` | Default lookback window in days (`1` = today only; allowed range `1–90`, inline custom entry supported; missing diary dates automatically backfill backward to collect up to `N` existing files) |
| `dayPresets` | `[1, 3, 7]` | Quick switcher buttons shown in the panel |
| `dayStart` | `"00:00"` | Custom diary day-cut time (`HH:MM`, 24-hour clock; e.g. `"07:00"` treats `00:00–06:59` as the previous diary day; applies to `todo` and `done` diary resolution while `calendar` always uses natural days) |
| `openKeywords` | none | Extra task keywords treated as open |
| `doneKeywords` | none | Extra task keywords treated as done |
| `readLogseqTasksConfig` | `true` | Automatically merge keywords from `.obsidian/plugins/logseq-style-tasks/data.json` |

> Files are cached and parsed incrementally by modification time (`mtime`) and file size, with live filesystem watching on the diary folder and today's note. `Todo` and `Done` exclude `🤖` AI records, while `Doing` tracks live Agent Deck `🤖` records (`DOING`/`PAUSED`/`TOREVIEW`/`NEEDOK`/`DELEGATED`, etc.) with collapsible nested turn blocks.

## Apple Notes daily outlines `notesDiary` (automatic fallback)

When `obsidian` is omitted, NotchPad automatically binds to Apple Notes (preferring iCloud) using one Markdown-style outline note per logical day inside a dedicated folder (e.g. `NotchPad / 2026-12-29`), supporting `Todo`, `Doing`, `Done`, multi-line outline folding, Today/Tomorrow capture, and status transitions.

| Field | Default | Meaning |
|---|---|---|
| `folder` | `"NotchPad"` | Apple Notes folder name (editable in Settings) |
| `dateFormat` | `"YYYY-MM-DD"` | Daily note title date pattern (`YYYY` / `MM` / `DD`) |
| `days` | `1` | Default lookback window in days (`1–90`; missing dates automatically backfill backward to collect up to `N` existing notes) |
| `dayPresets` | `[1, 3, 7]` | Quick switcher buttons shown in the panel |
| `dayStart` | `"00:00"` | Custom logical day-cut time (`HH:MM`, applies to `todo`, `doing`, `done`; `calendar` always uses natural days) |

## Fields every tab has

| Field | Required | Meaning |
|---|---|---|
| `type` | ✓ | `todo`, `doing`, `calendar`, `github`, `done`, `pipeline`, `sections`, or `jots` |
| `title` | ✓ | Shown on the tab — keep it short |
| `enabled` | | Defaults to `true`. Turning a tab off in Settings writes `false` |
| `color` | | Accent color, e.g. `"#68C28E"`. Defaults to the built-in muted matte palette (legacy neon hexes are softened automatically) |
| `placeholder` | | Hint text in the input field |

## Unified Todo `todo`

Merges open non-active tasks from your last N days of Obsidian daily notes (or Apple Notes when Obsidian is unset) with Apple Reminders. `DOING` / `PAUSE` / `PAUSED` items live strictly in `doing` and are excluded from `todo`. Local pins live in `~/Library/Application Support/NotchPad/pinned-todos.json`, and `A / B / C` priority maps both ways between `[#A/#B/#C]` and Reminders priority `1 / 5 / 9`. Items sort **Pinned → A → B → C → Normal**.

## Active & Paused `doing`

Shows manual `DOING`, `NOW`, `IN-PROGRESS`, `PAUSE`, `PAUSED` (plus Logseq `additionalActiveKeywords`) tasks and tracks active Agent Deck `🤖` records (`TOREVIEW`, `NEEDOK`, `DELEGATED`, `HITLIMIT`, `ERRORED`, etc.) with collapsible nested turn logs. Falls back automatically to Apple Notes daily notes when Obsidian is unset.

The input field supports dual-channel capture: `⏎` appends to today's Obsidian daily note; `⌘⏎` saves to Apple Reminders.

| Field | Meaning |
|---|---|
| `list` | Optional. Single Apple Reminders list name |
| `sections` | Optional. Multiple Reminders sections, each `{ "title": "Shown name", "list": "List name", "color": "#D47E9E" }` |
| `pinned` | Optional read-only Markdown pinned card, see below |

## Schedule Timeline `calendar`

Tracks selected macOS Calendar categories on a **natural-day (`00:00–24:00`)** vertical timeline with a live current-time line and all-day event pills. Supports inline natural-language quick event creation (e.g. `tmr 14:00-15:30 review`, `3:30pm dentist`, `all day trip`) with live parsed preview chips.

| Field | Default | Meaning |
|---|---|---|
| `calendars` | empty (tracks no calendars) | Calendar titles (e.g. `["Calendar"]`) or system calendar IDs to track (Settings writes the ID automatically when two calendars share a name); leaving this empty shows no calendar events |
| `days` | `1` | Default forward window in days (allowed range `1–365`, inline custom entry supported) |
| `dayPresets` | `[1, 3, 7, 30]` | Quick switcher buttons shown in the panel |

> You can also grant permission on demand and check/uncheck tracked macOS Calendar categories directly inside Settings. Reminders and Calendar share a single `EventKitHub` (`EKEventStore`) with `800ms` change debouncing.

## GitHub PR & Issue `github`

Reuses your local signed-in `gh` CLI to fetch open PRs and issues across configured repos or all active repositories in your account via batched GraphQL queries. Snapshots are cached at `~/Library/Caches/NotchPad/github-snapshot.json` for instant startup.

| Field | Default | Meaning |
|---|---|---|
| `scope` | `"repos"` | Tracking mode: `"repos"` tracks only the repos listed in `repos`; `"account"` tracks all non-archived repositories owned (`OWNER`) by the signed-in `gh` user and picks up newly created repos automatically |
| `repos` | none | List of repos formatted as `["owner/repo", ...]`. In `"repos"` mode this is the tracked list; in `"account"` mode these are extra external repos appended alongside your account |
| `includeForks` | `true` | Whether to include forked repos in `"account"` mode (also toggleable in Settings) |
| `excludeRepos` | none | Exclusion list formatted as `["owner/repo", ...]` (case-insensitive), applied to both account and extra repos |
| `ghPath` | auto-detected | Optional explicit path to the `gh` executable |
| `refreshInterval` | `300` | Background refresh interval in seconds (minimum `60`) |
| `hideBots` | `false` | Whether to hide bot-authored PRs/issues by default |

> Disabling the tab stops background polling immediately. The filter bar includes a **Done Today** pill showing PRs merged or closed within the current logical day (using `obsidian.dayStart` when configured) without affecting open counts or badge dots. Right-click or `Control+Click` an item to open its PR/Issue URL, or a repo header / filter pill to open the repository homepage.

## Completed aggregate `done`

Aggregates recent completed Obsidian non-AI `DONE` tasks and completed Apple Reminders grouped by day. Supports direct quick-add of completed items (`⏎` to today's Obsidian `DONE` or Apple Reminders when Obsidian is unconfigured; `⌘⏎` to Apple Reminders), undo, inline editing, WikiLink navigation, and delete.

| Field | Default | Meaning |
|---|---|---|
| `days` | matches `obsidian.days` | Number of recent days to display |

## Pipeline `pipeline`

Stages you move items through, top to bottom; after the last stage comes "done". Click the circle to move an item to the next stage; click a done item to move it back. Uses Apple Reminders lists when unbound; when bound to a local Markdown file, supports both `"headings"` and `"tags"` sync modes with live `DispatchSource` file watching and `(mtime, size)` caching.

| Field | Meaning |
|---|---|
| `file` | Optional custom Markdown file path (supports `/`, `~`, or relative to the Obsidian Vault / config directory; supports `{{YYYY}}`, `{{MM}}`, `{{M}}` monthly template tokens following `obsidian.dayStart` with a toolbar month switcher). Leave empty to use Apple Reminders. Manage via **Pipeline File Binding** in Settings |
| `newFileTemplate` | Optional initial content template written when a missing bound file is created (supports `{{YYYY}}`, `{{MM}}`, `{{M}}`, useful for monthly journal YAML frontmatter) |
| `pipelineMode` | Optional. `"headings"` (default, moves items between `## Stage` sections), `"tags"` (keeps existing `## Section` headings intact and rewrites inline `#<stageTagPrefix>/<stage>` tags in place; display and global search automatically hide tags and place active stages ahead of the initial pool), or `"checklist"` (flat checklist mode: parses top-level bullets across the file and toggles `- [ ]` / `- [x]` in place with a collapsible Done section) |
| `stageTagPrefix` | Optional (`tags` mode). Prefix for inline stage tags; defaults to `"status"` (`#status/<stage>`) |
| `omitFirstStageTag` | Optional (`tags` mode). Boolean, defaults to `true`. Untagged items belong to stage 0, and moving back to stage 0 removes the stage tag |
| `excludedStageTags` | Optional (`tags` mode). Terminal stage tags hidden from main and done views (e.g. `["archived"]`) |
| `filterTags` | Optional pinned filter pills (e.g. `["#video", "#article"]`). When omitted, up to 5 frequent non-stage tags are aggregated automatically |
| `defaultCaptureTags` | Optional tags automatically appended to newly captured top-level lines (when not already present) |
| `stages` | The stages, each `{ "title": "Shown name", "list": "Reminders list name", "tag": "Inline tag name" }`. Both `list` and `tag` default to `title` |
| `doneTitle` | Name of the done section, e.g. `"Published"`. Shows the latest 10 items by default (all matches when filtering or searching) |
| `doneTag` | Optional (`tags` mode). Inline tag name representing the done state; defaults to `doneTitle` |
| `showDone` | Boolean, defaults to `true`. Set to `false` to hide the done section |
| `promoteFolder` | Optional target subfolder (relative to Obsidian Vault) for **Promote to Note…** |
| `promoteTemplate` | Optional template path (relative to Obsidian Vault) for **Promote to Note…** |

In Reminders mode, each stage is a list and "done" means checked. Moving a reminder between lists on your iPhone moves it between stages here too.

Example `"tags"` configuration for a grouped Markdown file:

```json
{
  "type": "pipeline",
  "title": "Ideas",
  "color": "#68C28E",
  "pipelineMode": "tags",
  "file": "ContentPipeline.md",
  "stageTagPrefix": "status",
  "omitFirstStageTag": true,
  "excludedStageTags": ["archived"],
  "filterTags": ["#video", "#article"],
  "defaultCaptureTags": ["#video"],
  "showDone": true,
  "doneTitle": "Published",
  "stages": [
    { "title": "Draft", "tag": "draft" },
    { "title": "In Progress", "tag": "in-progress" },
    { "title": "Recorded", "tag": "recorded" }
  ]
}
```

## URL Scheme

NotchPad registers a lightweight `notchpad://` URL Scheme for Keyboard Maestro, Raycast, and Shortcuts:

| URL | Action |
|---|---|
| `notchpad://toggle` | Equivalent to the global hotkey (expand or collapse panel) |
| `notchpad://tab?name=<TabTitle>` | Expand and switch to the matching visible tab (URL-encoded) |
| `notchpad://shield?enabled=1\|0\|toggle` | Enable, disable, or toggle Presentation/Recording Shield |
| `notchpad://cue?action=stop` | Exit the active Focus Cue Strip |

> **Security & Platform Notes**: The URL Scheme is strictly limited to UI and mode toggles — it never accepts file paths or performs disk writes. Enabling the shield blocks hover-to-expand and sets window `sharingType` to `.none`. Because macOS 14+ ScreenCaptureKit may ignore `sharingType` in some full-screen capture modes, treat hover-blocking as the primary safeguard and do a quick test capture before recording.

## Sections `sections`

Parallel Apple Reminders checklists. Click the circle to check an item off; it sinks to the bottom of its section. Only items checked off today are shown.

| Field | Meaning |
|---|---|
| `sections` | Each `{ "title": "Shown name", "list": "List name", "color": "#D47E9E" }`. `list` and `color` are optional |
| `pinned` | Optional pinned card, see below |

With a single section the header is hidden, so it looks like a plain to-do list.

### Pinned card `pinned`

Shows the bullet list under one heading of a Markdown file at the top of a `todo` or `sections` tab. Read-only — NotchPad never writes to it.

| Field | Meaning |
|---|---|
| `file` | Path starting with `/` or `~` is absolute; anything else is next to `config.json`, e.g. `"goals.md"` |
| `heading` | Which heading to read, e.g. `"This Month"`. Any heading containing this text matches |
| `title` | Name on the card; defaults to `heading` |

In the file:

```markdown
## This Month (2026-10)
- [Content] Publish twice a week
- [Learning] Finish the editing course
- [x] Done items are greyed out and struck through
```

- A leading `[Tag]` or `【Tag】` becomes the small label on the left.
- Keep the year-month (`2026-10`) in the heading and the card will say "time to update" once the month is over.
- If the file is inside an Obsidian vault, the ↗ button opens it in Obsidian.

## Jots `jots`

| Field | Meaning |
|---|---|
| `folder` | Notes folder (in the iCloud account) to save to; defaults to `title`. Created if missing |

Each jot is its own note; the first line becomes the note's title.

## Post to X `thread` (off by default in public presets)

Toggle **Post to X** on in Settings to compose threads, preview them live, and post in one click; public presets ship with `"enabled": false`.

| Field | Default | Meaning |
|---|---|---|
| `enabled` | `false` in public presets | Hidden from the top TabBar until enabled in Settings |
| `xAccounts` | `[]` | X account metadata (`id`, `name`, `handle` only — **never secrets**) |
| `defaultXAccountID` | none | Default account ID for posting |
| `xPremiumLongPosts` | `false` | Enable X Premium long posts (25,000-character limit) |
| `xAutoSplit` | `true` | Automatically split long pasted text into a thread |
| `xLogToDiary` | `true` | Log posted threads into today's diary `DONE` |
| `xPostTag` | none | Optional tag appended when logging to the diary (e.g. `"#tweet"`) |

> All 4 OAuth 1.0a credentials (`API Key`, `API Key Secret`, `Access Token`, `Access Token Secret`) are stored strictly in macOS Keychain, never in `config.json`. Drafting, preview, and copy work without keys, and an inline setup guide explains how to configure them.

## Tips

- **Missing lists are created** in your default Reminders account (usually iCloud).
- **Renaming a list: change both sides.** Rename it in Reminders first, then update `list` in the config. Changing only the config creates a new empty list and leaves your items in the old one.
- Several tabs can share one list.
- Switching built-in scenes (**Settings › General › Presets & Snapshots** or **⋯ › Scene Presets**) is non-destructive: it only reorders and toggles modules while keeping `obsidian`, `notesDiary`, `hotkey`, `panel`, `language`, and existing module bindings intact (unmatched tabs are hidden instead of deleted). You can save full custom **My Presets** and restore from the last 5 rolling snapshots (including legacy `config.backup.json`).

## Full example

Combining Obsidian Todo, GitHub PR & Issue tracking, a Pipeline, and Done:

```json
{
  "language": "en",
  "panel": { "width": 740, "height": 460 },
  "obsidian": {
    "vault": "~/Documents/MyVault",
    "diaryFolder": "日记",
    "dateFormat": "YYYY_MM_DD",
    "days": 1,
    "dayPresets": [1, 3, 7],
    "dayStart": "07:00",
    "readLogseqTasksConfig": true
  },
  "tabs": [
    {
      "type": "todo",
      "title": "Todo",
      "color": "#D47E9E",
      "list": "To Do",
      "pinned": {
        "title": "This Month",
        "file": "~/Documents/MyVault/goals.md",
        "heading": "This Month"
      }
    },
    {
      "type": "calendar",
      "title": "Calendar",
      "color": "#9E8EC9",
      "calendars": ["Calendar"],
      "days": 1,
      "dayPresets": [1, 3, 7, 30]
    },
    {
      "type": "github",
      "title": "PR & Issue",
      "color": "#6FB6CC",
      "repos": ["owner/repo-a", "owner/repo-b"],
      "refreshInterval": 300,
      "hideBots": false
    },
    {
      "type": "pipeline",
      "title": "Ideas",
      "color": "#68C28E",
      "placeholder": "New idea — press Return",
      "stages": [
        { "title": "Ideas", "list": "Content Ideas" },
        { "title": "Ready to Film", "list": "Ready to Film" }
      ],
      "doneTitle": "Filmed",
      "showDone": false
    },
    {
      "type": "done",
      "title": "Done",
      "color": "#D6B46A",
      "days": 3
    }
  ]
}
```
