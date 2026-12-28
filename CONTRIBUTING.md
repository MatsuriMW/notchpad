# Contributing to NotchPad

Thanks for contributing! This guide summarizes the repository layout, architecture invariants, local verification steps, and pull request workflow for both human and AI contributors.

## Architecture Overview

Paths are organized so directory layout expresses dependency boundaries:

- **Pure Foundation core (`Sources/NotchPadCore/<Domain>/`)**: Zero `AppKit` / `SwiftUI` / `EventKit` / `Carbon` imports; all cross-target types must be `public`.
  - `Calendar/`: `CalendarQuickParser`, `CalendarTimeline`
  - `GitHub/`: `GitHubModels`
  - `Obsidian/`: `DayBoundary`, `ObsidianTaskParser`, `WikiLinkParser`
  - `Policy/`: `DayRangePolicy`, `TodoPriority`, `TodoProgress`
  - `Runtime/`: `DiskSnapshotCache`, `ShellRunner`
  - `Text/`: `InlineEntityModels`, `InlineEntityParser`, `InlineEntityFormatter`
  - `Theme/`: `ThemeColorTone`, `TaskKeywordPalette`
  - `Window/`: `HotKeyShortcut`, `ScreenGeometrySelection`
- **Native macOS App (`Sources/NotchPad/`)**:
  - `App/`: Entry point (`main`, `AppDelegate`), `Config`, `GlobalHotKey`, `NotchController`, and CLI `Snapshot`.
  - `Infrastructure/`: Shared app primitives (`L10n`, `Models`, `Theme`, `EventKitHub`, `RefreshGate`, `PinnedFile`).
  - `Backends/`: Concrete OS/IO adapters (`CalendarStore`, `GitHubStore`, `NotesStore`, `ObsidianDiaryStore`, `RemindersStore`) and `Demo/` memory backends.
  - `State/`: `AppModel` coordinator (`+Config`, `+Entities`, `+Projections`, `+Interaction`) and independent domain slices (`CalendarState`, `GitHubState`, `NotesState`, `ObsidianState`, `PinState`, `RemindersState`, `TodoProgressState`).
  - `Components/`: Cross-feature UI primitives (`InputPrimitives`, `ListPrimitives`, `KeycapBadge`, `RichEntityText`, `EntityActionMenu`, `PinnedCard`, `ReminderRow`, `ItemEditorCard`, `QuickCaptureBar`, `DayRangePicker`, `TodoRowProgressBar`, `TodoProgressControls`, `CaptureFeedback`, `DragBridge`).
  - `Features/`: One directory per surface (`Shell/`, `Todo/`, `Sections/`, `Calendar/`, `GitHub/`, `Done/`, `Pipeline/`, `Jots/`, `Settings/`).
- **Unit tests (`Tests/NotchPadTests/`)**: XCTest coverage for `NotchPadCore`.
- **Static architecture guards (`scripts/`)**: `lint-arch.py` (with adversarial self-tests in `test-lint-arch.py`) and unified gate `verify.sh`.

## Hard Invariants

1. **Dual build-mode compatibility**: Every PR must work under both SPM (`Package.swift` / `swift test`) and single-module `./build.sh` (`swiftc`).
   - Types, properties, and methods in `Sources/NotchPadCore/` accessed by the app or tests must be declared `public`.
   - Files in `Sources/NotchPad/` referencing `NotchPadCore` must keep:
     ```swift
     #if canImport(NotchPadCore)
     import NotchPadCore
     #endif
     ```
2. **Obsidian safe writeback & AI log filtering**:
   - Skip `<!-- ad-turn:` lines and `🤖` AI task entries (plus their deeper-indented child lines) when parsing daily notes.
   - Serialize file reads and writes inside `ObsidianDiaryStore`'s actor cache, match `expectedRawLine` before editing/deleting, preserve LF/CRLF line endings, and never insert inside Agent Deck's managed section (`<!-- agent-deck:layout:start -->`).
   - Pinned cards (e.g., `goals.md`) are strictly read-only.
3. **Subprocess safety**: Route external CLI calls (`gh`, `osascript`) through `ShellRunner.run(...)` (concurrent stdout/stderr draining, timeout, and cancellation support). Never block on sequential pipe reads.
4. **Focus & IME safety**: Track text field focus without prematurely flipping shared editing flags during field switches, and check `NSTextView.hasMarkedText()` before intercepting `Esc` or `⌘+Return` shortcuts.
5. **Hygiene**: Do not commit personal absolute paths, private vault names, or tokens.

## Local Verification

Run the unified gate before marking a PR ready:

```sh
./scripts/verify.sh
```

It runs `test-lint-arch.py`, `test-verify-loop.py`, `lint-arch.py`, `swift test`, `./build.sh`, and verifies `build/NotchPad.app/Contents/Resources/LICENSE`.

For UI changes, pass `--snapshot` to capture and inspect demo screenshots:

```sh
./scripts/verify.sh --snapshot /tmp/notchpad-snap
```

Optional git hooks in `lefthook.yml` run `gitleaks` during `pre-commit`; install `gitleaks` locally if you enable Lefthook.

## Pull Request Workflow

- Open single-topic, structurally complete PRs against `main` (for larger iterations or UX/visual refactors, finish the cohesive design, remove superseded paths, and verify on one feature branch rather than splitting half-finished work for a smaller diff). Use `gh pr create --draft` while local verification is pending, then `gh pr ready` once green.
- Fill out the PR template with the change summary and exact verification commands run.
- Address review feedback with follow-up commits on the same branch (briefly explain any non-blocking suggestion you choose not to take).
- Never push directly to `main` or merge without passing CI.

## Review Focus

- **Dual build compatibility**: Cross-target symbols in `Sources/NotchPadCore/` must be `public` (zero `AppKit`/`SwiftUI`/`EventKit`/`Carbon` imports); `Sources/NotchPad/` files referencing core types must keep `#if canImport(NotchPadCore)` so both `swift test` and single-module `./build.sh` succeed.
- **Obsidian writeback & boundary contracts**: Serialize reads/writes inside `ObsidianDiaryStore`'s actor cache, match `expectedRawLine` uniquely, preserve LF/CRLF and metadata, confirm `deleteLine(includeChildren:)` in two steps when children exist, migrate pins via `pins.renameKey`, skip `🤖`/`<!-- ad-turn:` lines, insert above `<!-- agent-deck:layout:start -->`, and apply `dayStart` only to Todo/Done (Calendar stays `00:00–24:00`).
- **UI state, subprocess & IME**: Read `visibleTabs` rather than raw `config.tabs` (never disabling the last enabled tab); keep `ItemEditorCard` open on blur; report focus via `setFieldFocused`; check `NSTextView.hasMarkedText()` before intercepting `Esc`/`⌘+Return`; route external CLI calls through `ShellRunner.run(...)`.
- **Skip during review**: Tracked showcase screenshots (`docs/screenshots/*.png`) unless the PR updates screenshots.
