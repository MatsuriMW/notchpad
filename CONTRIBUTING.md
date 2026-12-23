# Contributing to NotchPad

Thanks for contributing! This guide summarizes the repository layout, architecture invariants, local verification steps, and pull request workflow for both human and AI contributors.

## Architecture Overview

- **Pure Foundation core (`Sources/NotchPadCore/`)**: Parsing, sorting, GraphQL query/decoding, disk snapshot caching, and subprocess execution (`ShellRunner`). Zero `AppKit` / `SwiftUI` / `EventKit` imports.
- **Native macOS App (`Sources/NotchPad/`)**:
  - `App/`: Entry point, `ConfigStore`, and `NotchController` window/hover/keyboard state machine.
  - `Core/`: Localization (`L10n`), data models & backend protocols (`Models`), theme tokens (`Theme`), and offline snapshot renderer (`Snapshot`).
  - `Stores/`: Thin `AppModel` coordinator plus domain slices (`ObsidianState`, `RemindersState`, `GitHubState`, `NotesState`) and concrete backends.
  - `Views/`: SwiftUI views and `DragBridge` AppKit helpers.
- **Unit tests (`Tests/NotchPadTests/`)**: XCTest coverage for `NotchPadCore`.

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

Run both checks before marking a PR ready:

```sh
swift test
./build.sh
```

For UI changes, also inspect demo snapshots:

```sh
build/NotchPad.app/Contents/MacOS/NotchPad --demo --preset personal --lang zh --snapshot /tmp/notchpad-snap
```

## Pull Request Workflow

- Open single-topic, structurally complete PRs against `main` (for larger iterations or UX/visual refactors, finish the cohesive design, remove superseded paths, and verify on one feature branch rather than splitting half-finished work for a smaller diff). Use `gh pr create --draft` while local verification is pending, then `gh pr ready` once green.
- Fill out the PR template with the change summary and exact verification commands run.
- Address review feedback with follow-up commits on the same branch (briefly explain any non-blocking suggestion you choose not to take).
- Never push directly to `main` or merge without passing CI.
